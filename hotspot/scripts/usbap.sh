#!/system/bin/sh
# ev6kr.usbap (NEMESIS package, root service usbap): the hotspot wireless CarPlay joins on a
# Korean EV6, which has no Wi-Fi chip, on a USB Wi-Fi dongle, with our own drivers. Needs no
# HMG-API, no usbwifi.hotspot and no ev6kr.usbap.sync. The stock CarPlay hotspot settings
# (ConnectivitySSID/PSK and the channel in /data/misc/wifi/softap.conf, what the iAP2 server hands
# the iPhone) go straight into hostapd.
#
#   drivers  modules/<driver>_<ro.board.platform>.ko (driver/build.sh), each with .ids (the USB ids it
#            takes), .srcversion, .args (its module parameters) and .usb (its USB driver name):
#            8851bu (RTL8851BU/RTL8831BU: ipTIME AX900UA, AX900MINI) and 88x2bu (RTL8812BU/RTL8822BU:
#            ipTIME A3000mini). All are loaded as soon as the service starts at boot, before the dongle
#            shows up: a driver then takes the dongle as it appears, before the head unit's
#            projection stack opens it to ask for accessory (AOA) mode (loaded 2 s after the dongle,
#            its chip didn't answer: "Chip id is undefined", 8th car test). Interfaces rtwlan%d.
#   CD       a dongle that first shows a CD-ROM (the AX900UA's "RTK Driver Storage", 0bda:1a2b) is
#            ejected through SCSI generic (scripts/rtwlan.sh zerocd_check, bin/sg-*.bin)
#   AP       the stock /system/bin/hostapd (nl80211) on the newest rtwlan interface, 192.168.43.1/24
#   DHCP     the stock /system/bin/dnsmasq, DHCP only (no DNS, no gateway: the phone keeps its
#            own mobile data), 192.168.43.10-100
#   watch    every 3 s: dongle pulled or plugged, hostapd/dnsmasq gone, settings changed
#   guard    the drivers are new to this car: when the head unit restarted twice in a row within
#            3 minutes of a driver being loaded (the next boot starting right after), the drivers
#            stay off until the package's Launch entry (bin/status.sh) or a reinstall turns them on
#   extras   the shared dongle side (scripts/rtwlan.sh): receive backlog, network sampler, debug
#            logcat, TX path/power tuning
#
# Files: $DATA (/data/local/ev6kr_usbap, kept across updates): usbap.log(.old), usbap.tune,
# usbap.netsample.txt, usbap.logcat.txt, usbap.debug (debug logging on, from the trylog stick's
# EV6KR-DEBUG-ON), state (one line for the Launch entry), boots (the guard's record), drivers.off
# (the guard tripped), backup/.
# $RUN (/data/local/tmp/ev6kr_usbap, readable by DiPO, where the CarPlay mod looks):
# hostapd.conf (600, the wifi user's), hostapd.pid/.log, iface, insmod.log, dhcp/ (dnsmasq's).
# NEMESIS keeps the service's own output in /data/nemesis/logs/ev6kr.usbap/usbap.log.
# The unit's shell is mksh with toolbox only (see scripts/rtwlan.sh).
MOD_DIR=${MOD_DIR:-/data/nemesis/apps/ev6kr.usbap}
DATA=${DATA:-/data/local/ev6kr_usbap}
RUN=${RUN:-/data/local/tmp/ev6kr_usbap}
NEMESIS_DIR=${NEMESIS_DIR:-/data/nemesis}
HMGAPI_MODS=${HMGAPI_MODS:-/data/hmgapi/mods}
SOFTAP=${SOFTAP:-/data/misc/wifi/softap.conf}
USB_DEVICES=${USB_DEVICES:-/sys/bus/usb/devices}
SYSMODULE=${SYSMODULE:-/sys/module}
HOSTAPD=${HOSTAPD:-/system/bin/hostapd}
DNSMASQ=${DNSMASQ:-/system/bin/dnsmasq}
SLEEP_BIN=${SLEEP_BIN:-/system/bin/sleep}
HOOK_DIR=${HOOK_DIR:-/data/hmgapi/hook}
# the stock hostapd drops to the wifi user (AID_WIFI 1010) as it starts: what it reads or writes
# after that (its settings, the entropy file, the control socket folder) belongs to that user
HOSTAPD_UID=${HOSTAPD_UID:-1010}
export PATH=${EV6KR_TEST_PATH:+$EV6KR_TEST_PATH:}/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin
LOG=$DATA/usbap.log
BACKUP_DIR=$DATA/backup
RT_BASE=$DATA/usbap
RT_BIN=$MOD_DIR/bin
SAY_TAG=EV6KR-USBAP
. "$MOD_DIR/scripts/rtwlan.sh"
JAR=$MOD_DIR/bin/softapconf.jar
AP_NET=192.168.43
AP_IP=$AP_NET.1
INTERVAL=${INTERVAL:-3}
# the guard: a boot that ended within GUARD_SECS of a driver load, the next boot starting within
# GUARD_GAP of its last sign of life, counts as a crash; GUARD_TRIPS of them in a row turn it on
GUARD_SECS=${GUARD_SECS:-180}
GUARD_GAP=${GUARD_GAP:-120}
GUARD_TRIPS=${GUARD_TRIPS:-2}

