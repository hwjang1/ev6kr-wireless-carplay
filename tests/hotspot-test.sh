#!/bin/sh
# Off-car test of ev6kr.usbap's service (hotspot/scripts/usbap.sh, the NEMESIS hotspot package) and
# its Launch entry (hotspot/bin/status.sh): a fake /proc, /sys and softap.conf, stand-ins for insmod,
# ip, iptables, hostapd, dnsmasq, getprop and app_process (the JVM runs the real SoftApConf), two
# drivers (88x2bu for 0bda:b812, 8851bu for 0bda:b831).
#   tests/hotspot-test.sh            (MOCK_SH=mksh to run the scripts with mksh, as on the unit)
set -e
cd "$(dirname "$0")/.."
SH=${MOCK_SH:-sh}
W=$(mktemp -d)
cleanup() {
    for f in "$W"/proc/*/comm; do
        [ -f "$f" ] || continue
        p=${f%/comm}; p=${p##*/}
        kill "$p" 2>/dev/null || true
    done
    rm -rf "$W"
}
trap cleanup EXIT; [ -n "$KEEP" ] && trap "echo kept $W" EXIT
fails=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; fails=$((fails + 1)); }

M=$W/mod
mkdir -p "$M/svc" "$M/scripts" "$M/modules" "$M/bin" "$W/cls" "$W/bin" "$W/data" "$W/run" "$W/nemesis/apps" \
    "$W/proc/sys/kernel/random" "$W/proc/net" "$W/usbdev" "$W/sysmod" "$W/sysnet" "$W/drivers" "$W/sysctl" "$W/hmgapi/mods"
cp hotspot/svc/usbap.sh "$M/svc/"; cp hotspot/scripts/usbap.sh shared/rtwlan.sh "$M/scripts/"
javac --release 8 -Xlint:-options -d "$W/cls" apsync/java/ev6kr/cpw/SoftApConf.java
ARGS88='rtw_power_mgnt=0 rtw_ips_mode=0 rtw_enusbss=0 rtw_en_napi=0 rtw_en_gro=0 ifname=rtwlan%d if2name=rtwlan%d'
ARGS51='rtw_en_napi=0 rtw_en_gro=0 ifname=rtwlan%d rtw_country_code=KR'
echo fake-ko > "$M/modules/88x2bu_tcc803x.ko"
printf '0bda:b812\n0bda:b82c\n' > "$M/modules/88x2bu_tcc803x.ids"
echo 4E6C0461198FFCF4CE5EBDA > "$M/modules/88x2bu_tcc803x.srcversion"
echo "$ARGS88" > "$M/modules/88x2bu_tcc803x.args"
echo rtl88x2bu > "$M/modules/88x2bu_tcc803x.usb"
echo fake-ko > "$M/modules/8851bu_tcc803x.ko"
printf '0bda:b831\n0bda:b851\n' > "$M/modules/8851bu_tcc803x.ids"
echo 51BU0000000000000000000 > "$M/modules/8851bu_tcc803x.srcversion"
echo "$ARGS51" > "$M/modules/8851bu_tcc803x.args"
echo rtl8851bu > "$M/modules/8851bu_tcc803x.usb"
echo boot-1 > "$W/proc/sys/kernel/random/boot_id"
echo 'btime 1765400000' > "$W/proc/stat"
echo '30.12 50.00' > "$W/proc/uptime"
: > "$W/proc/modules"
printf '  sl  local_address rem_address   st\n   0: 00000000:14E9 00000000:0000 07\n' > "$W/proc/net/udp"
printf 'IP address       HW type     Flags       HW address            Mask     Device\n' > "$W/proc/net/arp"
echo 1000 > "$W/sysctl/netdev_max_backlog"; echo 300 > "$W/sysctl/netdev_budget"

PSK='p'"'"'a"s$s\ w`d!#&;x'
mksoftap() {   # mksoftap <ssid>: softap.conf in the stock format 3
    python3 -I - "$W/softap.conf" "$1" "$PSK" <<'EOF'
import struct, sys
def utf(s): b = s.encode('utf-8'); return struct.pack('>H', len(b)) + b
d = (struct.pack('>i', 3) + utf('AndroidAP') + utf(sys.argv[2]) + struct.pack('>i', 4) + utf('hotspotpw')
     + utf(sys.argv[3]) + struct.pack('>i', 149) + struct.pack('>i', 1) + b'\x00' + utf('dd0a0017f2') + struct.pack('>i', 2))
open(sys.argv[1], 'wb').write(d)
EOF
}
mksoftap Kia_aB3x

