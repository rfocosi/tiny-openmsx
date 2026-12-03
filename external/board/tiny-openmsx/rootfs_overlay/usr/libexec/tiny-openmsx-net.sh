#!/bin/sh
# Asynchronous background Wi-Fi + OpenSSH/SFTP + ksmbd/WSDD2 daemon (zero boot delay)
WIFI_CONF="/tiny-openmsx/wifi.conf"
NET_RUN_DIR="/run/tiny-openmsx-net"
CMD_FIFO="${NET_RUN_DIR}/cmd.fifo"
STATUS_FILE="${NET_RUN_DIR}/status"
SCAN_FILE="${NET_RUN_DIR}/scan.list"
SCAN_STATE_FILE="${NET_RUN_DIR}/scan.state"
SSH_SHADOW_FILE="/tiny-openmsx/config/ssh/tiny.shadow"
WIFI_ENABLED_FLAG="/tiny-openmsx/config/wifi/enabled"
SSH_ENABLED_FLAG="/tiny-openmsx/config/ssh/enabled"
SMB_ENABLED_FLAG="/tiny-openmsx/config/smb/enabled"
SMB_DATA_DIR="/tiny-openmsx/config/smb"
SMB_PASSDB_PERSIST="${SMB_DATA_DIR}/ksmbdpwd.db"
SMB_RUN_DIR="/tmp/ksmbd"
SMB_SHARE_DIR="${SMB_RUN_DIR}/msx"
SSH_PASS_TMP="${NET_RUN_DIR}/ssh-pass.tmp"
USER_PASS_TMP="${NET_RUN_DIR}/user-pass.tmp"
DEFAULT_USER_PASS="msx2plus"

set_status() {
    mkdir -p "${NET_RUN_DIR}"
    printf '%s\n' "$1" > "${STATUS_FILE}"
    chown root:tiny "${STATUS_FILE}" 2>/dev/null || true
    chmod 664 "${STATUS_FILE}" 2>/dev/null || true
}

set_scan_state() {
    mkdir -p "${NET_RUN_DIR}"
    printf '%s\n' "$1" > "${SCAN_STATE_FILE}"
    chown root:tiny "${SCAN_STATE_FILE}" 2>/dev/null || true
    chmod 664 "${SCAN_STATE_FILE}" 2>/dev/null || true
}

apply_tiny_hash() {
    HASH="$1"
    [ -n "${HASH}" ] || return 0
    if [ ! -f /tmp/shadow ] && [ -f /etc/shadow.default ]; then
        cp /etc/shadow.default /tmp/shadow
        chmod 600 /tmp/shadow
    fi
    [ -f /tmp/shadow ] || return 0
    awk -F: -v h="${HASH}" 'BEGIN{OFS=":"} $1=="tiny"{$2=h} {print}' /tmp/shadow > /tmp/shadow.tmp
    chmod 600 /tmp/shadow.tmp
    mv /tmp/shadow.tmp /tmp/shadow
}

dump_net_diag() {
    mkdir -p /tiny-openmsx/config
    {
        echo "=== net.log ==="
        cat /tmp/net.log 2>/dev/null || true
        echo "=== wpa.log ==="
        cat /tmp/wpa.log 2>/dev/null || true
        echo "=== udhcpc.log ==="
        cat /tmp/udhcpc.log 2>/dev/null || true
        echo "=== ip addr eth0 ==="
        ip addr show eth0 2>/dev/null || true
        echo "=== ip addr wlan0 ==="
        ip addr show wlan0 2>/dev/null || true
        echo "=== ip -s link wlan0 ==="
        ip -s link show wlan0 2>/dev/null || true
        echo "=== iw link ==="
        iw dev wlan0 link 2>/dev/null || true
        echo "=== dmesg wifi ==="
        dmesg 2>/dev/null | grep -iE 'brcm|wlan|cfg80211|rfkill' | tail -n 30 || true
    } > /tiny-openmsx/config/net.log 2>/dev/null || true
    sync
}

do_stop() {
    killall wpa_supplicant 2>/dev/null || true
    killall udhcpc 2>/dev/null || true
    rm -f /var/run/wpa_supplicant/wlan0 "${STATUS_FILE}"
    ip addr flush dev wlan0 2>/dev/null || true
    ip link set wlan0 down 2>/dev/null || true
    echo "[net] Wi-Fi stopped."
}

