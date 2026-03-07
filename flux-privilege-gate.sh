#!/usr/bin/env bash
# ============================================================================
# FLuX Privilege Gate — Password-gated process launcher
# Intercepts specified binaries so they only run after user authentication.
# 
# How it works:
#   1. Moves the real binary to <name>.real
#   2. Installs a wrapper that prompts for password via kdialog
#   3. User gets Allow / Deny / Allow Once / Block choices
#   4. Fully reversible: --remove restores originals
#
# Usage:
#   sudo bash flux-privilege-gate.sh --add /usr/bin/ksmserver
#   sudo bash flux-privilege-gate.sh --add /usr/lib/xdg-desktop-portal-kde
#   sudo bash flux-privilege-gate.sh --remove /usr/bin/ksmserver
#   sudo bash flux-privilege-gate.sh --list
#   sudo bash flux-privilege-gate.sh --add-batch          (interactive)
#
# Run as root. Requires: kdialog (KDE), openssl (hashing)
# ============================================================================
set -euo pipefail

CYAN='\033[0;36m'
RED='\033[0;31m'
GRN='\033[0;32m'
YLW='\033[1;33m'
RST='\033[0m'

GATE_DIR="/etc/flux/privilege-gate"
GATE_CONF="$GATE_DIR/gated.conf"
GATE_LOG="/var/log/flux-privilege-gate.log"
GATE_HASH="$GATE_DIR/passwd.hash"
SESSION_DIR="/tmp/flux-gate-sessions"

log()  { echo -e "${CYAN}[FLuX-Gate]${RST} $*"; }
ok()   { echo -e "${GRN}  ✓${RST} $*"; }
warn() { echo -e "${YLW}  ⚠${RST} $*"; }
fail() { echo -e "${RED}  ✗${RST} $*"; exit 1; }

[[ $EUID -eq 0 ]] || fail "Must run as root (sudo)"

# ── Initialize ────────────────────────────────────────────────────────────────
init_gate() {
    mkdir -p "$GATE_DIR" "$SESSION_DIR"
    chmod 700 "$GATE_DIR"
    chmod 1777 "$SESSION_DIR"
    touch "$GATE_CONF" "$GATE_LOG"
    chmod 600 "$GATE_CONF" "$GATE_HASH" 2>/dev/null || true
    chmod 644 "$GATE_LOG"
}

# ── Set/verify gate password ──────────────────────────────────────────────────
ensure_password() {
    if [[ ! -f "$GATE_HASH" ]] || [[ ! -s "$GATE_HASH" ]]; then
        log "First run — set your FLuX Privilege Gate password."
        log "This is separate from your user password (defense in depth)."
        echo ""
        while true; do
            read -rsp "  Enter new gate password: " pass1; echo
            read -rsp "  Confirm gate password:   " pass2; echo
            if [[ "$pass1" == "$pass2" ]] && [[ -n "$pass1" ]]; then
                echo -n "$pass1" | openssl dgst -sha512 -binary | base64 > "$GATE_HASH"
                chmod 600 "$GATE_HASH"
                ok "Gate password set."
                break
            else
                warn "Passwords don't match or empty. Try again."
            fi
        done
    fi
}

# ── Generate the wrapper script ───────────────────────────────────────────────
generate_wrapper() {
    local real_bin="$1"
    local bin_name
    bin_name=$(basename "$real_bin")

    cat << 'WRAPPER_EOF'
#!/usr/bin/env bash
# FLuX Privilege Gate Wrapper — AUTO-GENERATED, DO NOT EDIT
# To remove: sudo flux-privilege-gate.sh --remove BINARY_PATH

GATE_DIR="/etc/flux/privilege-gate"
GATE_LOG="/var/log/flux-privilege-gate.log"
GATE_HASH="$GATE_DIR/passwd.hash"
SESSION_DIR="/tmp/flux-gate-sessions"
REAL_BIN="__REAL_BIN__"
BIN_NAME="__BIN_NAME__"
SESSION_TOKEN="$SESSION_DIR/${BIN_NAME}.allowed"

log_event() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $USER | $BIN_NAME | $1" >> "$GATE_LOG"
}