# stand-ins
cat > "$W/bin/getprop" <<'EOF'
#!/bin/sh
case "$1" in ro.board.platform) echo tcc803x ;; esac
EOF
cat > "$W/bin/app_process" <<EOF
#!/bin/sh
shift
exec java -cp "$W/cls" "\$@"
EOF
# the kernel taking a dongle on the bus (unless its start fails): the binding and rtwlan0
cat > "$W/bin/probe" <<EOF
#!/bin/sh
[ -d "$W/usbdev/1-1" ] && [ ! -f "$W/probe.fail" ] || exit 0
case "\$(cat "$W/usbdev/1-1/idProduct")" in b812) d=88x2bu ;; b831) d=8851bu ;; *) exit 0 ;; esac
grep -q "^\$d " "$W/proc/modules" || exit 0
mkdir -p "$W/sysnet/rtwlan0" "$W/drivers/rtl\$d/1-1:1.0"
echo 9 > "$W/sysnet/rtwlan0/ifindex"
EOF
cat > "$W/bin/insmod" <<EOF
#!/bin/sh
echo "insmod \$*" >> "$W/insmod.log"
[ -f "$W/insmod.fail" ] && { echo "insmod: init_module '\$1' failed (Exec format error)"; exit 1; }
d=\${1##*/}; d=\${d%_*}
echo "\$d 4015604 0 - Live 0x00000000 (O)" >> "$W/proc/modules"
mkdir -p "$W/sysmod/\$d" "$W/drivers/rtl\$d"
cat "$M/modules/\${d}_tcc803x.srcversion" > "$W/sysmod/\$d/srcversion"
case \$d in 88x2bu) echo v5.13.1-20-gbd7c7eb9d ;; *) echo v1.19.10 ;; esac > "$W/sysmod/\$d/version"
"$W/bin/probe"
EOF
printf '#!/bin/sh\necho "-P INPUT ACCEPT"\necho "-P OUTPUT ACCEPT"\n' > "$W/bin/iptables"
cat > "$W/bin/ip" <<EOF
#!/bin/sh
echo "ip \$*" >> "$W/ip.log"
case "\$*" in
    "rule show") printf '0:\tfrom all lookup local \n10000:\tfrom all fwmark 0x0/0xffff lookup 60 \n10500:\tfrom all oif rmnet0 lookup 61 \n32766:\tfrom all lookup main \n32767:\tfrom all lookup default \n' ;;
    "-4 addr show dev "*) echo "    inet 192.168.43.1/24 brd 192.168.43.255 scope global \$5" ;;
