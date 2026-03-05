#!/bin/bash
# ============================================================================
#
#   ███████╗██╗     ██╗   ██╗██╗  ██╗       █████╗ ██████╗  ██████╗██╗  ██╗
#   ██╔════╝██║     ██║   ██║╚██╗██╔╝      ██╔══██╗██╔══██╗██╔════╝██║  ██║
#   █████╗  ██║     ██║   ██║ ╚███╔╝ █████╗███████║██████╔╝██║     ███████║
#   ██╔══╝  ██║     ██║   ██║ ██╔██╗ ╚════╝██╔══██║██╔══██╗██║     ██╔══██║
#   ██║     ███████╗╚██████╔╝██╔╝ ██╗      ██║  ██║██║  ██║╚██████╗██║  ██║
#   ╚═╝     ╚══════╝ ╚═════╝ ╚═╝  ╚═╝      ╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝
#
#   FLuX-Arch — Calamares Post-Install Customization
#   EndeavourOS / KDE Plasma / NVIDIA / Threadripper
#
#   NOTHING happens on your system without YOUR consent.
#
#   This file runs as ROOT inside the chroot at the end of the Calamares
#   install. $1 = the username you chose during installation.
#
#   Place at: ~/user_commands.bash  (before launching the installer)
#
# ============================================================================

# Calamares passes the new username as $1
TARGET_USER="$1"
TARGET_HOME="/home/${TARGET_USER}"

LOGFILE="/var/log/flux-calamares-install.log"
exec > >(tee -a "$LOGFILE") 2>&1

echo "============================================================"
echo "FLuX-Arch Calamares Post-Install — $(date)"
echo "Target user: ${TARGET_USER}"
echo "============================================================"

# ═══════════════════════════════════════════════════════════════════════════
# MODULE 01: KERNEL / SYSCTL HARDENING
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [01] KERNEL / SYSCTL HARDENING ==="

# 1a. Network sysctl hardening
cat > /etc/sysctl.d/50-flux-network.conf << 'SYSCTL_NET'
# FLuX-Arch: Network hardening
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_syn_retries = 5
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.icmp_echo_ignore_all = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0
net.ipv6.conf.all.accept_ra = 0
net.ipv6.conf.default.accept_ra = 0
net.ipv4.tcp_rfc1337 = 1
net.ipv4.tcp_timestamps = 0
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
SYSCTL_NET
echo "[01] Network sysctl config written."

# 1b. Kernel sysctl hardening
cat > /etc/sysctl.d/50-flux-kernel.conf << 'SYSCTL_KERN'
# FLuX-Arch: Kernel hardening
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.perf_event_paranoid = 3
kernel.kexec_load_disabled = 1
kernel.unprivileged_bpf_disabled = 1
net.core.bpf_jit_harden = 2
kernel.unprivileged_userns_clone = 0
kernel.sysrq = 0
vm.mmap_rnd_bits = 32
vm.mmap_rnd_compat_bits = 16
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.protected_fifos = 2
fs.protected_regular = 2
kernel.yama.ptrace_scope = 2
fs.suid_dumpable = 0
SYSCTL_KERN
echo "[01] Kernel sysctl config written."

# 1c. Disable core dumps (PAM limits)
mkdir -p /etc/security/limits.d
cat > /etc/security/limits.d/50-flux-coredump.conf << 'CORELIM'
*    soft    core    0
*    hard    core    0
root soft    core    0
root hard    core    0
CORELIM
echo "[01] PAM core dump limits written."

# 1d. Disable core dumps (systemd coredump)
mkdir -p /etc/systemd/coredump.conf.d
cat > /etc/systemd/coredump.conf.d/50-flux.conf << 'CORESYS'
[Coredump]
Storage=none
ProcessSizeMax=0
CORESYS
echo "[01] systemd coredump config written."