# --- what else might run the hotspot ---------------------------------------------------------
other_hotspot() {   # usbwifi.hotspot, or the old HMG-API mod usb-hotspot-kr, would fight over the dongle
    if [ -d "$NEMESIS_DIR/apps/usbwifi.hotspot" ] || [ -d "$NEMESIS_DIR/packages/usbwifi.hotspot" ]; then
        putline usbwifi.hotspot; return 0
    fi
    [ -d "$HMGAPI_MODS/usb-hotspot-kr" ] && { putline "the HMG-API mod usb-hotspot-kr"; return 0; }
    return 1
}

# --- the state line (what the package's Launch entry shows) -------------------------------------
STATE=""
state() {   # state <text>: written when it changes
    [ "$1" = "$STATE" ] && return 0
    STATE=$1
    putline "$1" > "$DATA/state.tmp" 2>/dev/null && mv "$DATA/state.tmp" "$DATA/state" 2>/dev/null
    return 0
}

# --- the drivers --------------------------------------------------------------------------------
PLATFORM=""; DRIVERS=""
drv_files() {   # DRIVERS: the drivers with a module for this platform, in the order to load them
    local _k _n
    PLATFORM=$(getprop ro.board.platform 2>/dev/null)
    [ -n "$PLATFORM" ] || PLATFORM=tcc803x
    DRIVERS=""
    for _k in "$MOD_DIR"/modules/*_"$PLATFORM".ko; do
        [ -f "$_k" ] || continue
        _n=${_k##*/}
        DRIVERS="$DRIVERS ${_n%_$PLATFORM.ko}"
    done
    DRIVERS=${DRIVERS# }
}
drv_file() {   # drv_file <driver> <ext>: its file (ko, ids, srcversion, args, usb)
    putline "$MOD_DIR/modules/${1}_$PLATFORM.$2"
}
drv_line() {   # drv_line <driver> <ext>: the first line of that file
    local _l=""
    [ -f "$(drv_file "$1" "$2")" ] && read -r _l < "$(drv_file "$1" "$2")"
    putline "$_l"
}
DONGLE=""; DONGLE_DRV=""
dongle_id() {   # a dongle one of the drivers takes is on the bus: DONGLE (vendor:product), DONGLE_DRV
    local _d _v _p _r
    for _d in "$USB_DEVICES"/*; do
        [ -f "$_d/idVendor" ] && [ -f "$_d/idProduct" ] || continue
        read -r _v < "$_d/idVendor"
        read -r _p < "$_d/idProduct"
        for _r in $DRIVERS; do
            if grep -q -x "$_v:$_p" "$(drv_file "$_r" ids)" 2>/dev/null; then
                DONGLE=$_v:$_p; DONGLE_DRV=$_r
                return 0
            fi
        done
    done
    DONGLE=""; DONGLE_DRV=""
    return 1
}
dongle_intfs() {   # the USB interfaces (e.g. 4-1:1.0) of the dongle DONGLE on the bus
    local _d _v _p _i
    for _d in "$USB_DEVICES"/*; do
        [ -f "$_d/idVendor" ] && [ -f "$_d/idProduct" ] || continue
        read -r _v < "$_d/idVendor"
        read -r _p < "$_d/idProduct"
        [ "$_v:$_p" = "$DONGLE" ] || continue
        for _i in "$_d"/*:*; do [ -d "$_i" ] && putline "${_i##*/}"; done
    done
}
driver_lines() {   # driver_lines <file>: the drivers' lines in the kernel log now (it holds 128 KB
    # and other output pushes them out), for a dongle the driver didn't start; the trylog stick
    # copies the file. Serial-number lines left out (none of these has one).
    {
        putline "$(date) dongle $DONGLE, driver $DONGLE_DRV"
        dmesg 2>/dev/null | grep -E 'PHL:|RTW:|\[MAC\]' | grep -v -i -E 'serialno|command line|SerialNumber'
    } > "$1" 2>/dev/null
    return 0
}
UNBOUND=0
dongle_taken() {   # the driver has the dongle; if not, after ~12 s ask it once more, then say so
    local _i _u
    usb_dongle_bound && { UNBOUND=0; return 0; }
    UNBOUND=$((UNBOUND + 1))
    if [ "$UNBOUND" = 4 ]; then
        driver_lines "$DATA/driver-start.log"
        _u=$(drv_line "$DONGLE_DRV" usb)
        for _i in $(dongle_intfs); do
            [ -n "$_u" ] && putline "$_i" > "$USB_DRIVERS/$_u/bind" 2>/dev/null
        done
        say "the $DONGLE_DRV driver hasn't taken the dongle $DONGLE (its start failed, its lines are in driver-start.log): asked it to try again"
    elif [ "$UNBOUND" = 8 ]; then
        driver_lines "$DATA/driver-retry.log"
        say "the dongle $DONGLE still isn't running: unplug it and plug it back in (the driver is loaded now and takes it as it appears)"
        state "동글($DONGLE)이 시작되지 않음: 뽑았다가 다시 꽂으세요"
    fi
    return 1
}
lastline() {   # lastline <file>
    local _l _last=""
    [ -f "$1" ] || return 0
    while read -r _l || [ -n "$_l" ]; do [ -n "$_l" ] && _last=$_l; done < "$1"
    putline "$_last"
}
loaded() {   # loaded <driver>: in the kernel now
    grep -q "^$1 " "$PROC/modules" 2>/dev/null
}
driver_ready() {   # driver_ready <driver>: 0 when our build of it is in the kernel (loaded now if need be)
    local _d=$1 _ko _ours _now _boot _args
    _ko=$(drv_file "$_d" ko)
    _ours=$(drv_line "$_d" srcversion)
    if loaded "$_d"; then
        _now=$(cat "$SYSMODULE/$_d/srcversion" 2>/dev/null)
        if [ -n "$_ours" ] && [ "$_now" != "$_ours" ]; then
            note "another $_d driver is loaded (srcversion $_now, ours $_ours; usbwifi.hotspot's?): reboot the head unit to use ours"
            return 1
        fi
        return 0
    fi
    [ -f "$_ko" ] || { note "no $_d driver for $PLATFORM in this package"; return 1; }
    [ -f "$DATA/drivers.off" ] && return 1
    _boot=$(cat "$PROC/sys/kernel/random/boot_id" 2>/dev/null)
    if [ -n "$_boot" ] && grep -q -x "$_d $_boot" "$RUN/insmod.failed" 2>/dev/null; then
        note "the $_d driver didn't load this boot ($(lastline "$RUN/insmod.log")): not tried again before a reboot"
        return 1
    fi
    _args=$(drv_line "$_d" args)
    say "loading ${_ko##*/} ($_args)"
    guard_loaded
    putline "== $(date) $_d" >> "$RUN/insmod.log"
    insmod "$_ko" $_args >> "$RUN/insmod.log" 2>&1
    if loaded "$_d"; then
        say "driver loaded: $_d $(cat "$SYSMODULE/$_d/version" 2>/dev/null)"
        return 0
    fi
    say "the $_d driver didn't load: $(lastline "$RUN/insmod.log")"
    putline "$_d $_boot" >> "$RUN/insmod.failed"
    return 1
}

