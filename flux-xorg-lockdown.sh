#!/usr/bin/env bash
# ============================================================================
# FLuX Xorg Lockdown — Install clean xorg.conf & prevent kscreen overwrites
# Run as root: sudo bash flux-xorg-lockdown.sh
# ============================================================================
set -euo pipefail

CYAN='\033[0;36m'
RED='\033[0;31m'
GRN='\033[0;32m'
YLW='\033[1;33m'
RST='\033[0m'

log()  { echo -e "${CYAN}[FLuX]${RST} $*"; }
ok()   { echo -e "${GRN}  ✓${RST} $*"; }
warn() { echo -e "${YLW}  ⚠${RST} $*"; }
fail() { echo -e "${RED}  ✗${RST} $*"; exit 1; }

[[ $EUID -eq 0 ]] || fail "Must run as root (sudo)"

XORG_CONF="/etc/X11/xorg.conf"
XORG_DIR="/etc/X11/xorg.conf.d"
KSCREEN_DIR_SYS="/usr/share/kscreen"

# ── Step 0: Detect actual PCI bus IDs ──────────────────────────────────────
log "Detecting GPU PCI bus IDs..."
mapfile -t GPU_ADDRS < <(lspci | grep -i 'vga\|3d\|display' | awk '{print $1}')