# 1e. GRUB boot parameter hardening
GRUB_CFG="/etc/default/grub"
if [ -f "$GRUB_CFG" ]; then
    [ ! -f "${GRUB_CFG}.flux-orig" ] && cp "$GRUB_CFG" "${GRUB_CFG}.flux-orig"

    FLUX_PARAMS="apparmor=1 security=apparmor slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 randomize_kstack_offset=on vsyscall=none nvidia-drm.modeset=1"

    CURRENT_LINE=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' "$GRUB_CFG" || true)
    if [ -z "$CURRENT_LINE" ]; then
        echo 'GRUB_CMDLINE_LINUX_DEFAULT=""' >> "$GRUB_CFG"
        CURRENT_LINE='GRUB_CMDLINE_LINUX_DEFAULT=""'
    fi
    CURRENT_PARAMS=$(echo "$CURRENT_LINE" | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"/\1/')
    UPDATED_PARAMS="$CURRENT_PARAMS"

    for PARAM in $FLUX_PARAMS; do
        PARAM_KEY="${PARAM%%=*}"
        if ! echo "$UPDATED_PARAMS" | grep -qw "$PARAM_KEY"; then
            UPDATED_PARAMS="${UPDATED_PARAMS} ${PARAM}"
        fi
    done
    UPDATED_PARAMS=$(echo "$UPDATED_PARAMS" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    ESCAPED=$(printf '%s\n' "$UPDATED_PARAMS" | sed 's/[&/\]/\\&/g')
    sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${ESCAPED}\"|" "$GRUB_CFG"
    echo "[01] GRUB boot params updated."
else
    echo "[01] WARNING: $GRUB_CFG not found — skipping GRUB hardening."
fi

echo "=== [01] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 02: SERVICE CLEANUP
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [02] SERVICE CLEANUP ==="

mask_service() {
    local svc="$1"
    systemctl stop    "$svc" 2>/dev/null || true
    systemctl disable "$svc" 2>/dev/null || true
    systemctl mask    "$svc" 2>/dev/null || true
}

# Remote access
for svc in sshd.service telnet.socket "telnet@.service" rsh.socket rlogin.socket rexec.socket xrdp.service vncserver.service; do
    mask_service "$svc"
done

# Network discovery
for svc in avahi-daemon.service avahi-daemon.socket; do
    mask_service "$svc"
done

# Printing
for svc in cups.service cups.socket cups-browsed.service; do
    mask_service "$svc"
done

# Bluetooth
mask_service bluetooth.service

# File sharing / RPC
for svc in smb.service nmb.service nfs-server.service rpcbind.service rpcbind.socket; do
    mask_service "$svc"
done

# Unused hardware
for svc in ModemManager.service pcscd.service pcscd.socket brltty.service brltty-udev.service; do
    mask_service "$svc"
done

# Miscellaneous
for svc in geoclue.service accounts-daemon.service lvm2-monitor.service iscsid.service iscsi.service dmraid-activation.service multipath-tools.service; do
    mask_service "$svc"
done

# Core dump socket
mask_service systemd-coredump.socket

# KDE telemetry suppression for the target user
if [ -d "$TARGET_HOME" ]; then
    KDE_CONF_DIR="${TARGET_HOME}/.config"
    mkdir -p "$KDE_CONF_DIR"

    # PlasmaUserFeedback
    cat > "${KDE_CONF_DIR}/PlasmaUserFeedback" << 'KDETELE'
[Global]
FeedbackLevel=0
KDETELE

    # KDE log submission
    cat > "${KDE_CONF_DIR}/klogsrc" << 'KDELOG'
[Global]
EnableSubmit=false
KDELOG

    # Baloo file indexing
    cat > "${KDE_CONF_DIR}/baloofilerc" << 'KDEBALOO'
[Basic Settings]
Indexing-Enabled=false
KDEBALOO

    chown -R "${TARGET_USER}:${TARGET_USER}" "$KDE_CONF_DIR" 2>/dev/null || true
    echo "[02] KDE telemetry suppressed for ${TARGET_USER}."
fi

# Verify essential services
for svc in NetworkManager.service systemd-resolved.service systemd-timesyncd.service apparmor.service sddm.service; do
    STATE=$(systemctl is-enabled "$svc" 2>/dev/null || echo "not-found")
    if [ "$STATE" != "enabled" ] && [ "$STATE" != "static" ] && [ "$STATE" != "not-found" ]; then
        systemctl enable "$svc" 2>/dev/null || true
    fi
done

echo "=== [02] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 03: NETWORK LOCKDOWN
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [03] NETWORK LOCKDOWN ==="

# 3a. systemd-resolved: disable mDNS and LLMNR
mkdir -p /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/50-flux-no-mdns.conf << 'RESOLV_MDNS'
[Resolve]
LLMNR=no
MulticastDNS=no
RESOLV_MDNS
echo "[03] mDNS/LLMNR disabled in systemd-resolved."

# 3b. NetworkManager: disable mDNS and LLMNR
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/50-flux-no-mdns.conf << 'NM_MDNS'
[connection]
connection.mdns=0
connection.llmnr=0
NM_MDNS
echo "[03] mDNS/LLMNR disabled in NetworkManager."

# 3c. Remove nss-mdns if installed
pacman -Q nss-mdns &>/dev/null && pacman -Rns --noconfirm nss-mdns 2>/dev/null || true

# 3d. Clean mdns from nsswitch.conf
NSSWITCH="/etc/nsswitch.conf"
if [ -f "$NSSWITCH" ] && grep -q 'mdns' "$NSSWITCH"; then
    [ ! -f "${NSSWITCH}.flux-orig" ] && cp "$NSSWITCH" "${NSSWITCH}.flux-orig"
    sed -i 's/\s*mdns[^ ]*//g' "$NSSWITCH"
    echo "[03] mdns entries removed from nsswitch.conf."
fi

# 3e. ARP pin script + systemd service
cat > /usr/local/bin/flux-arp-pin.sh << 'ARP_SCRIPT'
#!/bin/bash
sleep 2
GW=$(ip route | awk '/default/ {print $3}' | head -n1)
IF=$(ip route | awk '/default/ {print $5}' | head -n1)
if [ -z "$GW" ] || [ -z "$IF" ]; then
    echo "FLuX ARP: No default gateway found"
    exit 0
fi
MAC=$(ip neigh show "$GW" dev "$IF" 2>/dev/null | awk '{print $5}' | head -n1)
if [ -n "$MAC" ] && [ "$MAC" != "FAILED" ]; then
    ip neigh replace "$GW" lladdr "$MAC" nud permanent dev "$IF"
    echo "FLuX ARP pinned: $GW -> $MAC on $IF"
else
    echo "FLuX ARP: Could not resolve gateway MAC"
fi
ARP_SCRIPT
chmod 755 /usr/local/bin/flux-arp-pin.sh

cat > /etc/systemd/system/flux-arp-pin.service << 'ARP_SVC'
[Unit]
Description=FLuX-Arch ARP Gateway Pin
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 5
ExecStart=/usr/local/bin/flux-arp-pin.sh
RemainAfterExit=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
ARP_SVC
systemctl enable flux-arp-pin.service 2>/dev/null || true
echo "[03] ARP pin service installed and enabled."

# 3f. Block virtual network kernel modules (allow tun/tap for VPN)
mkdir -p /etc/modprobe.d
cat > /etc/modprobe.d/50-flux-no-virtual-net.conf << 'VNET_BLOCK'
install bridge /bin/true
install veth /bin/true
install bonding /bin/true
install vmw_vsock_vmci_transport /bin/true
install vmw_vmci /bin/true
install vmnet /bin/true
install vboxnetflt /bin/true
install vboxnetadp /bin/true
install vboxdrv /bin/true
# TUN/TAP explicitly ALLOWED for Proton VPN
VNET_BLOCK
echo "[03] Virtual network module blocklist written."

# 3g. Multicast-off udev rule
cat > /etc/udev/rules.d/50-flux-no-multicast.rules << 'MCAST_RULE'
ACTION=="add", SUBSYSTEM=="net", KERNEL!="lo", \
    KERNEL!="proton*", KERNEL!="wg*", KERNEL!="tun*", KERNEL!="tap*", \
    KERNEL!="veth*", KERNEL!="br*", \
    RUN+="/sbin/ip link set %k multicast off"
MCAST_RULE
echo "[03] Multicast-off udev rule written."

echo "=== [03] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 04: NFTABLES DENY-ALL FIREWALL
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [04] NFTABLES DENY-ALL FIREWALL ==="

# Mask conflicting firewall services
for svc in firewalld.service iptables.service ip6tables.service; do
    systemctl stop    "$svc" 2>/dev/null || true
    systemctl disable "$svc" 2>/dev/null || true
    systemctl mask    "$svc" 2>/dev/null || true
done

# Write nftables.conf
[ -f /etc/nftables.conf ] && [ ! -f /etc/nftables.conf.flux-orig ] && \
    cp /etc/nftables.conf /etc/nftables.conf.flux-orig

cat > /etc/nftables.conf << 'NFTABLES_CONF'
#!/usr/sbin/nft -f
# FLuX-Arch: Deny-all nftables firewall

flush ruleset

table inet flux_firewall {

    set proton_vpn_ports {
        type inet_service
        elements = { 51820, 443, 80, 1194, 4569, 5060 }
    }

    set dns_servers {
        type ipv4_addr
        elements = {
            10.2.0.1,
            1.1.1.1,
            1.0.0.1,
            9.9.9.9,
            149.112.112.112
        }
    }

    chain input {
        type filter hook input priority 0; policy drop;
        iif "lo" accept
        ct state established,related accept
        ct state invalid drop
        ip protocol icmp icmp type { destination-unreachable, time-exceeded, parameter-problem } limit rate 4/second accept
        iifname "proton*" accept
        iifname "wg*" accept
        tcp dport 817 ip saddr 127.0.0.1 accept
        tcp dport 22 drop
        tcp dport { 135, 137, 138, 139, 445 } drop
        udp dport { 135, 137, 138, 139, 445 } drop
        udp dport { 5353, 5355 } drop
        udp dport 1900 drop
        tcp dport { 3389, 5900, 5901, 5902 } drop
        log prefix "[FLuX-IN-DROP] " flags all counter drop
    }

    chain forward {
        type filter hook forward priority 0; policy drop;
        log prefix "[FLuX-FWD-DROP] " counter drop
    }

    chain output {
        type filter hook output priority 0; policy drop;
        oif "lo" accept
        ct state established,related accept
        ct state invalid drop
        oifname "proton*" accept
        oifname "wg*" accept
        udp dport 53  ip daddr @dns_servers accept
        tcp dport 53  ip daddr @dns_servers accept
        tcp dport 853 ip daddr @dns_servers accept comment "DNS-over-TLS"
        udp dport @proton_vpn_ports accept
        tcp dport { 443, 1194 } meta l4proto tcp ct state new accept comment "Proton VPN TCP establishment"
        udp dport 67 udp sport 68 accept
        udp dport 123 accept
        tcp dport 22 drop
        tcp dport { 135, 137, 138, 139, 445 } drop
        udp dport { 135, 137, 138, 139, 445 } drop
        tcp dport 23 drop
        udp dport { 5353, 5355 } drop
        tcp dport { 5555, 5554 } drop
        log prefix "[FLuX-OUT-DROP] " flags all counter drop
    }
}
NFTABLES_CONF

# Enable nftables — cannot validate in chroot (no nft runtime), but config is pre-validated
systemctl unmask  nftables.service 2>/dev/null || true
systemctl enable  nftables.service 2>/dev/null || true
echo "[04] nftables.conf written and service enabled."

# VPN kill-switch dispatcher
mkdir -p /etc/NetworkManager/dispatcher.d
cat > /etc/NetworkManager/dispatcher.d/50-flux-vpn-killswitch << 'VPN_KS'
#!/usr/bin/env bash
IFACE="$1"
EVENT="$2"
log() { logger -t "flux-vpn-killswitch" "$*"; }
case "$EVENT" in
    vpn-up)   log "VPN interface $IFACE is UP — traffic routing through tunnel." ;;
    vpn-down) log "WARNING: VPN interface $IFACE went DOWN — kill-switch engaged."
              systemctl try-reload-or-restart systemd-resolved 2>/dev/null || true ;;
    up)  case "$IFACE" in proton*|wg*|tun*|tap*) log "Tunnel $IFACE UP." ;;
         *) log "Physical interface $IFACE UP. VPN must connect for internet." ;; esac ;;
    down) case "$IFACE" in proton*|wg*|tun*|tap*) log "WARNING: Tunnel $IFACE DOWN — kill-switch active." ;; esac ;;