# --- the guard ----------------------------------------------------------------------------------
# $DATA/boots: one line per boot that loaded a driver: "<boot id> <boot time (s since 1970, /proc/stat
# btime)> <uptime at the load> <uptime last seen> ok|-". "ok" once the boot is GUARD_SECS past the load.
BOOT_ID=""; BTIME=0; G_LOAD=""; G_OK=""; G_SEEN=0
uptime_s() {   # whole seconds since boot
    local _u _r
    read -r _u _r < "$PROC/uptime" 2>/dev/null
    putline "${_u%%.*}"
}
guard_boot() {   # at start: this boot's id and time; trip the guard on crash-like boots before it
    local _l _id _bt _ld _seen _ok _p="" _n=0 _keep="" _c=0 _out=""
    BOOT_ID=$(cat "$PROC/sys/kernel/random/boot_id" 2>/dev/null)
    BTIME=0
    while read -r _l _bt _ld; do [ "$_l" = btime ] && BTIME=$_bt; done < "$PROC/stat" 2>/dev/null
    [ -f "$DATA/boots" ] || return 0
    # oldest first: each earlier boot is judged once the start of the boot after it is known.
    # Crash-like: a driver loaded, it ended before GUARD_SECS from the load, and the next boot
    # started within GUARD_GAP of its last sign of life (a negative gap, a clock not set yet,
    # doesn't count). _n: crash-like boots in a row just before this one.
    while read -r _id _bt _ld _seen _ok; do
        [ -n "$_id" ] && [ "$_id" != "$BOOT_ID" ] || continue
        [ -n "$_p" ] && _n=$(guard_judge "$_p" "$_bt" "$_n")
        _p="$_bt $_ld $_seen $_ok"
        _keep="$_keep$_id $_bt $_ld $_seen $_ok$NL"
        _c=$((_c + 1))
    done < "$DATA/boots"
    [ -n "$_p" ] && _n=$(guard_judge "$_p" "$BTIME" "$_n")
    if [ "$_n" -ge "$GUARD_TRIPS" ] && [ ! -f "$DATA/drivers.off" ]; then
        putline "$BOOT_ID $_n" > "$DATA/drivers.off"
        say "GUARD: the head unit restarted $_n times in a row within $GUARD_SECS s of loading a driver: the drivers stay off (the package's Launch entry, or a reinstall, turns them on)"
    fi
    # the record keeps the last 5 boots only
    for _l in $(guard_lines "$_keep"); do
        [ "$_c" -le 5 ] && _out="$_out$(guard_spaces "$_l")$NL"
        _c=$((_c - 1))
    done
    putraw "$_out" > "$DATA/boots"
    return 0
}
guard_judge() {   # guard_judge "<btime> <load> <seen> <ok>" <next boot's btime> <streak>: the new streak
    local _gap
    set -- $1 "$2" "$3"
    _gap=$(($5 - ($1 + $3)))
    if [ "$4" != ok ] && [ "$_gap" -ge 0 ] && [ "$_gap" -le "$GUARD_GAP" ] && [ $(($3 - $2)) -lt "$GUARD_SECS" ]; then
        putline $(($6 + 1))
    else
        putline 0
    fi
}
guard_lines() {   # the lines of $1 as words (spaces as '|')
    local _IFS=$IFS _l
    IFS=$NL
    for _l in $1; do
        IFS=$_IFS
        set -- $_l
        putline "$1|$2|$3|$4|$5"
        IFS=$NL
    done
    IFS=$_IFS
}
guard_spaces() {   # guard_spaces <a|b|c|d|e>
    local _IFS=$IFS
    IFS='|'
    set -- $1
    IFS=$_IFS
    putline "$1 $2 $3 $4 $5"
}
guard_write() {   # this boot's line in $DATA/boots
    local _id _rest _out=""
    if [ -f "$DATA/boots" ]; then
        while read -r _id _rest; do
            [ -n "$_id" ] && [ "$_id" != "$BOOT_ID" ] && _out="$_out$_id $_rest$NL"
        done < "$DATA/boots"
    fi
    putraw "$_out$BOOT_ID $BTIME $G_LOAD $G_SEEN ${G_OK:--}$NL" > "$DATA/boots.tmp" && mv "$DATA/boots.tmp" "$DATA/boots"
}
guard_loaded() {   # a driver is about to be loaded this boot
    [ -n "$G_LOAD" ] && return 0
    G_LOAD=$(uptime_s)
    G_SEEN=$G_LOAD
    guard_write
}
guard_tick() {   # each pass until GUARD_SECS after the load: the last sign of life, then "ok"
    local _u
    [ -n "$G_LOAD" ] && [ -z "$G_OK" ] || return 0
    _u=$(uptime_s)
    G_SEEN=$_u
    [ $((_u - G_LOAD)) -ge "$GUARD_SECS" ] && G_OK=ok
    guard_write
}