sync_ksmbd_password() {
    PASS="$1"
    [ -n "${PASS}" ] || return 0
    [ -x /usr/sbin/ksmbd.adduser ] || return 0

    mkdir -p "${SMB_RUN_DIR}" "${SMB_DATA_DIR}"
    rm -f "${SMB_RUN_DIR}/ksmbdpwd.db"
    if /usr/sbin/ksmbd.adduser -P "${SMB_RUN_DIR}/ksmbdpwd.db" -p "${PASS}" tiny >/dev/null 2>&1; then
        chmod 600 "${SMB_RUN_DIR}/ksmbdpwd.db"
        cp "${SMB_RUN_DIR}/ksmbdpwd.db" "${SMB_PASSDB_PERSIST}"
        sync
        if pidof ksmbd.mountd >/dev/null 2>&1; then
            /usr/sbin/ksmbd.control -r >/dev/null 2>&1 || killall -HUP ksmbd.mountd 2>/dev/null || true
        fi
    fi
}

do_set_user_password() {
    PASS=""
    if [ -f "${USER_PASS_TMP}" ]; then
        PASS="$(tr -d '\r\n' < "${USER_PASS_TMP}")"
        rm -f "${USER_PASS_TMP}"
    elif [ -f "${SSH_PASS_TMP}" ]; then
        PASS="$(tr -d '\r\n' < "${SSH_PASS_TMP}")"
        rm -f "${SSH_PASS_TMP}"
    fi
    if [ -n "${PASS}" ]; then
        HASH="$(mkpasswd -m sha512 "${PASS}")"
        apply_tiny_hash "${HASH}"
        mkdir -p /tiny-openmsx/config/ssh
        printf '%s\n' "${HASH}" > "${SSH_SHADOW_FILE}"
        sync_ksmbd_password "${PASS}"
        sync
        echo "[net] User password updated for user tiny (SSH + SMB)."
    fi
}

do_set_ssh_password() {
    do_set_user_password
}

do_connect() {
    if [ ! -f "${WIFI_ENABLED_FLAG}" ]; then
        echo "[net] Wi-Fi is disabled; skipping."
        return 0
    fi

    modprobe brcmfmac 2>/dev/null || true

    if [ ! -f "${WIFI_CONF}" ]; then
        echo "[net] No /tiny-openmsx/wifi.conf found; skipping Wi-Fi/SSH."
        return 0
    fi

    # Parse simple KEY=VALUE config
    SSID=""
    PSK=""
    COUNTRY="US"

    while IFS='=' read -r key val; do
        case "${key}" in
            \#*|"") continue ;;
            SSID) SSID="$(echo "${val}" | tr -d '\r')" ;;
            PSK) PSK="$(echo "${val}" | tr -d '\r')" ;;
            COUNTRY) COUNTRY="$(echo "${val}" | tr -d '\r')" ;;
        esac
    done < "${WIFI_CONF}"

    if [ -z "${SSID}" ]; then
        echo "[net] SSID is empty in ${WIFI_CONF}; skipping."
        return 0
    fi

    set_status "connecting"

    modprobe brcmfmac 2>/dev/null || true

    # Wait up to 20s for wlan0
    i=0
    while ! ip link show wlan0 >/dev/null 2>&1 && [ "$i" -lt 20 ]; do
        sleep 1
        i=$((i + 1))
    done

    if ! ip link show wlan0 >/dev/null 2>&1; then
        set_status "failed:wlan0 not found"
        echo "[net] wlan0 not found."
        return 1
    fi

    killall wpa_supplicant 2>/dev/null || true
    killall udhcpc 2>/dev/null || true
    rm -f /var/run/wpa_supplicant/wlan0
    mkdir -p /var/run/wpa_supplicant
    ip addr flush dev wlan0 2>/dev/null || true

    for rf in /sys/class/rfkill/rfkill*/soft; do
        [ -w "${rf}" ] && echo 0 > "${rf}" 2>/dev/null || true
    done

    ip link set wlan0 up
    iw dev wlan0 set power_save off 2>/dev/null || true

    cat > /tmp/wpa_supplicant.conf <<EOF