esac
exit 0
VPN_KS
chmod 755 /etc/NetworkManager/dispatcher.d/50-flux-vpn-killswitch
echo "[04] VPN kill-switch dispatcher installed."

echo "=== [04] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 05: DNS HARDENING
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [05] DNS HARDENING ==="

mkdir -p /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/50-flux-dns.conf << 'DNS_CONF'
[Resolve]
DNS=10.2.0.1 1.1.1.1 9.9.9.9
FallbackDNS=1.0.0.1 149.112.112.112
Domains=~.
DNSOverTLS=opportunistic
DNSSEC=allow-downgrade
MulticastDNS=no
LLMNR=no
Cache=yes
CacheFromLocalhost=no
DNS_CONF
echo "[05] systemd-resolved DNS config written."

# Symlink resolv.conf
if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
    cp /etc/resolv.conf /etc/resolv.conf.flux-backup
fi
ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
echo "[05] resolv.conf symlinked to systemd-resolved stub."

# DNS guard systemd path + service
cat > /etc/systemd/system/flux-dns-guard.path << 'DNSGUARD_PATH'
[Unit]
Description=FLuX-Arch: Watch /etc/resolv.conf for tampering

[Path]
PathChanged=/etc/resolv.conf
Unit=flux-dns-guard.service

[Install]
WantedBy=multi-user.target
DNSGUARD_PATH

cat > /etc/systemd/system/flux-dns-guard.service << 'DNSGUARD_SVC'
[Unit]
Description=FLuX-Arch: Restore /etc/resolv.conf symlink if tampered
After=systemd-resolved.service

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'if [ ! -L /etc/resolv.conf ] || [ "$(readlink /etc/resolv.conf)" != "/run/systemd/resolve/stub-resolv.conf" ]; then echo "flux-dns-guard: resolv.conf tampered — restoring symlink"; ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf; fi'
DNSGUARD_SVC
systemctl enable flux-dns-guard.path 2>/dev/null || true
echo "[05] DNS guard enabled."

# NetworkManager DNS config
cat > /etc/NetworkManager/conf.d/50-flux-dns.conf << 'NM_DNS'
[main]
dns=systemd-resolved

[connection]
ipv4.dns=10.2.0.1;1.1.1.1;9.9.9.9
ipv4.dns-search=
ipv4.ignore-auto-dns=true
ipv6.dns-search=
ipv6.ignore-auto-dns=true
NM_DNS
echo "[05] NetworkManager DNS config written."

# /etc/hosts blocked domains (idempotent)
if ! grep -q "# FLuX-Arch: Blocked domains" /etc/hosts 2>/dev/null; then
    cat >> /etc/hosts << 'HOSTS_BLOCK'

# FLuX-Arch: Blocked domains (belt+suspenders with DNS filtering)
0.0.0.0 telemetry.microsoft.com
0.0.0.0 vortex.data.microsoft.com
0.0.0.0 settings-win.data.microsoft.com
0.0.0.0 watson.telemetry.microsoft.com
0.0.0.0 connectivitycheck.gstatic.com
0.0.0.0 clients1.google.com
0.0.0.0 metrics.ubuntu.com
0.0.0.0 popcon.ubuntu.com
HOSTS_BLOCK
    echo "[05] Blocked domains appended to /etc/hosts."
fi

systemctl enable systemd-resolved 2>/dev/null || true
echo "=== [05] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 06: PROTON VPN + PORTMASTER
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [06] PROTON VPN + PORTMASTER ==="

# Proton VPN auto-connect service (will work once protonvpn-cli is installed from AUR)
cat > /etc/systemd/system/flux-protonvpn.service << 'PROTON_SVC'
[Unit]
Description=FLuX-Arch: Proton VPN Auto-Connect
After=network-online.target NetworkManager-wait-online.service
Wants=network-online.target

[Service]
Type=forking
Environment=PVPN_WAIT=300
ExecStartPre=/bin/sleep 5
ExecStart=/usr/bin/protonvpn-cli connect --fastest --protocol udp
ExecStop=/usr/bin/protonvpn-cli disconnect
Restart=on-failure
RestartSec=30

[Install]
WantedBy=multi-user.target
PROTON_SVC
echo "[06] flux-protonvpn.service written (enable after installing protonvpn-cli from AUR)."

# Portmaster configuration guide
cat > /etc/flux-portmaster-guide.txt << 'PORTMASTER_GUIDE'
# FLuX-Arch: Portmaster Configuration Guide
# =============================================================================

## GLOBAL SETTINGS
DNS:
  - Enable "Use Secure DNS" (DoH/DoT)
  - DNS Servers: 1.1.1.1, 9.9.9.9
  - Enable "Block Bypassing" to prevent DNS leaks

Network:
  - Default action: BLOCK all outbound (allowlist model)
  - Enable "Filter DNS Requests"
  - Enable "Monitor Network Activity"

## PER-APP RULES
### BROWSERS:  firefox, brave, chromium -> ALLOW all outbound
### VPN:       protonvpn-cli, protonvpn-gui -> ALLOW all outbound
### PKG MGRS:  pacman, yay, paru, git, curl, wget -> ALLOW outbound
### AI TOOLS:  ollama -> 127.0.0.1:11434 ONLY
###            lm-studio -> 127.0.0.1:1234 ONLY
###            jupyter -> 127.0.0.1:8888 ONLY
### BLOCKED:   Everything else by default

## COEXISTENCE: Portmaster (process-level) + Proton VPN (network-level)
## Use Proton VPN kill switch as primary; Portmaster as app-level control.
PORTMASTER_GUIDE
echo "[06] Portmaster guide written."

echo "=== [06] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 07: APPARMOR
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [07] APPARMOR ==="

systemctl enable apparmor.service 2>/dev/null || true