# --- the stock CarPlay hotspot settings -----------------------------------------------------------
CP_SSID=""; CP_PASS=""; CP_MODE=""; CP_CHANNEL=""; SOFTAP_SIG="-"
AP_SSID=""; AP_PASS=""; AP_HW_MODE=""; AP_CHANNEL=""
read_settings() {   # SoftApConf prints them shell-quoted: AP_SSID, AP_PASS, AP_HW_MODE, AP_CHANNEL
    local _out
    _out=$(CLASSPATH="$JAR" app_process /system/bin ev6kr.cpw.SoftApConf usbconf "$SOFTAP" 2>>"$LOG")
    case "$_out" in AP_SSID=*) ;; *) return 1 ;; esac
    AP_SSID=""; AP_PASS=""; AP_HW_MODE=""; AP_CHANNEL=""
    eval "$_out"
    [ -n "$AP_SSID" ] && [ -n "$AP_PASS" ] && [ -n "$AP_CHANNEL" ] || return 1
    CP_SSID=$AP_SSID; CP_PASS=$AP_PASS; CP_MODE=${AP_HW_MODE:-a}; CP_CHANNEL=$AP_CHANNEL
}
settings_current() {   # AP_*: the stock settings (read again when softap.conf changes), tuned channel
    local _sig _c
    _sig=$(md5 "$SOFTAP" 2>/dev/null) || _sig=$(ls -l "$SOFTAP" 2>/dev/null)
    if [ -z "$CP_SSID" ] || [ "$_sig" != "$SOFTAP_SIG" ]; then
        if read_settings; then
            SOFTAP_SIG=$_sig
        elif [ -z "$CP_SSID" ]; then
            return 1
        fi
    fi
    AP_SSID=$CP_SSID; AP_PASS=$CP_PASS; AP_HW_MODE=$CP_MODE; AP_CHANNEL=$CP_CHANNEL
    _c=$(tune_get channel)
    case "$_c" in 36|40|44|48|149|153|157|161|165) AP_CHANNEL=$_c; AP_HW_MODE=a ;; esac
    return 0
}