if [[ ${#GPU_ADDRS[@]} -lt 2 ]]; then
    warn "Expected 2 GPUs, found ${#GPU_ADDRS[@]}. You may need to adjust BusID manually."
fi

echo ""
log "Found GPUs:"
for addr in "${GPU_ADDRS[@]}"; do
    desc=$(lspci -s "$addr" | cut -d: -f3-)
    # Convert hex bus ID (e.g., c1:00.0) to decimal for Xorg (PCI:193:0:0)
    bus=$(echo "$addr" | cut -d: -f1)
    dev_fn=$(echo "$addr" | cut -d: -f2)
    dev=$(echo "$dev_fn" | cut -d. -f1)
    fn=$(echo "$dev_fn" | cut -d. -f2)
    bus_dec=$((16#$bus))
    dev_dec=$((16#$dev))
    fn_dec=$fn
    echo -e "  ${CYAN}PCI:${bus_dec}:${dev_dec}:${fn_dec}${RST} — $desc"
done

echo ""
log "NOTE: The xorg.conf has placeholder BusIDs (PCI:193:0:0 and PCI:194:0:0)."
log "If the detected addresses above differ, edit /etc/X11/xorg.conf BEFORE rebooting."
echo ""

# ── Step 1: Backup existing Xorg configs ───────────────────────────────────
log "Backing up existing Xorg configuration..."

if [[ -f "$XORG_CONF" ]]; then
    # Remove immutable flag if previously set
    chattr -i "$XORG_CONF" 2>/dev/null || true
    cp "$XORG_CONF" "${XORG_CONF}.bak.$(date +%s)"
    ok "Backed up existing xorg.conf"
fi

# Backup and neutralize xorg.conf.d snippets that could interfere
if [[ -d "$XORG_DIR" ]]; then
    for f in "$XORG_DIR"/*; do
        [[ -f "$f" ]] || continue
        chattr -i "$f" 2>/dev/null || true
        mv "$f" "${f}.disabled"
        ok "Disabled: $(basename "$f")"
    done
fi

# ── Step 2: Install clean xorg.conf ───────────────────────────────────────
log "Installing FLuX xorg.conf..."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLUX_CONF="$SCRIPT_DIR/flux-xorg.conf"

if [[ ! -f "$FLUX_CONF" ]]; then
    fail "flux-xorg.conf not found alongside this script. Place both files together."
fi

cp "$FLUX_CONF" "$XORG_CONF"
chmod 644 "$XORG_CONF"
ok "Installed to $XORG_CONF"

# ── Step 3: Muzzle kscreen backend ────────────────────────────────────────
log "Preventing kscreen from overwriting display config..."

# 3a. Disable kscreen_backend_launcher autostart for all users
KSCREEN_AUTOSTART="/etc/xdg/autostart/kscreen.desktop"
if [[ -f "$KSCREEN_AUTOSTART" ]]; then
    chattr -i "$KSCREEN_AUTOSTART" 2>/dev/null || true
    sed -i 's/^Hidden=.*/Hidden=true/' "$KSCREEN_AUTOSTART" 2>/dev/null || \
        echo "Hidden=true" >> "$KSCREEN_AUTOSTART"
    ok "kscreen autostart disabled"
fi

# 3b. Mask the kscreen backend output directory (per-user)
# This prevents kscreen from saving its own layout configs
for HOME_DIR in /home/*/; do
    KSCREEN_USER="${HOME_DIR}.local/share/kscreen"
    if [[ -d "$KSCREEN_USER" ]]; then
        rm -rf "$KSCREEN_USER"
    fi
    mkdir -p "$KSCREEN_USER"
    chmod 000 "$KSCREEN_USER"
    chattr +i "$KSCREEN_USER"
    ok "Locked kscreen data dir: $KSCREEN_USER"
done

# 3c. Disable kscreen via kwinrc
for HOME_DIR in /home/*/; do
    KWINRC="${HOME_DIR}.config/kwinrc"
    USR=$(basename "$HOME_DIR")
    if [[ -f "$KWINRC" ]]; then
        # Remove any existing [Plugins] kscreen entry, add disabled
        sed -i '/^kscreenEnabled=/d' "$KWINRC"
        if grep -q '^\[Plugins\]' "$KWINRC"; then
            sed -i '/^\[Plugins\]/a kscreenEnabled=false' "$KWINRC"
        else
            echo -e "\n[Plugins]\nkscreenEnabled=false" >> "$KWINRC"
        fi
    else
        mkdir -p "$(dirname "$KWINRC")"
        echo -e "[Plugins]\nkscreenEnabled=false" > "$KWINRC"
        chown "${USR}:${USR}" "$KWINRC"
    fi
    ok "kscreen plugin disabled in kwinrc for $USR"
done

# ── Step 4: Lock the xorg.conf immutable ──────────────────────────────────
log "Setting immutable flag on xorg.conf..."
chattr +i "$XORG_CONF"
ok "xorg.conf is now IMMUTABLE (requires chattr -i to edit)"

# ── Step 5: Verify ────────────────────────────────────────────────────────
echo ""
log "Verification:"
lsattr "$XORG_CONF"
echo ""

# Show the layout visually
log "Your monitor layout:"
echo ""
echo -e "    ${CYAN}┌──────────────────┐${RST}"
echo -e "    ${CYAN}│    (empty)       │  ┌──────────────────┐${RST}"
echo -e "    ${CYAN}│                  │  │   HDMI-1-0       │${RST}"
echo -e "    ${CYAN}│                  │  │   3840x2160@60   │${RST}"
echo -e "    ${CYAN}│                  │  │   pos: 3840,0    │${RST}"
echo -e "    ${CYAN}└──────────────────┘  └──────────────────┘${RST}"
echo -e "    ${CYAN}┌──────────────────┐  ┌──────────────────┐  ┌──────────────────┐${RST}"
echo -e "    ${CYAN}│   DP-4.8         │  │   DP-1-0         │  │   DP-1-2         │${RST}"
echo -e "    ${CYAN}│   3840x2160@60   │  │   3840x2160@144  │  │   3840x2160@60   │${RST}"
echo -e "    ${CYAN}│   pos: 0,2160    │  │   pos: 3840,2160 │  │   pos: 7680,2160 │${RST}"
echo -e "    ${CYAN}│   [PRIMARY]      │  │   [GPU1]         │  │   [GPU1]         │${RST}"
echo -e "    ${CYAN}└──────────────────┘  └──────────────────┘  └──────────────────┘${RST}"
echo ""
echo -e "    Canvas: ${CYAN}11520 x 4320${RST}  •  DPI: ${CYAN}~140${RST}"
echo ""

log "Done. Reboot to apply: ${YLW}sudo reboot${RST}"
log "To unlock later: ${YLW}sudo chattr -i /etc/X11/xorg.conf${RST}"