ctrl_interface=/var/run/wpa_supplicant
country=${COUNTRY}
network={
    ssid="${SSID}"
    scan_ssid=1
EOF
    if [ -n "${PSK}" ]; then
        echo "    psk=\"${PSK}\"" >> /tmp/wpa_supplicant.conf
    else
        echo "    key_mgmt=NONE" >> /tmp/wpa_supplicant.conf
    fi
    echo "}" >> /tmp/wpa_supplicant.conf
    chmod 600 /tmp/wpa_supplicant.conf

    rm -f /tmp/wpa.log /tmp/udhcpc.log
    wpa_supplicant -i wlan0 -c /tmp/wpa_supplicant.conf >/tmp/wpa.log 2>&1 &
    WPA_PID=$!

    # Phase 1: wait for Wi-Fi association before starting DHCP
    CONNECTED=0
    i=0
    while [ "$i" -lt 15 ]; do
        if ! kill -0 "${WPA_PID}" 2>/dev/null; then
            set_status "failed:wpa_supplicant exited (see config/net.log)"
            echo "[net] wpa_supplicant exited unexpectedly."
            dump_net_diag
            return 1
        fi
        if grep -q "CTRL-EVENT-CONNECTED" /tmp/wpa.log 2>/dev/null; then
            CONNECTED=1
            break
        fi
        if grep -qE "WRONG_KEY|4-Way Handshake failed|AUTH_FAILED" /tmp/wpa.log 2>/dev/null; then
            set_status "failed:Wrong Wi-Fi password"
            echo "[net] Authentication failed."
            dump_net_diag
            return 1
        fi
        sleep 1
        i=$((i + 1))
    done

    if [ "${CONNECTED}" -ne 1 ]; then
        set_status "failed:Could not associate with AP (see config/net.log)"
        echo "[net] Wi-Fi association timed out."
        dump_net_diag
        return 1
    fi

    # Phase 2: obtain DHCP lease after association (with broadcast fallback)
    udhcpc -i wlan0 -f -t 6 -T 2 -A 3 -x hostname:tiny-openmsx >/tmp/udhcpc.log 2>&1 &
    IP_ADDR=""
    i=0
    while [ "$i" -lt 10 ]; do
        IP_ADDR="$(ip -4 addr show dev wlan0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -n 1)"
        if [ -n "${IP_ADDR}" ]; then
            break
        fi
        sleep 1
        i=$((i + 1))
    done

    if [ -z "${IP_ADDR}" ]; then
        killall udhcpc 2>/dev/null || true
        udhcpc -i wlan0 -f -B -t 5 -T 2 -A 3 -x hostname:tiny-openmsx >>/tmp/udhcpc.log 2>&1 &
        i=0
        while [ "$i" -lt 8 ]; do
            IP_ADDR="$(ip -4 addr show dev wlan0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -n 1)"
            if [ -n "${IP_ADDR}" ]; then
                break
            fi
            sleep 1
            i=$((i + 1))
        done
    fi

    if [ -n "${IP_ADDR}" ]; then
        set_status "connected:${IP_ADDR}"
        echo "[net] Wi-Fi connected: ${IP_ADDR}"
        if [ -f "${SMB_ENABLED_FLAG}" ] && pidof ksmbd.mountd >/dev/null 2>&1; then
            start_wsdd2
        fi
    else
        set_status "failed:Associated but DHCP failed (see config/net.log)"
        echo "[net] Wi-Fi failed to obtain IP."
        dump_net_diag
    fi
}

do_enable_wifi() {
    mkdir -p /tiny-openmsx/config/wifi
    : > "${WIFI_ENABLED_FLAG}"
    sync
    do_connect || true
}

do_disable_wifi() {
    rm -f "${WIFI_ENABLED_FLAG}" "${SCAN_FILE}" "${SCAN_STATE_FILE}"
    sync
    do_stop || true
}