esac
EOF
cat > "$W/bin/hostapd" <<EOF
#!/bin/sh
echo "hostapd \$*" >> "$W/hostapd.starts"
cat "\$3" > "$W/hostapd.conf.seen"
[ -f "$W/hostapd.crash" ] && exit 1
mkdir -p "$W/proc/\$\$" && echo hostapd > "$W/proc/\$\$/comm"
exec /bin/sleep 300
EOF
cat > "$W/bin/dnsmasq" <<EOF
#!/bin/sh
echo "dnsmasq \$*" >> "$W/dnsmasq.args"
for a in "\$@"; do case "\$a" in --pid-file=*) echo \$\$ > "\${a#--pid-file=}" ;; esac; done
mkdir -p "$W/proc/\$\$" && echo dnsmasq > "$W/proc/\$\$/comm"
# (a background job's stdin is /dev/null unless given: hand it the pipe through fd 3)
exec 3<&0
cat <&3 > "$W/dnsmasq.stdin" &
exec /bin/sleep 300
EOF
cat > "$W/bin/sleepstub" <<EOF
#!/bin/sh
mkdir -p "$W/proc/\$\$" && echo sleep > "$W/proc/\$\$/comm"
exec /bin/sleep 300
EOF
# the service's own short waits: 0.3 s here (the background tuning loop sleeps for real)
cat > "$W/bin/sleep" <<'EOF'
#!/bin/sh
case "$1" in 0) exit 0 ;; 1|2) exec /bin/sleep 0.3 ;; esac
exec /bin/sleep "$1"
EOF
printf '#!/bin/sh\necho "logcat $*" >> "%s/logcat.log"\n' "$W" > "$W/bin/logcat"
printf '#!/bin/sh\necho "chown $*" >> "%s/chown.log"\n' "$W" > "$W/bin/chown"
printf '#!/bin/sh\nexit 0\n' > "$W/bin/log"
# the kernel log: a driver line, a USB serial-number line (left out of driver-start.log) and another line
printf '#!/bin/sh\necho "<4>[ 161.3] PHL: [MAC] [ERR]fwdl 1"\necho "<6>[ 160.1] usb 4-1: SerialNumber: RTW00"\necho "<6>[ 160.2] other"\n' > "$W/bin/dmesg"
chmod 755 "$W"/bin/*

# us <commands>: the service's functions in one shell, the unit's paths moved under $W
us() {
    env EV6KR_TEST_PATH="$W/bin:$PATH" MOD_DIR="$M" DATA="$W/data" RUN="$W/run" NEMESIS_DIR="$W/nemesis" \
        HMGAPI_MODS="$W/hmgapi/mods" SOFTAP="$W/softap.conf" PROC="$W/proc" USB_DEVICES="$W/usbdev" SYSMODULE="$W/sysmod" SYSNET="$W/sysnet" \
        USB_DRIVERS="$W/drivers" SYSCTL_CORE="$W/sysctl" HOSTAPD="$W/bin/hostapd" DNSMASQ="$W/bin/dnsmasq" \
        SLEEP_BIN="$W/bin/sleepstub" HOOK_DIR="$W/hook" INTERVAL=0 TUNE_EVERY=1 W="$W" \
        $SH -c '. "$MOD_DIR/scripts/usbap.sh"; drv_files; '"$1"
}
L=$W/data/usbap.log
dongle() { mkdir -p "$W/usbdev/1-1/1-1:1.0"; echo 0bda > "$W/usbdev/1-1/idVendor"; echo "${1:-b812}" > "$W/usbdev/1-1/idProduct"; "$W/bin/probe"; }
unplug() { rm -rf "$W/usbdev/1-1" "$W/drivers/rtl88x2bu/1-1:1.0" "$W/drivers/rtl8851bu/1-1:1.0" "$W/sysnet/rtwlan0"; }
nodrivers() { : > "$W/proc/modules"; rm -rf "$W/sysmod/88x2bu" "$W/sysmod/8851bu"; : > "$W/insmod.log"; }
rm -f "$W/data/usbap.debug"   # the debug logcat and sampler (off by default): their own test below

# usbwifi.hotspot installed: this package stays off (no driver, no hostapd), and says so in its state
mkdir -p "$W/nemesis/apps/usbwifi.hotspot"; dongle
us 'stale_cleanup; USBAP_PASSES=2 usbap_main'
[ ! -f "$W/insmod.log" ] && [ ! -f "$W/hostapd.starts" ] && grep -q "usbwifi.hotspot is installed: this package stays off" "$L" \
    && grep -q "usbwifi.hotspot 이(가) 설치되어 있어 꺼져 있음" "$W/data/state" \
    && ok "usbwifi.hotspot installed: stays off" || no "standoff: $(cat "$L")"
rm -rf "$W/nemesis/apps/usbwifi.hotspot"
# the old HMG-API mod usb-hotspot-kr: the same
mkdir -p "$W/hmgapi/mods/usb-hotspot-kr"; : > "$L"
us 'USBAP_PASSES=1 usbap_main'
[ ! -f "$W/insmod.log" ] && grep -q "the HMG-API mod usb-hotspot-kr is installed: this package stays off" "$L" \
    && ok "the old HMG-API hotspot mod installed: stays off" || no "standoff (mod): $(cat "$L")"
rm -rf "$W/hmgapi/mods/usb-hotspot-kr" "$W/data/boots"

# no dongle: waits, loads nothing
unplug
us 'usbap_pass; usbap_pass'
[ ! -f "$W/insmod.log" ] && grep -q "waiting for a USB Wi-Fi dongle" "$L" && ok "no dongle: waits, no driver" || no "no dongle"

# the service at boot, no dongle yet: both drivers go in first (one takes the dongle as it appears);
# HMG-API's boot guard tripped is logged
mkdir -p "$W/hook"; echo 3 > "$W/hook/starts"
us 'USBAP_PASSES=1 usbap_main'
grep -q "^insmod $M/modules/88x2bu_tcc803x.ko $ARGS88$" "$W/insmod.log" && grep -q "^insmod $M/modules/8851bu_tcc803x.ko $ARGS51$" "$W/insmod.log" \
    && [ ! -f "$W/hostapd.starts" ] && grep -q "HMG-API's boot guard has its hooks off (hook/starts=3" "$L" \
    && grep -q "동글 기다리는 중 (드라이버: 8851bu 88x2bu)" "$W/data/state" \
    && ok "service start: both drivers loaded (each with its own parameters) before the dongle; boot guard reported" || no "early drivers: $(cat "$W/insmod.log" 2>/dev/null) / $(cat "$L")"
set -- $(cat "$W/data/boots")
[ "$1" = boot-1 ] && [ "$2" = 1765400000 ] && [ "$3" = 30 ] && [ "$5" = - ] && ok "guard: this boot recorded at the load (boot id, boot time, uptime)" || no "boots: $(cat "$W/data/boots")"
# HMG-API 1.1.0's guard: 3 starts in this kernel boot (hook/boot) -> off; 4 in a row over other boots -> counted only
echo 1 > "$W/hook/starts"; echo "boot-1 3" > "$W/hook/boot"; : > "$L"
us 'guard_check'
grep -q "has its hooks off (hook/starts=1, this boot 3" "$L" && ok "HMG-API 1.1.0 guard: 3 starts in this boot reported as off" || no "guard 1.1.0: $(cat "$L")"
echo 4 > "$W/hook/starts"; echo "boot-0 1" > "$W/hook/boot"; : > "$L"
us 'guard_check'
grep -q "counts 4 quick starts in a row (hooks off at 6" "$L" && ! grep -q "hooks off (" "$L" && ok "HMG-API 1.1.0 guard: 4 in a row over earlier boots, not off yet" || no "guard 1.1.0 (4): $(cat "$L")"
rm -f "$W/hook/boot"
echo 0 > "$W/hook/starts"
# the dongle's start fails (driver loaded, interface never taken): bound again once, then a replug asked
: > "$W/probe.fail"; dongle; : > "$L"
us 'i=0; while [ $i -lt 8 ]; do usbap_pass; i=$((i + 1)); done'
[ "$(cat "$W/drivers/rtl88x2bu/bind" 2>/dev/null)" = "1-1:1.0" ] && grep -q "asked it to try again" "$L" && grep -q "unplug it and plug it back in" "$L" \
    && [ ! -f "$W/hostapd.starts" ] && ok "dongle start failed: bind tried once, then a replug asked" || no "probe failure: $(cat "$L")"
grep -q "PHL: \[MAC\] \[ERR\]fwdl 1" "$W/data/driver-start.log" && ! grep -q -i -E "serialnumber|other" "$W/data/driver-start.log" \
    && grep -q "PHL: \[MAC\]" "$W/data/driver-retry.log" && grep -q "lines are in driver-start.log" "$L" \
    && ok "dongle start failed: the driver's kernel log lines kept (no serial-number line)" || no "driver lines: $(cat "$W/data/driver-start.log" 2>/dev/null)"
rm -f "$W/probe.fail" "$W/drivers/rtl88x2bu/bind"; unplug; nodrivers

# a dongle: the driver with the daemon's parameters, then the hotspot on the stock CarPlay settings,
# the phone's A-MPDU refused before hostapd starts
mkdir -p "$W/proc/net/rtl88x2bu/rtwlan0"; printf 'accept: 1(auto)\nsize: 64(auto)\n' > "$W/proc/net/rtl88x2bu/rtwlan0/rx_ampdu"
dongle; : > "$L"
us 'usbap_pass'
grep -q "^insmod $M/modules/88x2bu_tcc803x.ko $ARGS88$" "$W/insmod.log" && ! grep -q 8851bu "$W/insmod.log" \
    && grep -q "driver loaded: 88x2bu v5.13.1" "$L" && ok "dongle 0bda:b812: its driver (88x2bu) loaded with power saving and NAPI/GRO off, rtwlan names" || no "insmod: $(cat "$W/insmod.log")"
C=$W/hostapd.conf.seen
if grep -qx 'interface=rtwlan0' "$C" && grep -qx 'ssid=Kia_aB3x' "$C" && grep -qx 'channel=149' "$C" && grep -qx 'hw_mode=a' "$C" \
    && grep -qx 'driver=nl80211' "$C" && grep -qx 'wpa=2' "$C" && grep -qx 'rsn_pairwise=CCMP' "$C" && grep -qx 'ieee80211n=1' "$C" \
    && [ "$(grep '^wpa_passphrase=' "$C")" = "wpa_passphrase=$PSK" ] && grep -qx 'country_code=KR' "$C"; then
    ok "hostapd: stock CarPlay SSID and passphrase (symbols kept as they are), 5 GHz channel 149, country KR"
else
    no "hostapd.conf: $(cat "$C")"
fi
[ "$(ls -l "$W/run/hostapd.conf" | cut -c1-10)" = "-rw-------" ] && [ "$(ls -ld "$W/run" | cut -c1-10)" = "drwxr-xr-x" ] \
    && [ "$(ls -l "$W/run/hostapd.pid" | cut -c1-10)" = "-rw-r--r--" ] && [ "$(cat "$W/run/iface")" = rtwlan0 ] \
    && ok "files: passphrase readable by its owner only; hostapd.pid and the interface readable (the CarPlay mod looks)" || no "file modes: $(ls -l "$W/run")"
grep -q "^chown 1010:1010 $W/run/hostapd.conf$" "$W/chown.log" && grep -q "^chown 1010:1010 $W/run/ctrl $W/run/entropy.bin$" "$W/chown.log" \
    && [ "$(ls -l "$W/run/entropy.bin" | cut -c1-10)" = "-rw-------" ] && [ "$(ls -ld "$W/run/ctrl" | cut -c1-10)" = "drwxrwx---" ] \
    && ok "hostapd's settings, entropy file and control folder given to its wifi user (1010)" || no "hostapd ownership: $(cat "$W/chown.log" 2>/dev/null)"
grep -q "^ip addr add 192.168.43.1/24 broadcast 192.168.43.255 dev rtwlan0$" "$W/ip.log" \
    && grep -q "^ip route replace 192.168.43.0/24 dev rtwlan0 table 60$" "$W/ip.log" && grep -q "^ip route replace 192.168.43.0/24 dev rtwlan0 table 61$" "$W/ip.log" \
    && ! grep -q -E "table (local|main|default)" "$W/ip.log" && ok "address 192.168.43.1/24, the subnet in the policy routing tables (60, 61)" || no "ip: $(cat "$W/ip.log")"
D=$W/dnsmasq.args
grep -q -- '--interface=rtwlan0' "$D" && grep -q -- '--port=0' "$D" && grep -q -- '--dhcp-range=192.168.43.10,192.168.43.100,12h' "$D" \
    && grep -q -- '--dhcp-option=3 --dhcp-option=6 ' "$D" && [ "$(cat "$W/dnsmasq.stdin")" = "update_ifaces:rtwlan0" ] \
    && [ "$(od -c "$W/dnsmasq.stdin" | grep -c '\\n')" = 0 ] && ok "dnsmasq: DHCP only on rtwlan0, no gateway or DNS; interfaces on stdin, no newline" \
    || no "dnsmasq: $(cat "$D") / $(od -c "$W/dnsmasq.stdin")"
grep -q "hotspot on rtwlan0 (88x2bu, 0bda:b812): SSID Kia_aB3x, channel 149" "$L" && grep -q "^-P INPUT ACCEPT" "$L" \
    && ok "log: hotspot up, the firewall's policies noted" || no "log: $(cat "$L")"
grep -q "핫스팟 시작: rtwlan0, 채널 149, 동글 0bda:b812 (88x2bu)" "$W/data/state" && ok "state: hotspot started" || no "state: $(cat "$W/data/state")"
[ "$(cat "$W/proc/net/rtl88x2bu/rtwlan0/rx_ampdu")" = 0 ] && grep -q "A-MPDU from the phone refused" "$L" && ok "A-MPDU refused before hostapd" || no "rx_ampdu: $(cat "$W/proc/net/rtl88x2bu/rtwlan0/rx_ampdu")"

# the service again in the same boot (HMG-API restarted it): the old daemons go, one new start, then healthy
HP=$(cat "$W/run/hostapd.pid"); : > "$W/hostapd.starts"
us 'stale_cleanup; usbap_pass; usbap_pass'
! kill -0 "$HP" 2>/dev/null && [ "$(grep -c . "$W/hostapd.starts")" = 1 ] && grep -q "service restarted" "$L" \
    && ok "service restart: old hostapd stopped, started once, then left alone" || no "restart: $(cat "$W/hostapd.starts")"
grep -q "핫스팟 켜짐: rtwlan0, 채널 149, 동글 0bda:b812 (88x2bu), 접속 0대" "$W/data/state" && ok "state: hotspot on (a pass that found it running)" || no "state: $(cat "$W/data/state")"

# a reboot: the pid files name other processes now, nothing is killed
sleep 60 & OTHER=$!
echo "$OTHER" > "$W/run/hostapd.pid"; mkdir -p "$W/proc/$OTHER"; echo hostapd > "$W/proc/$OTHER/comm"
echo boot-2 > "$W/proc/sys/kernel/random/boot_id"
us 'stale_cleanup'
kill -0 "$OTHER" 2>/dev/null && [ ! -f "$W/run/hostapd.pid" ] && ok "after a reboot: old pid files dropped, nobody killed" || no "stale pids"
kill "$OTHER" 2>/dev/null || true; rm -rf "$W/proc/$OTHER"

# hostapd exits: started again on the next pass
: > "$W/hostapd.starts"; : > "$W/hostapd.crash"
us 'usbap_pass; rm -f "$W/hostapd.crash"; usbap_pass'
[ "$(grep -c . "$W/hostapd.starts")" = 2 ] && grep -q "hostapd or dnsmasq stopped" "$L" && ok "hostapd gone: started again" || no "crash restart: $(cat "$W/hostapd.starts")"

# the stock settings change (new SSID) while it runs, then a tuned channel: restarted with them
cp "$W/softap.conf" "$W/softap1.conf"; mksoftap Kia_zZ9q; cp "$W/softap.conf" "$W/softap2.conf"; cp "$W/softap1.conf" "$W/softap.conf"
: > "$W/hostapd.starts"
us 'usbap_pass; cp "$W/softap2.conf" "$SOFTAP"; usbap_pass; cp "$W/hostapd.conf.seen" "$W/conf.after-ssid"; echo channel=36 > "$DATA/usbap.tune"; usbap_pass'
[ "$(grep -c . "$W/hostapd.starts")" = 3 ] && grep -qx 'ssid=Kia_zZ9q' "$W/conf.after-ssid" && grep -qx 'channel=149' "$W/conf.after-ssid" \
    && grep -qx 'ssid=Kia_zZ9q' "$C" && grep -qx 'channel=36' "$C" && grep -qx 'hw_mode=a' "$C" && grep -q "interface or settings changed" "$L" \
    && ok "new stock SSID, then tune file channel 36: hostapd restarted with each" || no "settings change: $(cat "$W/hostapd.starts") / $(cat "$C")"
rm -f "$W/data/usbap.tune"; cp "$W/softap1.conf" "$W/softap.conf"

# dongle pulled: hostapd and dnsmasq stopped
us 'usbap_pass; HP=$(cat "$RUN/hostapd.pid"); DP=$(cat "$RUN/dhcp/dnsmasq.pid"); echo "$HP $DP" > "$W/pids"; rm -rf "$W/usbdev/1-1"; usbap_pass'
set -- $(cat "$W/pids")
! kill -0 "$1" 2>/dev/null && ! kill -0 "$2" 2>/dev/null && [ ! -f "$W/run/hostapd.pid" ] && [ ! -f "$W/run/iface" ] \
    && grep -q "hotspot off on rtwlan0 (dongle gone)" "$L" && ok "dongle pulled: hostapd and dnsmasq stopped" || no "unplug: $(cat "$L")"
dongle

# another 88x2bu driver in the kernel (usbwifi.hotspot's): not replaced, reboot asked
echo OTHERSRCVERSION > "$W/sysmod/88x2bu/srcversion"; : > "$W/insmod.log"; : > "$W/hostapd.starts"
us 'usbap_pass'
[ ! -s "$W/insmod.log" ] && [ ! -s "$W/hostapd.starts" ] && grep -q "another 88x2bu driver is loaded" "$L" && ok "someone else's 88x2bu loaded: left alone, reboot asked" || no "foreign driver"

# the driver doesn't load: once per boot
nodrivers; : > "$W/insmod.fail"
us 'usbap_pass; usbap_pass'
[ "$(grep -c '^insmod' "$W/insmod.log")" = 1 ] && grep -q "the 88x2bu driver didn't load: insmod: init_module" "$L" && grep -q "not tried again before a reboot" "$L" \
    && ok "driver doesn't load: tried once per boot" || no "insmod failure: $(cat "$W/insmod.log")"
rm -f "$W/insmod.fail" "$W/run/insmod.failed"

# an RTL8831BU dongle (ipTIME AX900UA/AX900MINI, 0bda:b831): the 8851bu driver, its own parameters
unplug; nodrivers; rm -f "$W/run/insmod.failed"; : > "$W/hostapd.starts"
dongle b831; : > "$L"
us 'usbap_pass'
grep -q "^insmod $M/modules/8851bu_tcc803x.ko $ARGS51$" "$W/insmod.log" && ! grep -q 88x2bu "$W/insmod.log" \
    && [ -d "$W/drivers/rtl8851bu/1-1:1.0" ] && grep -q "hotspot on rtwlan0 (8851bu, 0bda:b831)" "$L" \
    && ok "dongle 0bda:b831: the 8851bu driver, hotspot up" || no "8851bu: $(cat "$W/insmod.log") / $(cat "$L")"
us 'ap_stop test'; unplug; nodrivers

# the guard: two boots in a row that ended within 3 minutes of the driver load, each followed at once
# by the next boot -> the drivers stay off; the Launch entry turns them back on
: > "$W/hostapd.starts"
printf 'boot-a 1765399000 4 40 -\nboot-b 1765399050 4 50 -\n' > "$W/data/boots"
echo 'btime 1765399110' > "$W/proc/stat"; echo boot-3 > "$W/proc/sys/kernel/random/boot_id"; : > "$L"
dongle
us 'stale_cleanup; USBAP_PASSES=2 usbap_main'
[ -f "$W/data/drivers.off" ] && [ ! -s "$W/insmod.log" ] && [ ! -s "$W/hostapd.starts" ] && grep -q "GUARD: the head unit restarted 2 times in a row" "$L" \
    && grep -q "드라이버 꺼짐(빠른 재시작이 이어져 자동으로 끔)" "$W/data/state" \
    && ok "guard: two quick restarts after a driver load -> drivers off, nothing loaded" || no "guard: $(cat "$L") / $(cat "$W/insmod.log")"
O=$(EV6KR_TEST_ROOT="$W/root" $SH hotspot/bin/status.sh 2>&1 || true)
mkdir -p "$W/root/data/local"; ln -s "$W/data" "$W/root/data/local/ev6kr_usbap"
O=$(EV6KR_TEST_ROOT="$W/root" $SH hotspot/bin/status.sh)
O2=$(EV6KR_TEST_ROOT="$W/root" $SH hotspot/bin/status.sh)
case "$O" in *"다시 켰습니다"*) [ ! -f "$W/data/drivers.off" ] && case "$O2" in "USB 핫스팟: "*) true ;; *) false ;; esac ;; *) false ;; esac \
    && ok "Launch entry: turns the drivers back on, then shows the state" || no "status.sh: $O / $O2"
# a slow restart (the car off for a while) or a boot that lasted: no trip
printf 'boot-a 1765399000 4 40 -\nboot-b 1765399050 4 50 -\n' > "$W/data/boots"
echo 'btime 1765409000' > "$W/proc/stat"; echo boot-4 > "$W/proc/sys/kernel/random/boot_id"; : > "$L"; nodrivers
us 'USBAP_PASSES=1 usbap_main'
[ ! -f "$W/data/drivers.off" ] && grep -q "^insmod" "$W/insmod.log" && ok "guard: the car off for hours before this boot: no trip" || no "guard (slow): $(cat "$L")"
printf 'boot-a 1765399000 4 400 ok\nboot-b 1765399450 4 50 -\n' > "$W/data/boots"
echo 'btime 1765399510' > "$W/proc/stat"; echo boot-5 > "$W/proc/sys/kernel/random/boot_id"; nodrivers
us 'USBAP_PASSES=1 usbap_main'
[ ! -f "$W/data/drivers.off" ] && ok "guard: one quick restart after a boot that lasted: no trip" || no "guard (one): $(cat "$W/data/boots")"
printf 'boot-a 1765399000 4 40 -\nboot-b 1765399050 4 50 -\n' > "$W/data/boots"
echo 'btime 100' > "$W/proc/stat"; echo boot-6 > "$W/proc/sys/kernel/random/boot_id"; nodrivers
us 'USBAP_PASSES=1 usbap_main'
[ ! -f "$W/data/drivers.off" ] && ok "guard: the clock not set yet at boot (a negative gap): no trip" || no "guard (clock): $(cat "$W/data/boots")"
[ "$(grep -c . "$W/data/boots")" -le 5 ] && ok "guard: the record keeps 5 boots at most" || no "boots: $(cat "$W/data/boots")"
# a boot that lasts past 3 minutes after the load is marked ok
rm -f "$W/data/boots"; echo boot-7 > "$W/proc/sys/kernel/random/boot_id"; echo 'btime 1765500000' > "$W/proc/stat"; nodrivers
us 'guard_boot; driver_ready 88x2bu; echo "250.00 1.00" > "$PROC/uptime"; guard_tick'
set -- $(cat "$W/data/boots")
[ "$1" = boot-7 ] && [ "$4" = 250 ] && [ "$5" = ok ] && ok "guard: a boot past 3 minutes after the load is marked ok" || no "guard tick: $(cat "$W/data/boots")"
echo '30.12 50.00' > "$W/proc/uptime"; rm -f "$W/data/boots"
us 'ap_stop "the guard runs are over"'   # (USBAP_PASSES runs leave their hotspot up)
unplug; nodrivers; dongle

# the whole service: extras on, stopped by NEMESIS (TERM) -> everything off
: > "$W/data/usbap.debug"; : > "$W/logcat.log"
env EV6KR_TEST_PATH="$W/bin:$PATH" DATA="$W/data" RUN="$W/run" NEMESIS_DIR="$W/nemesis" HMGAPI_MODS="$W/hmgapi/mods" \
    SOFTAP="$W/softap.conf" PROC="$W/proc" USB_DEVICES="$W/usbdev" SYSMODULE="$W/sysmod" SYSNET="$W/sysnet" \
    USB_DRIVERS="$W/drivers" SYSCTL_CORE="$W/sysctl" HOSTAPD="$W/bin/hostapd" DNSMASQ="$W/bin/dnsmasq" \
    SLEEP_BIN="$W/bin/sleepstub" INTERVAL=1 TUNE_EVERY=1 NETSAMPLE_EVERY=1 $SH "$M/svc/usbap.sh" &
SVC=$!
i=0; while [ $i -lt 40 ] && [ ! -f "$W/run/iface" ]; do /bin/sleep 0.25; i=$((i + 1)); done
HP=$(cat "$W/run/hostapd.pid" 2>/dev/null)
B=$(cat "$W/sysctl/netdev_max_backlog")
kill -TERM "$SVC"; wait "$SVC" 2>/dev/null || true
[ "$B" = 5000 ] && [ -s "$W/logcat.log" ] && ok "service: receive backlog raised, debug logcat on" || no "extras: backlog $B, logcat $(cat "$W/logcat.log")"
[ -n "$HP" ] && ! kill -0 "$HP" 2>/dev/null && [ ! -f "$W/run/iface" ] && [ "$(cat "$W/sysctl/netdev_max_backlog")" = 1000 ] \
    && grep -q "ev6kr.usbap stop" "$L" && ok "service stopped (TERM): hotspot off, backlog back" || no "stop: $(cat "$L")"

echo "$fails failed"
[ $fails = 0 ]