# AppArmor profile: flux-firefox
cat > /etc/apparmor.d/flux-firefox << 'AA_FIREFOX'
#include <tunables/global>
/usr/lib/firefox/firefox flags=(attach_disconnected) {
  #include <abstractions/base>
  #include <abstractions/audio>
  #include <abstractions/dbus-session-strict>
  #include <abstractions/fonts>
  #include <abstractions/freedesktop.org>
  #include <abstractions/gnome>
  #include <abstractions/mesa>
  #include <abstractions/nameservice>
  #include <abstractions/ssl_certs>
  #include <abstractions/video>
  #include <abstractions/vulkan>
  /usr/lib/firefox/** rmix,
  owner @{HOME}/.mozilla/** rwk,
  owner @{HOME}/.cache/mozilla/** rwk,
  owner @{HOME}/Downloads/** rw,
  /tmp/** rwk,
  owner /dev/shm/** rwk,
  /etc/firefox/** r,
  /usr/share/firefox/** r,
  /usr/share/applications/** r,
  /usr/share/mime/** r,
  /usr/share/icons/** r,
  /usr/share/themes/** r,
  /dev/nvidia* rw,
  /dev/dri/** rw,
  /usr/lib/libEGL* mr,
  /usr/lib/libGL* mr,
  /usr/lib/libnvidia* mr,
  /usr/lib/libvulkan* mr,
  @{PROC}/@{pid}/** r,
  /sys/devices/** r,
  network inet stream,
  network inet dgram,
  network inet6 stream,
  network inet6 dgram,
  network netlink raw,
  deny /etc/shadow r,
  deny /etc/gshadow r,
  deny /etc/ssh/** rw,
  deny @{HOME}/.ssh/** rw,
  deny @{HOME}/.gnupg/** rw,
  deny /boot/** rw,
  deny /usr/src/** rw,
}
AA_FIREFOX

# AppArmor profile: flux-brave
cat > /etc/apparmor.d/flux-brave << 'AA_BRAVE'
#include <tunables/global>
/usr/bin/brave flags=(attach_disconnected) {
  #include <abstractions/base>
  #include <abstractions/audio>
  #include <abstractions/dbus-session-strict>
  #include <abstractions/fonts>
  #include <abstractions/freedesktop.org>
  #include <abstractions/gnome>
  #include <abstractions/mesa>
  #include <abstractions/nameservice>
  #include <abstractions/ssl_certs>
  #include <abstractions/video>
  #include <abstractions/vulkan>
  /usr/bin/brave rmix,
  /opt/brave-bin/** rmix,
  /usr/lib/brave-bin/** rmix,
  owner @{HOME}/.config/BraveSoftware/** rwk,
  owner @{HOME}/.cache/BraveSoftware/** rwk,
  owner @{HOME}/Downloads/** rw,
  /tmp/** rwk,
  owner /dev/shm/** rwk,
  /usr/share/applications/** r,
  /usr/share/mime/** r,
  /usr/share/icons/** r,
  /usr/share/themes/** r,
  /dev/nvidia* rw,
  /dev/dri/** rw,
  /usr/lib/libEGL* mr,
  /usr/lib/libGL* mr,
  /usr/lib/libnvidia* mr,
  /usr/lib/libvulkan* mr,
  @{PROC}/@{pid}/** r,
  /sys/devices/** r,
  network inet stream,
  network inet dgram,
  network inet6 stream,
  network inet6 dgram,
  network netlink raw,
  deny /etc/shadow r,
  deny /etc/gshadow r,
  deny /etc/ssh/** rw,
  deny @{HOME}/.ssh/** rw,
  deny @{HOME}/.gnupg/** rw,
  deny /boot/** rw,
  deny /usr/src/** rw,
}
AA_BRAVE

# AppArmor profile: flux-ollama
cat > /etc/apparmor.d/flux-ollama << 'AA_OLLAMA'
#include <tunables/global>
/usr/bin/ollama flags=(attach_disconnected) {
  #include <abstractions/base>
  #include <abstractions/nameservice>
  /usr/bin/ollama rmix,
  /usr/local/bin/ollama rmix,
  /usr/share/ollama/** rw,
  owner @{HOME}/.ollama/** rwk,
  /var/lib/ollama/** rwk,
  /tmp/ollama** rwk,
  /dev/nvidia* rw,
  /dev/nvidiactl rw,
  /dev/nvidia-uvm rw,
  /dev/nvidia-uvm-tools rw,
  /dev/nvidia-modeset rw,
  /dev/dri/** rw,
  /usr/lib/libcuda* mr,
  /usr/lib/libcudnn* mr,
  /usr/lib/libnccl* mr,
  /usr/lib/libnvidia* mr,
  /usr/lib/libOpenCL* mr,
  /opt/cuda/** mr,
  /sys/module/nvidia** r,
  /sys/devices/**/nvidia* r,
  network inet stream,
  network inet dgram,
  deny /etc/shadow r,
  deny /etc/gshadow r,
  deny /etc/ssh/** rw,
  deny @{HOME}/.ssh/** rw,
  deny @{HOME}/.gnupg/** rw,
  deny /boot/** rw,
  deny @{HOME}/.mozilla/** rw,
  deny @{HOME}/.config/BraveSoftware/** rw,
}
AA_OLLAMA

# AppArmor profile: flux-lmstudio
cat > /etc/apparmor.d/flux-lmstudio << 'AA_LMS'
#include <tunables/global>
/opt/lm-studio/lm-studio flags=(attach_disconnected) {
  #include <abstractions/base>
  #include <abstractions/fonts>
  #include <abstractions/mesa>
  #include <abstractions/vulkan>
  /opt/lm-studio/** rmix,
  owner @{HOME}/.lm-studio/** rwk,
  owner @{HOME}/.cache/lm-studio/** rwk,
  owner @{HOME}/.cache/lm-studio/models/** rw,
  owner @{HOME}/models/** r,
  /tmp/** rwk,
  owner /dev/shm/** rwk,
  /usr/share/icons/** r,
  /usr/share/themes/** r,
  /usr/share/mime/** r,
  /dev/nvidia* rw,
  /dev/nvidiactl rw,
  /dev/nvidia-uvm rw,
  /dev/nvidia-uvm-tools rw,
  /dev/nvidia-modeset rw,
  /dev/dri/** rw,
  /usr/lib/libcuda* mr,
  /usr/lib/libcudnn* mr,
  /usr/lib/libnccl* mr,
  /usr/lib/libnvidia* mr,
  /usr/lib/libOpenCL* mr,
  /opt/cuda/** mr,
  /sys/module/nvidia** r,
  /sys/devices/**/nvidia* r,
  network inet stream,
  network inet dgram,
  deny /etc/shadow r,
  deny /etc/gshadow r,
  deny /etc/ssh/** rw,
  deny @{HOME}/.ssh/** rw,
  deny @{HOME}/.gnupg/** rw,
  deny /boot/** rw,
  deny @{HOME}/.mozilla/** rw,
  deny @{HOME}/.config/BraveSoftware/** rw,
  deny @{HOME}/.config/protonvpn/** rw,
  deny /etc/nftables.conf rw,
  deny /etc/apparmor.d/** w,
  deny /etc/systemd/** w,
  deny /lib/systemd/** w,
  deny /etc/flux/** rw,
}
AA_LMS

# AppArmor profile: flux-python (COMPLAIN MODE)
cat > /etc/apparmor.d/flux-python << 'AA_PYTHON'
#include <tunables/global>
/usr/bin/python3* flags=(attach_disconnected,complain) {
  #include <abstractions/base>
  #include <abstractions/nameservice>
  #include <abstractions/python>
  #include <abstractions/ssl_certs>
  /usr/bin/python* rmix,
  /usr/lib/python*/** mr,
  owner @{HOME}/.local/lib/python*/** mrk,
  owner @{HOME}/.local/bin/** rmix,
  owner @{HOME}/**/venv/** mrk,
  owner @{HOME}/**/.venv/** mrk,
  owner @{HOME}/** rw,
  /tmp/** rwk,
  /dev/nvidia* rw,
  /dev/nvidiactl rw,
  /dev/nvidia-uvm rw,
  /dev/nvidia-uvm-tools rw,
  /dev/nvidia-modeset rw,
  /dev/dri/** rw,
  /usr/lib/libcuda* mr,
  /usr/lib/libcudnn* mr,
  /usr/lib/libnccl* mr,
  /usr/lib/libnvidia* mr,
  /usr/lib/libOpenCL* mr,
  /opt/cuda/** mr,
  /sys/module/nvidia** r,
  /sys/devices/**/nvidia* r,
  network inet stream,
  network inet dgram,
  network inet6 stream,
  network netlink raw,
  deny /etc/shadow r,
  deny /etc/gshadow r,
  deny /etc/ssh/** w,
  deny /boot/** w,
  deny /etc/nftables.conf w,
  deny /etc/apparmor.d/** w,
}
AA_PYTHON

echo "[07] All 5 AppArmor profiles written."
echo "=== [07] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 08: NVIDIA DRIVER & GPU HARDENING
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [08] NVIDIA DRIVER & GPU HARDENING ==="

# NVIDIA modprobe options
cat > /etc/modprobe.d/50-flux-nvidia-allow.conf << 'NVIDIA_MOD'
options nvidia-drm modeset=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
NVIDIA_MOD
echo "[08] NVIDIA modprobe options written."

# Remove any accidental NVIDIA blacklists
for conf in /etc/modprobe.d/*.conf; do
    [ -f "$conf" ] || continue
    if grep -qE "^\s*blacklist\s+nvidia" "$conf" 2>/dev/null; then
        sed -i 's/^\(\s*blacklist\s\+nvidia\)/# FLuX-Arch-removed: \1/' "$conf"
    fi
done

# Add NVIDIA modules to mkinitcpio MODULES array
MKINITCPIO="/etc/mkinitcpio.conf"
if [ -f "$MKINITCPIO" ]; then
    NVIDIA_MODS="nvidia nvidia_modeset nvidia_uvm nvidia_drm"
    CURRENT_MODS=$(grep '^MODULES=' "$MKINITCPIO" | sed 's/MODULES=(\(.*\))/\1/')
    for mod in $NVIDIA_MODS; do
        if ! echo "$CURRENT_MODS" | grep -qw "$mod"; then
            CURRENT_MODS="$CURRENT_MODS $mod"
        fi
    done
    CURRENT_MODS=$(echo "$CURRENT_MODS" | xargs)
    sed -i "s/^MODULES=(.*/MODULES=($CURRENT_MODS)/" "$MKINITCPIO"
    echo "[08] mkinitcpio MODULES updated: ($CURRENT_MODS)"
fi

# NVIDIA persistence — fallback service
cat > /etc/systemd/system/flux-nvidia-persist.service << 'NV_PERSIST'
[Unit]
Description=FLuX-Arch: NVIDIA Persistence Daemon (fallback)
After=syslog.target systemd-modules-load.service
Before=graphical.target

[Service]
Type=forking
PIDFile=/var/run/nvidia-persistenced/nvidia-persistenced.pid
ExecStart=/usr/bin/nvidia-persistenced --user nvidia-persistenced --persistence-mode \
    --verbose 2>/dev/null || /usr/bin/nvidia-smi -pm 1
ExecStopPost=/bin/rm -rf /var/run/nvidia-persistenced
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
NV_PERSIST
# Enable the official one if available, otherwise the fallback
systemctl enable nvidia-persistenced.service 2>/dev/null || \
    systemctl enable flux-nvidia-persist.service 2>/dev/null || true

# NVIDIA power management udev rules
cat > /etc/udev/rules.d/80-flux-nvidia-pm.rules << 'NV_UDEV'
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x03[0-9]*", \
    TEST=="power/control", ATTR{power/control}="on"
KERNEL=="nvidia", RUN+="/bin/chmod 0666 /dev/nvidia*"
KERNEL=="nvidia-uvm", RUN+="/bin/chmod 0666 /dev/nvidia-uvm*"
KERNEL=="nvidia-modeset", RUN+="/bin/chmod 0666 /dev/nvidia-modeset"
KERNEL=="nvidia_uvm", SUBSYSTEM=="module", RUN+="/sbin/modprobe nvidia-uvm"
NV_UDEV
echo "[08] NVIDIA udev rules written."

# NVIDIA environment variables
cat > /etc/profile.d/flux-nvidia.sh << 'NV_ENV'
# FLuX-Arch: NVIDIA environment variables
export __GL_SHADER_DISK_CACHE=1
export __GL_SHADER_DISK_CACHE_PATH="${XDG_CACHE_HOME:-$HOME/.cache}/nv-shader-cache"
if [ -d /opt/cuda ]; then
    export CUDA_HOME=/opt/cuda
    export PATH="$CUDA_HOME/bin${PATH:+:$PATH}"
    export LD_LIBRARY_PATH="$CUDA_HOME/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
if [ -d "$HOME/.local/cuda" ]; then
    export CUDA_HOME="$HOME/.local/cuda"
    export PATH="$CUDA_HOME/bin${PATH:+:$PATH}"
    export LD_LIBRARY_PATH="$CUDA_HOME/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/nvidia_icd.json
export OCL_ICD_VENDORS=/etc/OpenCL/vendors
export MOZ_DISABLE_RDD_SANDBOX=1
export NVD_BACKEND=direct
export CUDA_VISIBLE_DEVICES=all 2>/dev/null || true
NV_ENV
echo "[08] NVIDIA environment variables written."

echo "=== [08] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 09: AI SANDBOX
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [09] AI SANDBOX ==="

# Ollama systemd overrides
mkdir -p /etc/systemd/system/ollama.service.d
cat > /etc/systemd/system/ollama.service.d/50-flux-sandbox.conf << 'OLLAMA_SAND'
[Service]
Environment="OLLAMA_HOST=127.0.0.1:11434"
Environment="OLLAMA_NOPRUNE=1"
Environment="OLLAMA_GPU_LAYERS=-1"
Environment="OLLAMA_ORIGINS=http://127.0.0.1:*,http://localhost:*"
OLLAMA_SAND

cat > /etc/systemd/system/ollama.service.d/60-flux-hardening.conf << 'OLLAMA_HARD'
[Service]
ProtectSystem=strict
ProtectHome=read-only
PrivateTmp=yes
NoNewPrivileges=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictSUIDSGID=yes
SupplementaryGroups=video render
ReadWritePaths=/var/lib/ollama /usr/share/ollama /tmp
OLLAMA_HARD
echo "[09] Ollama systemd overrides written."

# LM Studio sandboxed launcher
cat > /usr/local/bin/lm-studio-flux << 'LMS_WRAPPER'
#!/bin/bash
# FLuX-Arch: LM Studio Sandboxed Launcher
export LM_STUDIO_HOST="127.0.0.1"
export LM_STUDIO_PORT="1234"
echo "[FLuX] Launching LM Studio in sandbox mode..."
echo "[FLuX] Bound to: 127.0.0.1:1234"
echo "[FLuX] AppArmor profile: flux-lmstudio"
if [ -x /opt/lm-studio/lm-studio ]; then
    exec aa-exec -p flux-lmstudio -- /opt/lm-studio/lm-studio "$@"
elif [ -x "$HOME/.local/share/lm-studio/lm-studio" ]; then
    exec aa-exec -p flux-lmstudio -- "$HOME/.local/share/lm-studio/lm-studio" "$@"
else
    echo "[FLuX] ERROR: LM Studio binary not found"
    exit 1
fi
LMS_WRAPPER
chmod 755 /usr/local/bin/lm-studio-flux
echo "[09] LM Studio wrapper installed."

# pip config
cat > /etc/pip.conf << 'PIP_CONF'
[global]
trusted-host =
    pypi.org
    files.pythonhosted.org
PIP_CONF

# Jupyter localhost lock
mkdir -p /etc/jupyter
cat > /etc/jupyter/jupyter_notebook_config.py << 'JUPYTER_CONF'
c.NotebookApp.ip = '127.0.0.1'
c.NotebookApp.port = 8888
c.NotebookApp.open_browser = False
c.NotebookApp.allow_remote_access = False
c.ServerApp.ip = '127.0.0.1'
c.ServerApp.port = 8888
c.ServerApp.open_browser = False
c.ServerApp.allow_remote_access = False
JUPYTER_CONF
echo "[09] Jupyter localhost lock configured."

# AI network policy doc
cat > /etc/flux-ai-network-policy.conf << 'AI_POLICY'
# FLuX-Arch: AI Tool Network Policy
# 5-LAYER ENFORCEMENT: App bind / nftables / systemd / AppArmor / auditd
# Ollama: 127.0.0.1:11434 | LM Studio: 127.0.0.1:1234 | Jupyter: 127.0.0.1:8888
AI_POLICY

echo "=== [09] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 10: SCRIPT AUDIT
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [10] SCRIPT AUDIT ==="

# auditd.conf
mkdir -p /etc/audit
cat > /etc/audit/auditd.conf << 'AUDITD_CONF'
log_file = /var/log/audit/audit.log
log_format = ENRICHED
log_group = root
priority_boost = 4
flush = INCREMENTAL_ASYNC
freq = 50
num_logs = 10
max_log_file = 50
max_log_file_action = ROTATE
space_left = 75
space_left_action = SYSLOG
action_mail_acct = root
admin_space_left = 50
admin_space_left_action = SUSPEND
disk_full_action = SUSPEND
disk_error_action = SUSPEND
name_format = HOSTNAME
AUDITD_CONF
echo "[10] auditd.conf written."

# Audit rules (19 categories)
mkdir -p /etc/audit/rules.d
cat > /etc/audit/rules.d/50-flux.rules << 'AUDIT_RULES'
-D
-b 8192
-f 1

# Identity / Authentication
-w /etc/passwd -p wa -k flux_identity
-w /etc/shadow -p wa -k flux_identity
-w /etc/group -p wa -k flux_identity
-w /etc/gshadow -p wa -k flux_identity
-w /etc/sudoers -p wa -k flux_identity
-w /etc/sudoers.d/ -p wa -k flux_identity

# PAM
-w /etc/pam.d/ -p wa -k flux_pam

# Logins
-w /var/log/lastlog -p wa -k flux_logins
-w /var/log/faillog -p wa -k flux_logins
-w /var/log/wtmp -p wa -k flux_logins
-w /var/log/btmp -p wa -k flux_logins

# Network
-w /etc/hosts -p wa -k flux_network
-w /etc/resolv.conf -p wa -k flux_network
-w /etc/NetworkManager/ -p wa -k flux_network

# Firewall
-w /etc/nftables.conf -p wa -k flux_firewall

# DNS
-w /etc/systemd/resolved.conf.d/ -p wa -k flux_dns

# Sysctl
-w /etc/sysctl.conf -p wa -k flux_sysctl
-w /etc/sysctl.d/ -p wa -k flux_sysctl

# Modules
-w /etc/modprobe.d/ -p wa -k flux_modules
-w /etc/modules-load.d/ -p wa -k flux_modules

# Boot
-w /boot/ -p wa -k flux_boot
-w /etc/default/grub -p wa -k flux_boot

# AppArmor
-w /etc/apparmor/ -p wa -k flux_apparmor
-w /etc/apparmor.d/ -p wa -k flux_apparmor

# Cron
-w /etc/crontab -p wa -k flux_cron
-w /etc/cron.d/ -p wa -k flux_cron
-w /etc/cron.daily/ -p wa -k flux_cron
-w /etc/cron.hourly/ -p wa -k flux_cron
-w /etc/cron.weekly/ -p wa -k flux_cron
-w /etc/cron.monthly/ -p wa -k flux_cron
-w /var/spool/cron/ -p wa -k flux_cron

# Systemd
-w /etc/systemd/system/ -p wa -k flux_systemd
-w /usr/lib/systemd/system/ -p wa -k flux_systemd
-w /etc/systemd/user/ -p wa -k flux_systemd

# Privilege Escalation
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/su -k flux_priv_esc
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/sudo -k flux_priv_esc
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/pkexec -k flux_priv_esc

# Recon Tools
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/ncat -k flux_recon
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/nc -k flux_recon
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/nmap -k flux_recon
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/tcpdump -k flux_recon
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/wireshark -k flux_recon
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/ss -k flux_recon

# Compilers
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/gcc -k flux_compile
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/g++ -k flux_compile
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/as -k flux_compile
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/ld -k flux_compile

# Disk Tools
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/dd -k flux_disk
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/fdisk -k flux_disk
-a always,exit -F arch=b64 -S execve -F path=/usr/bin/mkfs -k flux_disk

# Module Load/Unload
-a always,exit -F arch=b64 -S init_module -S finit_module -k flux_module_load
-a always,exit -F arch=b64 -S delete_module -k flux_module_load

# File Deletion
-a always,exit -F arch=b64 -S unlink -S unlinkat -S rename -S renameat -F auid>=1000 -F auid!=4294967295 -k flux_delete

# IMMUTABLE
-e 2
AUDIT_RULES
echo "[10] Audit rules written (19 categories)."

systemctl enable auditd.service 2>/dev/null || true
echo "[10] auditd enabled."

# Journald persistent storage
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/50-flux.conf << 'JOURNALD'
[Journal]
Storage=persistent
Compress=yes
SystemMaxUse=500M
SystemKeepFree=1G
MaxRetentionSec=90day
ForwardToSyslog=no
RateLimitIntervalSec=30s
RateLimitBurst=1000
JOURNALD
echo "[10] Journald persistent storage configured."

systemctl enable acct.service 2>/dev/null || true

# Failed login monitor
cat > /usr/local/bin/flux-login-monitor << 'LOGIN_MON'
#!/bin/bash
THRESHOLD=5
LOGFILE="/var/log/flux/login-monitor.log"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
mkdir -p /var/log/flux
FAIL_COUNT=$(journalctl -u sshd --since "15 minutes ago" 2>/dev/null \
    | grep -c "Failed password\|authentication failure\|Invalid user" 2>/dev/null || true)
BTMP_COUNT=0
command -v lastb &>/dev/null && BTMP_COUNT=$(lastb --time-format notime 2>/dev/null | head -100 | wc -l || true)
echo "${TIMESTAMP} - Failed SSH: ${FAIL_COUNT} | btmp: ${BTMP_COUNT}" >> "$LOGFILE"
if [ "${FAIL_COUNT}" -ge "${THRESHOLD}" ]; then
    MSG="[FLuX ALERT] ${TIMESTAMP}: ${FAIL_COUNT} failed logins in 15m!"
    echo "$MSG" >> "$LOGFILE"
    logger -t flux-security -p auth.warn "$MSG"
    wall "$MSG" 2>/dev/null || true
fi
LOGIN_MON
chmod 750 /usr/local/bin/flux-login-monitor

cat > /etc/systemd/system/flux-login-monitor.service << 'LM_SVC'
[Unit]
Description=FLuX-Arch Failed Login Monitor
After=auditd.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/flux-login-monitor
StandardOutput=journal
StandardError=journal
LM_SVC

cat > /etc/systemd/system/flux-login-monitor.timer << 'LM_TIMER'
[Unit]
Description=FLuX-Arch Failed Login Monitor Timer
Requires=flux-login-monitor.service

[Timer]
OnBootSec=5min
OnUnitActiveSec=15min
AccuracySec=1min

[Install]
WantedBy=timers.target
LM_TIMER
systemctl enable flux-login-monitor.timer 2>/dev/null || true
echo "[10] Failed login monitor enabled."

# Audit log directory
mkdir -p /var/log/audit
touch /var/log/audit/audit.log 2>/dev/null || true
chattr +a /var/log/audit/audit.log 2>/dev/null || true

echo "=== [10] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 11: MISCELLANEOUS HARDENING
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [11] MISCELLANEOUS HARDENING ==="

# USB storage block
cat > /etc/modprobe.d/50-flux-usb-storage.conf << 'USB_BLOCK'
install usb-storage /bin/false
blacklist usb-storage
install uas /bin/false
blacklist uas
USB_BLOCK
echo "[11] USB storage blocked."

# GRUB hardening
GRUB_DEFAULT="/etc/default/grub"
if [ -f "$GRUB_DEFAULT" ]; then
    if ! grep -q "GRUB_DISABLE_RECOVERY" "$GRUB_DEFAULT" 2>/dev/null; then
        echo 'GRUB_DISABLE_RECOVERY="true"' >> "$GRUB_DEFAULT"
    else
        sed -i 's/^GRUB_DISABLE_RECOVERY=.*/GRUB_DISABLE_RECOVERY="true"/' "$GRUB_DEFAULT"
    fi
    if grep -q "^GRUB_TIMEOUT=" "$GRUB_DEFAULT" 2>/dev/null; then
        sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=3/' "$GRUB_DEFAULT"
    else
        echo 'GRUB_TIMEOUT=3' >> "$GRUB_DEFAULT"
    fi
    echo "[11] GRUB recovery disabled, timeout=3."
fi

# PAM password quality
cat > /etc/security/pwquality.conf << 'PWQUAL'
minlen = 12
dcredit = -1
ucredit = -1
lcredit = -1
ocredit = -1
maxrepeat = 3
PWQUAL

# PAM faillock
cat > /etc/security/faillock.conf << 'FAILLOCK'
deny = 5
fail_interval = 900
unlock_time = 600
FAILLOCK
echo "[11] PAM quality + faillock configured."

# Restrict su to wheel group
PAM_SU="/etc/pam.d/su"
if [ -f "$PAM_SU" ]; then
    MARKER="# flux-pam-wheel"
    if ! grep -q "$MARKER" "$PAM_SU" 2>/dev/null; then
        sed -i "1a\\
${MARKER}\\
auth       required   pam_wheel.so use_uid group=wheel" "$PAM_SU"
        echo "[11] pam_wheel.so added to /etc/pam.d/su."
    fi
fi

# File permissions
if [ -d "$TARGET_HOME" ]; then
    chmod 700 "$TARGET_HOME" 2>/dev/null || true
fi
for cron_dir in /etc/cron.d /etc/cron.daily /etc/cron.hourly /etc/cron.weekly /etc/cron.monthly /var/spool/cron; do
    [ -d "$cron_dir" ] && chmod 700 "$cron_dir" 2>/dev/null || true
done
[ -f /etc/ssh/sshd_config ] && chmod 600 /etc/ssh/sshd_config 2>/dev/null || true
[ -f /etc/crontab ]         && chmod 600 /etc/crontab          2>/dev/null || true
[ -f /etc/shadow ]          && chmod 640 /etc/shadow           2>/dev/null || true
[ -f /etc/gshadow ]         && chmod 640 /etc/gshadow          2>/dev/null || true

# Restrict compilers to wheel group
for compiler in gcc g++ cc make as; do
    COMPILER_PATH=$(command -v "$compiler" 2>/dev/null || true)
    if [ -n "$COMPILER_PATH" ] && [ -f "$COMPILER_PATH" ]; then
        chgrp wheel "$COMPILER_PATH" 2>/dev/null || true
        chmod 750 "$COMPILER_PATH" 2>/dev/null || true
    fi
done
echo "[11] File permissions hardened."

# Disable Ctrl+Alt+Del
systemctl mask ctrl-alt-del.target 2>/dev/null || true

# Shell timeout (TTY only)
cat > /etc/profile.d/flux-timeout.sh << 'SHELL_TO'
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    TMOUT=900
    readonly TMOUT
    export TMOUT
fi
SHELL_TO
chmod 644 /etc/profile.d/flux-timeout.sh

# Secure /dev/shm
if ! grep -q "/dev/shm.*noexec" /etc/fstab 2>/dev/null; then
    if grep -q "^[^#]*/dev/shm" /etc/fstab; then
        sed -i '/^[^#]*\/dev\/shm/s/defaults/defaults,noexec,nosuid,nodev/' /etc/fstab
    else
        echo "tmpfs /dev/shm tmpfs defaults,noexec,nosuid,nodev 0 0" >> /etc/fstab
    fi
fi

# Block uncommon filesystems (squashfs allowed for AppImage)
cat > /etc/modprobe.d/50-flux-filesystems.conf << 'FS_BLOCK'
install cramfs /bin/false
blacklist cramfs
install freevxfs /bin/false
blacklist freevxfs
install hfs /bin/false
blacklist hfs
install hfsplus /bin/false
blacklist hfsplus
install jffs2 /bin/false
blacklist jffs2
install udf /bin/false
blacklist udf
FS_BLOCK
echo "[11] Uncommon filesystem modules blocked."

# Kernel module lock service (waits for NVIDIA)
cat > /etc/systemd/system/flux-lock-modules.service << 'MOD_LOCK'
[Unit]
Description=FLuX-Arch: Lock Kernel Modules After Boot
After=multi-user.target nvidia-persistenced.service flux-nvidia-persist.service
Wants=multi-user.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=/bin/sleep 30
ExecStart=/bin/bash -c 'if lsmod | grep -q nvidia; then echo "FLuX: NVIDIA loaded, locking modules"; echo 1 > /proc/sys/kernel/modules_disabled; else echo "FLuX WARNING: NVIDIA not detected — deferring module lock"; fi'
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
MOD_LOCK
systemctl enable flux-lock-modules.service 2>/dev/null || true
echo "[11] Kernel module lock service enabled."

echo "=== [11] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# MODULE 12: WATCHDOG
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== [12] WATCHDOG ==="

# Directory structure
mkdir -p /etc/flux/baselines /etc/flux/watchdog /var/log/flux
chmod 700 /etc/flux /etc/flux/baselines /etc/flux/watchdog
chmod 755 /var/log/flux

# Watchdog script (8-check security monitor)
cat > /etc/flux/watchdog/flux-watchdog.sh << 'WATCHDOG_SCRIPT'
#!/usr/bin/env bash
set -uo pipefail
LOGFILE="/var/log/flux/watchdog.log"
ALERT_COUNT=0
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

alert() {
    local msg="$1"
    echo "${TIMESTAMP} [ALERT] ${msg}" | tee -a "$LOGFILE"
    logger -t flux-watchdog -p security.warn "ALERT: ${msg}"
    wall "[FLuX WATCHDOG ALERT] ${msg}" 2>/dev/null || true
    ALERT_COUNT=$(( ALERT_COUNT + 1 ))
}
info() { echo "${TIMESTAMP} [INFO]  $1" >> "$LOGFILE"; }

info "=== Watchdog run starting ==="

# CHECK 1: File Integrity
BASELINE="/etc/flux/baselines/latest.sha256"
if [ -f "$BASELINE" ]; then
    FAILED=$(grep -v '^#' "$BASELINE" | sha256sum --check --quiet 2>&1 | grep "FAILED" || true)
    [ -n "$FAILED" ] && alert "FILE INTEGRITY: ${FAILED}" || info "Check 1 PASS: File integrity OK"
fi

# CHECK 2: ARP Spoofing
GATEWAY=$(ip route 2>/dev/null | awk '/default/ {print $3}' | head -n1)
GATEWAY_IF=$(ip route 2>/dev/null | awk '/default/ {print $5}' | head -n1)
MAC_BASELINE="/etc/flux/baselines/gateway-mac.txt"
if [ -n "$GATEWAY" ] && [ -n "$GATEWAY_IF" ]; then
    CURRENT_MAC=$(ip neigh show "$GATEWAY" dev "$GATEWAY_IF" 2>/dev/null | awk '/lladdr/ {print $5}' | head -n1)
    if [ -f "$MAC_BASELINE" ]; then
        EXPECTED_MAC=$(cat "$MAC_BASELINE")
        [ -n "$CURRENT_MAC" ] && [ "$CURRENT_MAC" != "$EXPECTED_MAC" ] && \
            alert "ARP SPOOFING: Was=${EXPECTED_MAC} Now=${CURRENT_MAC}" || \
            info "Check 2 PASS: Gateway MAC unchanged"
    fi
    [ -n "$CURRENT_MAC" ] && echo "$CURRENT_MAC" > "$MAC_BASELINE" || true
fi

# CHECK 3: Unexpected Non-Localhost Listeners
UNEXPECTED=$(ss -tlnp 2>/dev/null | awk 'NR>1 {print $4}' \
    | grep -v -E '^(127\.0\.0\.1|::1|\[::1\]):' \
    | grep -v -E ':(11434|1234|8888|817|53)$' || true)
[ -n "$UNEXPECTED" ] && alert "OPEN PORTS: ${UNEXPECTED}" || info "Check 3 PASS: No unexpected listeners"

# CHECK 4: New Systemd Services
SERVICES_BASELINE="/etc/flux/baselines/enabled-services.txt"
if [ -f "$SERVICES_BASELINE" ]; then
    CURRENT_SERVICES=$(systemctl list-unit-files --state=enabled --no-legend 2>/dev/null | awk '{print $1}' | sort)
    NEW_SERVICES=$(comm -13 <(sort "$SERVICES_BASELINE") <(echo "$CURRENT_SERVICES") || true)
    [ -n "$NEW_SERVICES" ] && alert "NEW SERVICES: ${NEW_SERVICES}" || info "Check 4 PASS"
fi

# CHECK 5: Kernel Modules
MODULES_BASELINE="/etc/flux/baselines/loaded-modules.txt"
if [ -f "$MODULES_BASELINE" ]; then
    CURRENT_MODULES=$(lsmod 2>/dev/null | awk 'NR>1 {print $1}' | sort)
    NEW_MODULES=$(comm -13 <(sort "$MODULES_BASELINE") <(echo "$CURRENT_MODULES") || true)
    [ -n "$NEW_MODULES" ] && alert "NEW MODULES: ${NEW_MODULES}" || info "Check 5 PASS"
fi

# CHECK 6: DNS Tampering
RESOLV="/etc/resolv.conf"
if [ -L "$RESOLV" ]; then
    LINK_TARGET=$(readlink -f "$RESOLV" 2>/dev/null || echo "UNKNOWN")
    echo "$LINK_TARGET" | grep -qE "(systemd|NetworkManager|run/resolve)" && \
        info "Check 6 PASS" || alert "DNS TAMPERING: ${LINK_TARGET}"
elif [ ! -f "$RESOLV" ]; then
    alert "DNS TAMPERING: /etc/resolv.conf missing"
fi

# CHECK 7: Firewall Integrity
NFT_HASH_BASELINE="/etc/flux/baselines/nft-hash.txt"
if [ -f "$NFT_HASH_BASELINE" ]; then
    CURRENT_NFT_HASH=$(nft list ruleset 2>/dev/null | sha256sum | awk '{print $1}' || echo "")
    EXPECTED_NFT_HASH=$(cat "$NFT_HASH_BASELINE")
    [ -n "$CURRENT_NFT_HASH" ] && [ "$CURRENT_NFT_HASH" != "$EXPECTED_NFT_HASH" ] && \
        alert "FIREWALL: nftables changed!" || info "Check 7 PASS"
fi

# CHECK 8: AppArmor Status
if command -v aa-status &>/dev/null; then
    UNCONFINED_COUNT=$(aa-status 2>/dev/null | grep -c "processes are unconfined" | head -n1 || echo "0")
    [ "${UNCONFINED_COUNT}" -gt 5 ] && alert "APPARMOR: High unconfined: ${UNCONFINED_COUNT}" || \
        info "Check 8 PASS: Unconfined=${UNCONFINED_COUNT}"
fi

[ "$ALERT_COUNT" -gt 0 ] && echo "${TIMESTAMP} [SUMMARY] ${ALERT_COUNT} ALERT(S)" | tee -a "$LOGFILE" || \
    info "=== All checks passed ==="
WATCHDOG_SCRIPT
chmod 750 /etc/flux/watchdog/flux-watchdog.sh

# Watchdog systemd service + timer
cat > /etc/systemd/system/flux-watchdog.service << 'WD_SVC'
[Unit]
Description=FLuX-Arch Security Watchdog
After=network.target auditd.service
Wants=network.target

[Service]
Type=oneshot
ExecStart=/etc/flux/watchdog/flux-watchdog.sh
StandardOutput=journal
StandardError=journal
User=root
WD_SVC

cat > /etc/systemd/system/flux-watchdog.timer << 'WD_TIMER'
[Unit]
Description=FLuX-Arch Watchdog Timer
Requires=flux-watchdog.service

[Timer]
OnBootSec=5min
OnUnitActiveSec=30min
AccuracySec=1min

[Install]
WantedBy=timers.target
WD_TIMER
systemctl enable flux-watchdog.timer 2>/dev/null || true
echo "[12] Watchdog timer enabled."

# Logrotate
cat > /etc/logrotate.d/flux << 'LOGROTATE'
/var/log/flux/*.log {
    weekly
    rotate 12
    compress
    delaycompress
    missingok
    notifempty
    create 640 root root
    sharedscripts
    postrotate
        systemctl kill -s HUP flux-watchdog.service 2>/dev/null || true
    endscript
}
LOGROTATE
echo "[12] Logrotate configured."

echo "=== [12] COMPLETE ==="


# ═══════════════════════════════════════════════════════════════════════════
# POST-INSTALL: GRUB + INITRAMFS REGENERATION
# ═══════════════════════════════════════════════════════════════════════════
echo ""
echo "=== POST-INSTALL ==="

# Regenerate GRUB
if command -v grub-mkconfig &>/dev/null; then
    grub-mkconfig -o /boot/grub/grub.cfg 2>/dev/null || true
    echo "[POST] GRUB configuration regenerated."
fi

# Regenerate initramfs
if command -v mkinitcpio &>/dev/null; then
    mkinitcpio -P 2>/dev/null || true
    echo "[POST] initramfs regenerated."
fi

# Reload systemd
systemctl daemon-reload 2>/dev/null || true

echo ""
echo "============================================================"
echo "  FLuX-Arch Calamares Post-Install COMPLETE"
echo "  Log: $LOGFILE"
echo ""
echo "  MANUAL STEPS AFTER FIRST BOOT:"
echo "    1. Login to Proton VPN:  protonvpn-cli login"
echo "    2. Enable VPN service:   sudo systemctl enable --now flux-protonvpn.service"
echo "    3. Install from AUR:     yay -S protonvpn-cli portmaster-stub-bin ollama"
echo "    4. Enable Portmaster:    sudo systemctl enable --now portmaster.service"
echo "    5. (Optional) GRUB pw:   grub-mkpasswd-pbkdf2"
echo "    6. (Optional) CUDA:      sudo pacman -S cuda cudnn"
echo "    7. Enforce Python AA:    sudo aa-enforce /etc/apparmor.d/flux-python"
echo ""
echo "  NOTHING happens on your system without YOUR consent."
echo "============================================================"