do_start_ssh() {
    if [ ! -f "${SSH_ENABLED_FLAG}" ]; then
        echo "[net] SSH is disabled; skipping sshd."
        return 0
    fi

    # Apply persisted SSH password hash for 'tiny' (otherwise keep /etc/shadow.default hash)
    if [ -s "${SSH_SHADOW_FILE}" ]; then
        HASH="$(tr -d '\r\n' < "${SSH_SHADOW_FILE}")"
        apply_tiny_hash "${HASH}"
    fi

    if [ ! -x /usr/sbin/sshd ]; then
        echo "[net] sshd not installed; skipping."
        return 0
    fi

    # Persist SSH host keys on FAT32, but copy to tmpfs with 0600 root perms for sshd
    SSH_DATA="/tiny-openmsx/config/ssh"
    SSH_RUN="/tmp/ssh"
    mkdir -p "${SSH_DATA}" "${SSH_RUN}" /var/empty
    chown root:root "${SSH_RUN}"
    chmod 755 "${SSH_RUN}"

    for type in ed25519 rsa; do
        if [ ! -f "${SSH_DATA}/ssh_host_${type}_key" ]; then
            ssh-keygen -t "${type}" -N "" -f "${SSH_DATA}/ssh_host_${type}_key" >/dev/null 2>&1 || true
        fi
        if [ -f "${SSH_DATA}/ssh_host_${type}_key" ]; then
            cp "${SSH_DATA}/ssh_host_${type}_key" "${SSH_RUN}/ssh_host_${type}_key"
            cp "${SSH_DATA}/ssh_host_${type}_key.pub" "${SSH_RUN}/ssh_host_${type}_key.pub" 2>/dev/null || true
            chown root:root "${SSH_RUN}/ssh_host_${type}_key"
            chmod 600 "${SSH_RUN}/ssh_host_${type}_key"
        fi
    done

    cat > "${SSH_RUN}/sshd_config" <<EOF
Port 22
HostKey ${SSH_RUN}/ssh_host_ed25519_key
HostKey ${SSH_RUN}/ssh_host_rsa_key
AuthorizedKeysFile ${SSH_RUN}/authorized_keys
PermitRootLogin no
AllowUsers tiny
PasswordAuthentication yes
Subsystem sftp /usr/libexec/sftp-server
EOF
    chmod 644 "${SSH_RUN}/sshd_config"

    if [ -f /tiny-openmsx/config/authorized_keys ]; then
        cp /tiny-openmsx/config/authorized_keys "${SSH_RUN}/authorized_keys"
        chown tiny:tiny "${SSH_RUN}/authorized_keys"
        chmod 600 "${SSH_RUN}/authorized_keys"
    fi

    if ! pidof sshd >/dev/null 2>&1; then
        /usr/sbin/sshd -f "${SSH_RUN}/sshd_config"
    fi
    echo "[net] Wi-Fi + SSH/SFTP started."
}

do_enable_ssh() {
    mkdir -p /tiny-openmsx/config/ssh
    : > "${SSH_ENABLED_FLAG}"
    sync
    do_start_ssh || true
    echo "[net] SSH enabled."
}

do_disable_ssh() {
    rm -f "${SSH_ENABLED_FLAG}"
    sync
    killall sshd 2>/dev/null || true
    echo "[net] SSH disabled."
}

start_wsdd2() {
    [ -x /usr/sbin/wsdd2 ] || return 0
    killall wsdd2 2>/dev/null || true
    /usr/sbin/wsdd2 -4 -d -b "vendor:Tiny-openMSX,model:RaspberryPi" >/tmp/wsdd2.log 2>&1 || true
}

do_start_smb() {
    if [ ! -f "${SMB_ENABLED_FLAG}" ]; then
        echo "[net] Windows Share (SMB) is disabled; skipping."
        return 0
    fi

    if [ ! -x /usr/sbin/ksmbd.mountd ]; then
        echo "[net] ksmbd.mountd not installed; skipping."
        return 0
    fi

    modprobe ipv6 2>/dev/null || true
    modprobe ksmbd 2>/dev/null || true
    mkdir -p "${SMB_DATA_DIR}" "${SMB_RUN_DIR}" "${SMB_SHARE_DIR}"

    if ! grep -q " ${SMB_SHARE_DIR} " /proc/mounts 2>/dev/null; then
        mount --bind /tiny-openmsx "${SMB_SHARE_DIR}" 2>/dev/null || true
    fi

    if [ -s "${SMB_PASSDB_PERSIST}" ]; then
        cp "${SMB_PASSDB_PERSIST}" "${SMB_RUN_DIR}/ksmbdpwd.db"
        chmod 600 "${SMB_RUN_DIR}/ksmbdpwd.db"
    else
        sync_ksmbd_password "${DEFAULT_USER_PASS}"
    fi

    cat > "${SMB_RUN_DIR}/ksmbd.conf" <<EOF
[global]
    server string = Tiny-openMSX
    netbios name = tiny-openmsx
    workgroup = WORKGROUP
    server min protocol = SMB2_10
    smb2 max read = 1048576
    smb2 max write = 1048576

[msx]
    comment = Tiny-openMSX Data (/tiny-openmsx)
    path = ${SMB_SHARE_DIR}
    read only = no
    browseable = yes
    crossmnt = yes
    guest ok = no
    valid users = tiny
    force user = tiny
    force group = tiny
    store dos attributes = no
    create mask = 0644
    directory mask = 0755
EOF
    chmod 644 "${SMB_RUN_DIR}/ksmbd.conf"

    if ! pidof ksmbd.mountd >/dev/null 2>&1; then
        /usr/sbin/ksmbd.mountd -C "${SMB_RUN_DIR}/ksmbd.conf" -P "${SMB_RUN_DIR}/ksmbdpwd.db"
    fi
    start_wsdd2
    echo "[net] Windows Share (SMB) + WSDD2 started."
}