# --- hostapd and dnsmasq --------------------------------------------------------------------------
write_conf() {   # write_conf <iface>: hostapd's settings, readable by its wifi user only
    local _f=$RUN/hostapd.conf _cc
    _cc=$(tune_get country)
    case "$_cc" in [A-Z][A-Z]) ;; *) _cc=KR ;; esac
    (
        umask 077
        {
            putline "interface=$1"
            putline "driver=nl80211"
            putline "ctrl_interface=$RUN/ctrl"
            putline "ssid=$AP_SSID"
            # the country for the regulatory checks: a 5 GHz AP channel a world-wide default marks
            # "no beaconing" is refused ("Could not set channel for kernel driver", standalone 0.1.2)
            putline "country_code=$_cc"
            putline "hw_mode=$AP_HW_MODE"
            putline "channel=$AP_CHANNEL"
            putline "ieee80211n=1"
            putline "wmm_enabled=1"
            putline "ignore_broadcast_ssid=0"
            putline "wpa=2"
            putline "wpa_key_mgmt=WPA-PSK"
            putline "rsn_pairwise=CCMP"
            putline "wpa_passphrase=$AP_PASS"
        } > "$_f.tmp"
    ) && mv "$_f.tmp" "$_f" || return 1
    chown "$HOSTAPD_UID:$HOSTAPD_UID" "$_f" 2>/dev/null
    return 0
}
route_tables() {   # policy routing tables in "ip rule" (not local/main/default): Android sends
    # unmarked traffic through one before main (rule 10000 -> table 60 here), so the hotspot's
    # subnet goes in each of them too
    local _w _next="" _seen=" "
    for _w in $(ip rule show 2>/dev/null); do
        if [ -n "$_next" ]; then
            case "$_w" in ''|*[!0-9]*) ;; *)
                case "$_seen" in *" $_w "*) ;; *) _seen="$_seen$_w "; putline "$_w" ;; esac ;;
            esac
            _next=""
        fi
        [ "$_w" = lookup ] && _next=1
    done
}
udp_port_busy() {   # udp_port_busy <port as 4 hex digits>: a socket bound to it
    local _f _sl _l _rest
    for _f in "$PROC/net/udp" "$PROC/net/udp6"; do
        [ -r "$_f" ] || continue
        while read -r _sl _l _rest; do
            case "$_l" in *:"$1") return 0 ;; esac
        done < "$_f"
    done
    return 1
}
fw_note() {   # the firewall's policies and anything about the dongle's interfaces, into the log
    putline "-- iptables (policies, rtwlan rules) at the hotspot start" >> "$LOG"
    iptables -S 2>/dev/null | grep -e '^-P' -e rtwlan >> "$LOG" 2>/dev/null
    return 0
}
pid_of() {   # pid_of <pid file> <comm>: the pid when that process still runs
    local _p="" _c=""
    [ -f "$1" ] && read -r _p < "$1"
    case "$_p" in ''|*[!0-9]*) return 1 ;; esac
    [ -f "$PROC/$_p/comm" ] && read -r _c < "$PROC/$_p/comm"
    [ "$_c" = "$2" ] && putline "$_p"
}
stop_pid() {   # stop_pid <pid file> <comm>
    local _p
    _p=$(pid_of "$1" "$2") && kill "$_p" 2>/dev/null
    rm -f "$1"
}
dhcp_start() {   # dhcp_start <iface>
    local _if=$1
    udp_port_busy 0043 && note "UDP port 67 is already taken (another DHCP server?): phones may get no address"
    rm -f "$RUN/dhcp/dnsmasq.pid" "$RUN/dhcp/in.pid"
    # Android's dnsmasq reads netd's commands on stdin and stops serving when it closes: a writer
    # gives it the interface list once (no newline: the name would carry it) and holds the pipe
    sh -c 'echo $$ > "$1"; print -n -- "update_ifaces:$2" 2>/dev/null || printf %s "update_ifaces:$2"; exec "$3" 2000000000' \
        sh "$RUN/dhcp/in.pid" "$_if" "$SLEEP_BIN" | \
        "$DNSMASQ" --keep-in-foreground --no-resolv --no-poll --port=0 --dhcp-broadcast --log-dhcp \
            --interface="$_if" --dhcp-range="$AP_NET.10,$AP_NET.100,12h" --dhcp-option=3 --dhcp-option=6 \
            --dhcp-leasefile="$RUN/dhcp/dnsmasq.leases" --pid-file="$RUN/dhcp/dnsmasq.pid" \
            >> "$RUN/dhcp/dnsmasq.log" 2>&1 &
    sleep 1
}
AP_IF=""; AP_WANT=""; AP_STARTS=0
ap_alive() {
    pid_of "$RUN/hostapd.pid" hostapd >/dev/null && pid_of "$RUN/dhcp/dnsmasq.pid" dnsmasq >/dev/null
}
ap_start() {   # ap_start <iface>
    local _if=$1 _t
    mkdir -p "$RUN/ctrl" "$RUN/dhcp" 2>/dev/null
    chmod 755 "$RUN" 2>/dev/null
    chmod 777 "$RUN/dhcp" 2>/dev/null   # dnsmasq drops to nobody after start
    # hostapd's own: the control socket folder and the entropy file it rewrites (8th test: as
    # root-only files, hostapd couldn't open its settings and never started)
    [ -f "$RUN/entropy.bin" ] || : > "$RUN/entropy.bin"
    chown "$HOSTAPD_UID:$HOSTAPD_UID" "$RUN/ctrl" "$RUN/entropy.bin" 2>/dev/null
    chmod 770 "$RUN/ctrl" 2>/dev/null
    chmod 600 "$RUN/entropy.bin" 2>/dev/null
    write_conf "$_if" || { note "can't write $RUN/hostapd.conf"; return 1; }
    # the link settings (A-MPDU refused, ...) before hostapd lets a phone in
    tune_rtl
    ip link set "$_if" up >/dev/null 2>&1
    ip -4 addr flush dev "$_if" >/dev/null 2>&1
    ip addr add "$AP_IP/24" broadcast "$AP_NET.255" dev "$_if" >/dev/null 2>&1
    for _t in $(route_tables); do
        ip route replace "$AP_NET.0/24" dev "$_if" table "$_t" >/dev/null 2>&1
    done
    fw_note
    putline "== $(date) hostapd on $_if" >> "$RUN/hostapd.log"
    "$HOSTAPD" -e "$RUN/entropy.bin" "$RUN/hostapd.conf" >> "$RUN/hostapd.log" 2>&1 &
    putline "$!" > "$RUN/hostapd.pid"
    chmod 644 "$RUN/hostapd.pid" 2>/dev/null
    sleep 2
    # hostapd brings the interface up itself and may have taken the address with it
    ip -4 addr show dev "$_if" 2>/dev/null | grep -q "inet $AP_IP/" \
        || ip addr add "$AP_IP/24" broadcast "$AP_NET.255" dev "$_if" >/dev/null 2>&1
    dhcp_start "$_if"
    AP_IF=$_if
    putline "$_if" > "$RUN/iface"
    AP_STARTS=$((AP_STARTS + 1))
    say "hotspot on $_if ($DONGLE_DRV, $DONGLE): SSID $AP_SSID, channel $AP_CHANNEL (802.11$AP_HW_MODE), $AP_IP/24"
}
ap_stop() {   # ap_stop <why>
    stop_pid "$RUN/hostapd.pid" hostapd
    stop_pid "$RUN/dhcp/dnsmasq.pid" dnsmasq
    stop_pid "$RUN/dhcp/in.pid" sleep
    [ -n "$AP_IF" ] && [ -e "$SYSNET/$AP_IF" ] && ip -4 addr flush dev "$AP_IF" >/dev/null 2>&1
    rm -f "$RUN/iface"
    [ -n "$AP_IF" ] && say "hotspot off on $AP_IF ($1)"
    AP_IF=""
    AP_WANT=""
}
stale_cleanup() {   # pid files from before a reboot name other processes now: forget them
    local _boot
    _boot=$(cat "$PROC/sys/kernel/random/boot_id" 2>/dev/null)
    if [ "$(cat "$RUN/boot" 2>/dev/null)" != "$_boot" ]; then
        rm -f "$RUN/hostapd.pid" "$RUN/dhcp/dnsmasq.pid" "$RUN/dhcp/in.pid" "$RUN/iface" "$RUN/insmod.failed"
        putline "$_boot" > "$RUN/boot"
    elif pid_of "$RUN/hostapd.pid" hostapd >/dev/null || pid_of "$RUN/dhcp/dnsmasq.pid" dnsmasq >/dev/null; then
        # the same boot, the service restarted: the previous hostapd and dnsmasq are ours
        say "service restarted: stopping the previous hostapd and dnsmasq"
        ap_stop "service restarted"
    fi
}
phones() {   # how many phones the hotspot's DHCP has seen with a live neighbour entry
    local _ip _hw _fl _mac _mask _dev _n=0
    [ -n "$AP_IF" ] || { putline 0; return 0; }
    while read -r _ip _hw _fl _mac _mask _dev; do
        [ "$_dev" = "$AP_IF" ] && [ "$_fl" != 0x0 ] && _n=$((_n + 1))
    done < "$PROC/net/arp" 2>/dev/null
    putline "$_n"
}

