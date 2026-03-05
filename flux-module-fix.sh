#!/bin/bash
# FLuX Module Fix Script — fixes Modules 06, 07, 10, 12
# Run as: sudo bash flux-module-fix.sh

set -euo pipefail

CYAN='\033[0;36m'
GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

log() { echo -e "${CYAN}[FLuX-Fix]${NC} $1"; }
pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }

if [[ $EUID -ne 0 ]]; then
    fail "Must run as root: sudo bash flux-module-fix.sh"
    exit 1
fi

echo ""
echo -e "${CYAN}╔══════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   FLuX Module Fix Script                 ║${NC}"
echo -e "${CYAN}║   Fixing: 06-Auditd, 07-USB,            ║${NC}"
echo -e "${CYAN}║           10-Fail2ban, 12-Logging        ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════╝${NC}"
echo ""

# ============================================================
# MODULE 06: AUDITD
# Issue: -e 2 (immutable) was loaded into kernel during install.
# Auditd can't reload rules when audit subsystem is locked.
# Fix: Reset kernel audit state, then start the daemon.
# ============================================================
log "Module 06: Fixing auditd..."

# Check if audit rules are immutable in kernel
AUDIT_STATUS=$(auditctl -s 2>/dev/null | grep "enabled" || echo "enabled 2")
if echo "$AUDIT_STATUS" | grep -q "enabled 2"; then
    log "Audit rules are locked (immutable -e 2). This requires a reboot to unlock."
    log "For now, configuring auditd to start correctly on next boot."
fi

# Ensure the log directory exists
mkdir -p /var/log/audit
chmod 0700 /var/log/audit

# Ensure the rules file is properly structured (it already is, but verify)
RULES_FILE="/etc/audit/rules.d/flux.rules"
if [[ -f "$RULES_FILE" ]]; then
    # Verify -D is first non-comment line
    FIRST_RULE=$(grep -v '^#' "$RULES_FILE" | grep -v '^$' | head -1)
    if [[ "$FIRST_RULE" != "-D" ]]; then
        log "Rules file needs reordering — -D must be first"
    else
        pass "Rules file structure is correct"
    fi