do_enable_smb() {
    mkdir -p "${SMB_DATA_DIR}"
    : > "${SMB_ENABLED_FLAG}"
    sync
    do_start_smb || true
    echo "[net] Windows Share (SMB) enabled."
}

do_disable_smb() {
    rm -f "${SMB_ENABLED_FLAG}"
    sync
    if [ -x /usr/sbin/ksmbd.control ]; then
        /usr/sbin/ksmbd.control -s >/dev/null 2>&1 || true
    fi
    killall ksmbd.mountd 2>/dev/null || true
    killall wsdd2 2>/dev/null || true
    umount "${SMB_SHARE_DIR}" 2>/dev/null || true
    echo "[net] Windows Share (SMB) disabled."
}

do_scan_wifi() {
    if [ ! -f "${WIFI_ENABLED_FLAG}" ]; then
        : > "${SCAN_FILE}"
        chown root:tiny "${SCAN_FILE}" 2>/dev/null || true
        chmod 664 "${SCAN_FILE}" 2>/dev/null || true
        set_scan_state "failed:Wi-Fi is disabled"
        return 0
    fi
    set_scan_state "scanning"
    modprobe brcmfmac 2>/dev/null || true

    i=0
    while ! ip link show wlan0 >/dev/null 2>&1 && [ "$i" -lt 5 ]; do
        sleep 1
        i=$((i + 1))
    done

    if ! ip link show wlan0 >/dev/null 2>&1; then
        : > "${SCAN_FILE}"
        chown root:tiny "${SCAN_FILE}" 2>/dev/null || true
        chmod 664 "${SCAN_FILE}" 2>/dev/null || true
        set_scan_state "failed:No wlan0 interface"
        return 0
    fi

    for rf in /sys/class/rfkill/rfkill*/soft; do
        [ -w "${rf}" ] && echo 0 > "${rf}" 2>/dev/null || true
    done
    ip link set wlan0 up 2>/dev/null || true

    SCAN_RAW="/tmp/iw-scan.raw"
    if ! iw dev wlan0 scan > "${SCAN_RAW}" 2>/dev/null; then
        sleep 1
        if ! iw dev wlan0 scan > "${SCAN_RAW}" 2>/dev/null; then
            iw dev wlan0 scan dump > "${SCAN_RAW}" 2>/dev/null || : > "${SCAN_RAW}"
        fi
    fi

    awk '
    function flush_bss() {
        if (in_bss && ssid != "" && substr(ssid, 1, 4) != "\\x00") {
            if (!(ssid in best_sig) || sig > best_sig[ssid]) {
                best_sig[ssid] = sig
                best_sec[ssid] = sec
            }
        }
    }
    /^BSS / {
        flush_bss()
        in_bss = 1
        sig = -100
        ssid = ""
        sec = "Open"
        next
    }
    /^[[:space:]]*signal:[[:space:]]*/ {
        sig = int($2)
        next
    }
    /^[[:space:]]*SSID:[[:space:]]*/ {
        line = $0
        sub(/^[[:space:]]*SSID:[[:space:]]*/, "", line)
        ssid = line
        next
    }
    /^[[:space:]]*RSN:/ {
        sec = "WPA2"
        next
    }
    /^[[:space:]]*\* Authentication suites:.*SAE/ {
        if (sec == "WPA2") sec = "WPA3"
        next
    }
    /^[[:space:]]*WPA:/ {
        if (sec == "Open") sec = "WPA"
        next
    }
    /^[[:space:]]*capability:.*Privacy/ {
        if (sec == "Open") sec = "WEP"
        next
    }
    END {
        flush_bss()
        for (s in best_sig) {
            printf "%d\t%s\t%s\n", best_sig[s], best_sec[s], s
        }
    }
    ' "${SCAN_RAW}" | sort -t "$(printf '\t')" -k1,1nr > "${SCAN_FILE}.tmp"

    chown root:tiny "${SCAN_FILE}.tmp" 2>/dev/null || true
    chmod 664 "${SCAN_FILE}.tmp" 2>/dev/null || true
    mv "${SCAN_FILE}.tmp" "${SCAN_FILE}"
    rm -f "${SCAN_RAW}"
    set_scan_state "done"
}