# Check if permanently allowed this session
if [[ -f "$SESSION_TOKEN" ]]; then
    log_event "AUTO-ALLOW (session token)"
    exec "$REAL_BIN" "$@"
fi

# Check if permanently blocked
if grep -q "^BLOCK:${BIN_NAME}$" "$GATE_DIR/gated.conf" 2>/dev/null; then
    log_event "BLOCKED (permanent)"
    exit 0
fi

# Prompt user via kdialog
DISPLAY="${DISPLAY:-:0}"
export DISPLAY

CHOICE=$(DISPLAY="$DISPLAY" kdialog \
    --title "⚡ FLuX Privilege Gate" \
    --icon security-high \
    --combobox \
    "<b>$BIN_NAME</b> is requesting to launch.<br><br>Binary: <code>$REAL_BIN</code><br>User: $USER<br>Time: $(date '+%H:%M:%S')<br><br>What do you want to do?" \
    "🔓 Allow (this session)" \
    "🔓 Allow Once" \
    "🔒 Deny" \
    "🚫 Block (permanent until unblocked)" \
    "🔍 Investigate (show details, then decide)" \
    --default "🔒 Deny" 2>/dev/null)

# If kdialog failed (no display yet), fall back to terminal or deny
if [[ $? -ne 0 ]] || [[ -z "$CHOICE" ]]; then
    # During early boot, kdialog may not be available yet
    # Check if there's a pre-authorized early-boot list
    if grep -q "^EARLY:${BIN_NAME}$" "$GATE_DIR/gated.conf" 2>/dev/null; then
        log_event "AUTO-ALLOW (early-boot whitelist)"
        exec "$REAL_BIN" "$@"
    fi
    log_event "DENIED (no display / dialog failed)"
    exit 0
fi

case "$CHOICE" in
    *"Allow (this session)"*)
        # Verify password
        PASS=$(DISPLAY="$DISPLAY" kdialog --title "FLuX Gate — Authenticate" \
            --password "Enter FLuX Gate password to allow <b>$BIN_NAME</b>:" 2>/dev/null)
        INPUT_HASH=$(echo -n "$PASS" | openssl dgst -sha512 -binary | base64)
        STORED_HASH=$(cat "$GATE_HASH" 2>/dev/null)
        if [[ "$INPUT_HASH" == "$STORED_HASH" ]]; then
            mkdir -p "$SESSION_DIR"
            touch "$SESSION_TOKEN"
            log_event "ALLOWED (session)"
            exec "$REAL_BIN" "$@"
        else
            log_event "DENIED (bad password)"
            DISPLAY="$DISPLAY" kdialog --title "FLuX Gate" --error "Authentication failed." 2>/dev/null
            exit 1
        fi
        ;;
    *"Allow Once"*)
        PASS=$(DISPLAY="$DISPLAY" kdialog --title "FLuX Gate — Authenticate" \
            --password "Enter FLuX Gate password to allow <b>$BIN_NAME</b> once:" 2>/dev/null)
        INPUT_HASH=$(echo -n "$PASS" | openssl dgst -sha512 -binary | base64)
        STORED_HASH=$(cat "$GATE_HASH" 2>/dev/null)
        if [[ "$INPUT_HASH" == "$STORED_HASH" ]]; then
            log_event "ALLOWED (once)"
            exec "$REAL_BIN" "$@"
        else
            log_event "DENIED (bad password)"
            DISPLAY="$DISPLAY" kdialog --title "FLuX Gate" --error "Authentication failed." 2>/dev/null
            exit 1
        fi
        ;;
    *"Deny"*)
        log_event "DENIED (user choice)"
        exit 0
        ;;
    *"Block"*)
        log_event "BLOCKED (permanent)"
        echo "BLOCK:${BIN_NAME}" >> "$GATE_DIR/gated.conf"
        DISPLAY="$DISPLAY" kdialog --title "FLuX Gate" \
            --msgbox "<b>$BIN_NAME</b> has been permanently blocked.<br><br>To unblock:<br><code>sudo flux-privilege-gate.sh --unblock $BIN_NAME</code>" 2>/dev/null
        exit 0
        ;;
    *"Investigate"*)
        INFO="<b>Binary:</b> $REAL_BIN<br>"
        INFO+="<b>SHA256:</b> $(sha256sum "$REAL_BIN" | cut -d' ' -f1)<br>"
        INFO+="<b>Package:</b> $(pacman -Qo "$REAL_BIN" 2>/dev/null || echo 'unknown')<br>"
        INFO+="<b>Size:</b> $(du -h "$REAL_BIN" | cut -f1)<br>"
        INFO+="<b>Modified:</b> $(stat -c '%y' "$REAL_BIN")<br>"
        INFO+="<b>Permissions:</b> $(stat -c '%a %U:%G' "$REAL_BIN")<br>"
        INFO+="<b>Arguments:</b> $*<br>"
        
        DISPLAY="$DISPLAY" kdialog --title "FLuX Gate — Investigation: $BIN_NAME" \
            --yesno "$INFO<br><br>Allow this process to run?" 2>/dev/null
        if [[ $? -eq 0 ]]; then
            PASS=$(DISPLAY="$DISPLAY" kdialog --title "FLuX Gate — Authenticate" \
                --password "Enter FLuX Gate password:" 2>/dev/null)
            INPUT_HASH=$(echo -n "$PASS" | openssl dgst -sha512 -binary | base64)
            STORED_HASH=$(cat "$GATE_HASH" 2>/dev/null)
            if [[ "$INPUT_HASH" == "$STORED_HASH" ]]; then
                log_event "ALLOWED (after investigation)"
                exec "$REAL_BIN" "$@"
            else
                log_event "DENIED (bad password after investigation)"
                exit 1
            fi
        else
            log_event "DENIED (after investigation)"
            exit 0
        fi
        ;;
    *)
        log_event "DENIED (unknown choice)"
        exit 0
        ;;