else
    # Check if rules are in a different filename
    RULES_COUNT=$(ls /etc/audit/rules.d/*.rules 2>/dev/null | wc -l)
    if [[ $RULES_COUNT -gt 0 ]]; then
        pass "Rules files found in /etc/audit/rules.d/"
    fi
fi

# Enable auditd for next boot
systemctl enable auditd 2>/dev/null || true

# Try to start it (may fail if -e 2 is active)
if systemctl start auditd 2>/dev/null; then
    pass "Module 06: auditd started successfully"
else
    log "Module 06: auditd will start after reboot (kernel audit lock active)"
    log "This is expected — the install set -e 2 (immutable) in the kernel"
fi

# ============================================================
# MODULE 07: USB DEVICE AUTHORIZATION
# Issue: 99-flux-usb.rules was never created
# Fix: Create kernel-level USB authorization rules
# ============================================================
log "Module 07: Creating USB device authorization rules..."

cat > /etc/udev/rules.d/99-flux-usb.rules << 'USBRULES'
# FLuX Module 07: USB Device Authorization
# Default-deny for new USB devices, except HID (keyboard/mouse) and hubs

# Allow USB hubs (needed for device enumeration)
ACTION=="add", SUBSYSTEM=="usb", ATTR{bDeviceClass}=="09", GOTO="flux_usb_end"

# Allow HID devices (keyboards, mice) — essential for interaction
ACTION=="add", SUBSYSTEM=="usb", ATTR{bInterfaceClass}=="03", GOTO="flux_usb_end"

# Allow already-authorized devices
ACTION=="add", SUBSYSTEM=="usb", ATTR{authorized}=="1", GOTO="flux_usb_end"

# Block USB mass storage by default
ACTION=="add", SUBSYSTEM=="usb", ATTR{bInterfaceClass}=="08", \
    ATTR{authorized}="0", \
    RUN+="/usr/bin/logger -t FLuX-USB 'BLOCKED mass storage device: vendor=%s{idVendor} product=%s{idProduct} serial=%s{serial}'"

# Log all new USB device connections
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", \
    RUN+="/usr/bin/logger -t FLuX-USB 'NEW device: vendor=%s{idVendor} product=%s{idProduct} serial=%s{serial} authorized=%s{authorized}'"

# Log USB device removals
ACTION=="remove", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", \
    RUN+="/usr/bin/logger -t FLuX-USB 'REMOVED device: vendor=%s{idVendor} product=%s{idProduct}'"

LABEL="flux_usb_end"
USBRULES

chmod 644 /etc/udev/rules.d/99-flux-usb.rules

# Reload udev rules
udevadm control --reload-rules
udevadm trigger

pass "Module 07: USB authorization rules created and loaded"

# ============================================================
# MODULE 10: FAIL2BAN
# Issue: Not installed
# Fix: Install, configure for SSH, enable
# ============================================================
log "Module 10: Installing fail2ban..."

pacman -S fail2ban --noconfirm

# Create FLuX-specific fail2ban config
mkdir -p /etc/fail2ban/jail.d

cat > /etc/fail2ban/jail.d/flux.conf << 'F2BCONF'
# FLuX Module 10: Fail2ban Configuration

[DEFAULT]
# Ban for 1 hour after 3 failures within 10 minutes
bantime = 3600
findtime = 600
maxretry = 3
banaction = nftables-multiport
backend = systemd

[sshd]
enabled = true
port = ssh
filter = sshd
maxretry = 3
bantime = 3600

# Recidive — ban repeat offenders for 1 week
[recidive]
enabled = true
filter = recidive
logpath = /var/log/fail2ban.log
banaction = nftables-allports
bantime = 604800
findtime = 86400
maxretry = 3
F2BCONF

# Enable and start
systemctl enable --now fail2ban
pass "Module 10: fail2ban installed, configured, and running"

# ============================================================
# MODULE 12: CENTRALIZED LOGGING (syslog-ng)
# Issue: rsyslog not in Arch repos
# Fix: Install syslog-ng (official Arch package), configure
# ============================================================
log "Module 12: Installing syslog-ng..."

pacman -S syslog-ng --noconfirm

# Create FLuX logging filter for syslog-ng
mkdir -p /etc/syslog-ng/conf.d

cat > /etc/syslog-ng/conf.d/flux.conf << 'SYSLOGCONF'
# FLuX Module 12: Centralized Logging Configuration

# Collect all FLuX-tagged messages into a dedicated log
filter f_flux {
    match("FLuX" value("MESSAGE")) or
    match("flux_" value("MESSAGE")) or
    program("flux_archd") or
    program("FLuX-USB") or
    program("FLuX-NET");
};

destination d_flux {
    file("/var/log/flux/flux.log"
        create-dirs(yes)
        dir-perm(0750)
        perm(0640)
        template("${ISODATE} ${HOST} ${PROGRAM}[${PID}]: ${MESSAGE}\n")
    );
};

destination d_flux_security {
    file("/var/log/flux/security.log"
        create-dirs(yes)
        dir-perm(0750)
        perm(0640)
    );
};

# FLuX general log
log {
    source(s_sys);
    filter(f_flux);
    destination(d_flux);
};

# Security events (auth, authpriv)
filter f_security {
    facility(auth, authpriv);
};

log {
    source(s_sys);
    filter(f_security);
    destination(d_flux_security);
};
SYSLOGCONF

# Create log directory
mkdir -p /var/log/flux
chmod 0750 /var/log/flux

# Enable and start
systemctl enable --now syslog-ng@default
pass "Module 12: syslog-ng installed, FLuX logging configured, and running"

# ============================================================
# SUMMARY
# ============================================================
echo ""
echo -e "${CYAN}╔══════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   FLuX Module Fix — Summary              ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════════╝${NC}"
echo ""

echo "Module 06 (Auditd):"
systemctl is-active auditd 2>/dev/null && pass "  Running" || log "  Will start after reboot (kernel audit immutable lock)"

echo "Module 07 (USB):"
[[ -f /etc/udev/rules.d/99-flux-usb.rules ]] && pass "  Rules installed" || fail "  Rules missing"

echo "Module 10 (Fail2ban):"
systemctl is-active fail2ban 2>/dev/null && pass "  Running" || fail "  Not running"

echo "Module 12 (Logging):"
systemctl is-active syslog-ng@default 2>/dev/null && pass "  Running" || fail "  Not running"

echo ""
log "If auditd is not running, reboot to clear the immutable lock."
log "After reboot, verify: sudo systemctl status auditd"
echo ""