eth0_watcher() {
    [ -d /sys/class/net/eth0 ] || return 0
    ip link set eth0 up 2>/dev/null || true
    ETH_DHCP_PID=""

    while true; do
        CARRIER=0
        [ -r /sys/class/net/eth0/carrier ] && CARRIER="$(cat /sys/class/net/eth0/carrier 2>/dev/null || echo 0)"
        if [ "${CARRIER}" = "1" ]; then
            ETH_IP="$(ip -4 addr show dev eth0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -n 1)"
            if [ -z "${ETH_IP}" ]; then
                if [ -n "${ETH_DHCP_PID}" ]; then
                    kill "${ETH_DHCP_PID}" 2>/dev/null || true
                    ETH_DHCP_PID=""
                fi
                udhcpc -i eth0 -f -t 6 -T 2 -A 3 -x hostname:tiny-openmsx >/tmp/udhcpc-eth0.log 2>&1 &
                ETH_DHCP_PID=$!
                i=0
                while [ "$i" -lt 10 ]; do
                    ETH_IP="$(ip -4 addr show dev eth0 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -n 1)"
                    if [ -n "${ETH_IP}" ]; then
                        echo "[net] Ethernet connected: ${ETH_IP}"
                        if [ -f "${SMB_ENABLED_FLAG}" ] && pidof ksmbd.mountd >/dev/null 2>&1; then
                            start_wsdd2
                        fi
                        break
                    fi
                    sleep 1
                    i=$((i + 1))
                done
            fi
        elif [ -n "${ETH_DHCP_PID}" ]; then
            kill "${ETH_DHCP_PID}" 2>/dev/null || true
            ETH_DHCP_PID=""
            ip addr flush dev eth0 2>/dev/null || true
        fi
        sleep 5
    done
}

case "${1:-}" in
    --daemon)
        mkdir -p "${NET_RUN_DIR}"
        chown root:tiny "${NET_RUN_DIR}"
        chmod 770 "${NET_RUN_DIR}"
        rm -f "${CMD_FIFO}"
        mkfifo -m 660 "${CMD_FIFO}"
        chown root:tiny "${CMD_FIFO}"

        eth0_watcher &
        do_connect || true
        do_start_ssh || true
        do_start_smb || true

        exec 3<>"${CMD_FIFO}"
        while IFS= read -r cmd <&3; do
            case "${cmd}" in
                connect) do_connect || true ;;
                stop) do_stop || true ;;
                set-user-password) do_set_user_password || true ;;
                set-ssh-password) do_set_user_password || true ;;
                enable-wifi) do_enable_wifi || true ;;
                disable-wifi) do_disable_wifi || true ;;
                enable-ssh) do_enable_ssh || true ;;
                disable-ssh) do_disable_ssh || true ;;
                enable-smb) do_enable_smb || true ;;
                disable-smb) do_disable_smb || true ;;
                scan-wifi) do_scan_wifi || true ;;
            esac
        done
        ;;
    --stop)
        do_stop
        ;;
    --set-user-password)
        do_set_user_password
        ;;
    --set-ssh-password)
        do_set_user_password
        ;;
    --enable-wifi)
        do_enable_wifi
        ;;
    --disable-wifi)
        do_disable_wifi
        ;;
    --enable-ssh)
        do_enable_ssh
        ;;
    --disable-ssh)
        do_disable_ssh
        ;;
    --enable-smb)
        do_enable_smb
        ;;
    --disable-smb)
        do_disable_smb
        ;;
    --scan-wifi)
        do_scan_wifi
        ;;
    *)
        do_connect
        ;;
esac