esac
WRAPPER_EOF
}

# ── Add a binary to the gate ─────────────────────────────────────────────────
gate_add() {
    local bin_path="$1"
    local bin_name
    bin_name=$(basename "$bin_path")
    
    # Resolve full path
    if [[ ! -f "$bin_path" ]]; then
        bin_path=$(which "$bin_name" 2>/dev/null || true)
        [[ -f "$bin_path" ]] || fail "Binary not found: $1"
    fi
    
    local real_path="${bin_path}.real"
    
    # Already gated?
    if [[ -f "$real_path" ]]; then
        warn "$bin_name is already gated."
        return
    fi
    
    # Move real binary
    mv "$bin_path" "$real_path"
    chmod 755 "$real_path"
    
    # Generate and install wrapper
    generate_wrapper "$real_path" | \
        sed "s|__REAL_BIN__|${real_path}|g" | \
        sed "s|__BIN_NAME__|${bin_name}|g" \
        > "$bin_path"
    chmod 755 "$bin_path"
    
    # Protect the real binary
    chattr +i "$real_path"
    
    # Record in config
    echo "GATE:${bin_name}:${bin_path}:$(date -Iseconds)" >> "$GATE_CONF"
    
    ok "Gated: $bin_name ($bin_path)"
    log "  Real binary: $real_path (immutable)"
}

# ── Remove a binary from the gate ────────────────────────────────────────────
gate_remove() {
    local bin_path="$1"
    local bin_name
    bin_name=$(basename "$bin_path")
    
    if [[ ! -f "$bin_path" ]]; then
        bin_path=$(grep "GATE:${bin_name}:" "$GATE_CONF" 2>/dev/null | tail -1 | cut -d: -f3)
        [[ -f "$bin_path" ]] || fail "Cannot find gated binary: $1"
    fi
    
    local real_path="${bin_path}.real"
    
    if [[ ! -f "$real_path" ]]; then
        warn "$bin_name doesn't appear to be gated (no .real file)."
        return
    fi
    
    # Unlock and restore
    chattr -i "$real_path" 2>/dev/null || true
    mv "$real_path" "$bin_path"
    
    # Remove from config
    sed -i "/GATE:${bin_name}:/d" "$GATE_CONF"
    sed -i "/BLOCK:${bin_name}$/d" "$GATE_CONF"
    
    # Clean session token
    rm -f "$SESSION_DIR/${bin_name}.allowed"
    
    ok "Ungated: $bin_name (original restored)"
}