# --- one pass, the loop ---------------------------------------------------------------------------
QUIET=0
usbap_pass() {
    local _if _want _why
    if ! dongle_id; then
        [ -n "$AP_IF" ] && ap_stop "dongle gone"
        note "waiting for a USB Wi-Fi dongle"
        if [ -f "$DATA/drivers.off" ]; then
            state "드라이버 꺼짐(빠른 재시작이 이어져 자동으로 끔): 이 버튼을 한 번 더 누르면 다시 켭니다"
        else
            state "동글 기다리는 중 (드라이버: $DRIVERS)"
        fi
        return 0
    fi
    if [ -f "$DATA/drivers.off" ]; then
        note "dongle $DONGLE on the bus, but the guard has the drivers off"
        state "드라이버 꺼짐(빠른 재시작이 이어져 자동으로 끔): 이 버튼을 한 번 더 누르면 다시 켭니다"
        return 0
    fi
    driver_ready "$DONGLE_DRV" || { state "동글 $DONGLE: $DONGLE_DRV 드라이버를 올리지 못함 (로그 참고)"; return 0; }
    dongle_taken || { note "dongle $DONGLE on the bus, the $DONGLE_DRV driver hasn't taken it yet"; return 0; }
    _if=$(newest_rtwlan)
    [ -n "$_if" ] || { note "dongle $DONGLE on the bus, waiting for its interface"; return 0; }
    settings_current || { note "can't read the stock CarPlay hotspot settings ($SOFTAP)"; state "순정 카플레이 핫스팟 설정을 읽지 못함"; return 0; }
    _want="$_if|$AP_SSID|$AP_PASS|$AP_HW_MODE|$AP_CHANNEL"
    if [ "$_want" = "$AP_WANT" ] && ap_alive; then
        state "핫스팟 켜짐: $_if, 채널 $AP_CHANNEL, 동글 $DONGLE ($DONGLE_DRV), 접속 $(phones)대"
        return 0
    fi
    # many restarts: every 10th pass only (~30 s)
    if [ "$AP_STARTS" -ge 5 ]; then
        QUIET=$((QUIET + 1))
        [ "$QUIET" -ge 10 ] || return 0
        QUIET=0
    fi
    if [ -n "$AP_IF" ]; then
        if [ "$_want" != "$AP_WANT" ]; then _why="interface or settings changed"; else _why="hostapd or dnsmasq stopped"; fi
        ap_stop "$_why"
    fi
    if ap_start "$_if"; then
        AP_WANT=$_want
        state "핫스팟 시작: $_if, 채널 $AP_CHANNEL, 동글 $DONGLE ($DONGLE_DRV)"
    fi
    return 0
}
guard_check() {   # HMG-API's boot guard (the CarPlay mod's hooks): from 1.1.0 they go off after 6
    # zygote starts in a row that didn't last 2 minutes (hook/starts), or 3 in one kernel boot
    # (hook/boot: "<boot id> <count>"; 1.0.2 had starts >= 3 only), until a start lasts or it's reset
    local _n _b _c _id
    _n=$(cat "$HOOK_DIR/starts" 2>/dev/null)
    case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
    _c=0
    if [ -f "$HOOK_DIR/boot" ]; then
        read -r _b _c < "$HOOK_DIR/boot"
        _id=$(cat "$PROC/sys/kernel/random/boot_id" 2>/dev/null)
        case "$_c" in ''|*[!0-9]*) _c=0 ;; esac
        [ "$_b" = "$_id" ] || _c=0
    fi
    if [ "$_n" -ge 6 ] || [ "$_c" -ge 3 ] || { [ "$_n" -ge 3 ] && [ ! -f "$HOOK_DIR/boot" ]; }; then
        say "HMG-API's boot guard has its hooks off (hook/starts=$_n, this boot $_c, after quick restarts): wireless CarPlay's hooks don't run until it's reset (trylog stick: EV6KR-HOOKS-RESET)"
    elif [ "$_n" -ge 3 ]; then
        say "HMG-API's boot guard counts $_n quick starts in a row (hooks off at 6 on HMG-API 1.1.0)"
    fi
    return 0
}
usbap_exit() {
    trap - TERM INT HUP
    DEBUG_STOP=1
    ap_stop "service stopped"
    tune_untune
    net_untune
    debug_logcat
    say "ev6kr.usbap stop"
    exit 0
}
usbap_main() {
    local _n=0 _d _o
    mkdir -p "$DATA" "$RUN" "$RUN/dhcp" "$BACKUP_DIR" 2>/dev/null
    chmod 700 "$DATA" 2>/dev/null
    chmod 755 "$RUN" 2>/dev/null
    [ -f "$LOG" ] && mv "$LOG" "$LOG.old" 2>/dev/null
    drv_files
    say "ev6kr.usbap start (pid $$), drivers for $PLATFORM: ${DRIVERS:-none}"
    debug_start_cleanup
    guard_check
    stale_cleanup
    guard_boot
    if _o=$(other_hotspot); then
        state "$_o 이(가) 설치되어 있어 꺼져 있음: 그것을 지우고 재부팅하세요"
    elif [ -f "$DATA/drivers.off" ]; then
        say "the drivers are off (the guard, $(cat "$DATA/drivers.off")): not loaded"
    else
        # the drivers first, so one is there when the dongle shows up
        for _d in $DRIVERS; do driver_ready "$_d"; done
    fi
    trap usbap_exit TERM INT HUP
    net_tune
    while :; do
        if _o=$(other_hotspot); then
            note "$_o is installed: this package stays off (remove it, then reboot)"
            state "$_o 이(가) 설치되어 있어 꺼져 있음: 그것을 지우고 재부팅하세요"
            [ -n "$AP_IF" ] && ap_stop "$_o is installed"
        else
            debug_logcat
            netsample_ctl
            tune_ctl
            usbap_pass
        fi
        guard_tick
        _n=$((_n + 1))
        [ -n "$USBAP_PASSES" ] && [ "$_n" -ge "$USBAP_PASSES" ] && break
        sleep "$INTERVAL"
    done
}