# ── Unblock a permanently blocked binary ──────────────────────────────────────
gate_unblock() {
    local bin_name="$1"
    sed -i "/BLOCK:${bin_name}$/d" "$GATE_CONF"
    ok "Unblocked: $bin_name"
}

# ── List gated binaries ──────────────────────────────────────────────────────
gate_list() {
    log "Gated binaries:"
    echo ""
    if [[ ! -s "$GATE_CONF" ]]; then
        echo "  (none)"
        return
    fi
    
    while IFS=: read -r type name path timestamp; do
        case "$type" in
            GATE)
                local status="${GRN}GATED${RST}"
                if grep -q "^BLOCK:${name}$" "$GATE_CONF"; then
                    status="${RED}BLOCKED${RST}"
                fi
                if [[ -f "$SESSION_DIR/${name}.allowed" ]]; then
                    status="${YLW}ALLOWED (session)${RST}"
                fi
                echo -e "  ${CYAN}${name}${RST}  →  ${path}  [${status}]  since ${timestamp}"
                ;;
        esac
    done < "$GATE_CONF"
    
    echo ""
    log "Permanently blocked:"
    grep "^BLOCK:" "$GATE_CONF" 2>/dev/null | cut -d: -f2 | while read -r name; do
        echo -e "  ${RED}✗${RST} $name"
    done || echo "  (none)"
}

# ── Mark for early-boot (auto-allow before display is ready) ──────────────────
gate_early() {
    local bin_name="$1"
    echo "EARLY:${bin_name}" >> "$GATE_CONF"
    ok "Marked $bin_name for early-boot auto-allow"
}

# ── Flush session tokens (re-lock everything) ────────────────────────────────
gate_flush() {
    rm -f "$SESSION_DIR"/*.allowed
    ok "All session tokens flushed — all gated binaries will prompt again"
}

# ── Change gate password ─────────────────────────────────────────────────────
gate_passwd() {
    log "Change FLuX Privilege Gate password."
    read -rsp "  Current password: " old_pass; echo
    OLD_HASH=$(echo -n "$old_pass" | openssl dgst -sha512 -binary | base64)
    STORED_HASH=$(cat "$GATE_HASH" 2>/dev/null)
    
    if [[ "$OLD_HASH" != "$STORED_HASH" ]]; then
        fail "Wrong password."
    fi
    
    read -rsp "  New password:     " pass1; echo
    read -rsp "  Confirm:          " pass2; echo
    if [[ "$pass1" == "$pass2" ]] && [[ -n "$pass1" ]]; then
        echo -n "$pass1" | openssl dgst -sha512 -binary | base64 > "$GATE_HASH"
        ok "Password changed."
    else
        fail "Passwords don't match."
    fi
}

# ── Main ──────────────────────────────────────────────────────────────────────
init_gate

case "${1:-}" in
    --add)
        ensure_password
        shift
        for bin in "$@"; do
            gate_add "$bin"
        done
        ;;
    --add-batch)
        ensure_password
        log "Enter binary paths/names to gate (one per line, empty line to finish):"
        while read -rp "  > " bin; do
            [[ -n "$bin" ]] || break
            gate_add "$bin"
        done
        ;;
    --remove)
        shift
        for bin in "$@"; do
            gate_remove "$bin"
        done
        ;;
    --unblock)
        shift
        gate_unblock "$1"
        ;;
    --list)
        gate_list
        ;;
    --early)
        shift
        gate_early "$1"
        ;;
    --flush)
        gate_flush
        ;;
    --passwd)
        gate_passwd
        ;;
    *)
        echo "FLuX Privilege Gate — Password-gated process control"
        echo ""
        echo "Usage:"
        echo "  sudo $0 --add <binary_path> [...]    Gate one or more binaries"
        echo "  sudo $0 --add-batch                   Interactive batch mode"
        echo "  sudo $0 --remove <binary_path> [...]  Restore original binaries"
        echo "  sudo $0 --unblock <name>              Remove permanent block"
        echo "  sudo $0 --list                        Show all gated binaries"
        echo "  sudo $0 --early <name>                Auto-allow during early boot"
        echo "  sudo $0 --flush                       Reset all session tokens"
        echo "  sudo $0 --passwd                      Change gate password"
        echo ""
        echo "Log: $GATE_LOG"
        ;;
esac
