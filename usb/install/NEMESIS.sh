#!/system/bin/sh
# EV6 KR wireless CarPlay USB installer, run by NEMESIS from the stick (type=execute: root, the stick
# as the working directory). Installs or updates, from packages/ on the stick:
#   ev6kr.usbap-<v>.zip                   the USB Wi-Fi hotspot with our own dongle drivers
#   hmgapi.wireless-carplay-kr-<v>.zip    the CarPlay mod (HMG-API) as a NEMESIS package
# and first takes off the hotspot it replaces: ev6kr.usbap.sync and usbwifi.hotspot (both NEMESIS
# packages; usbwifi.hotspot goes back from NEMESIS's Package Store), and the old HMG-API mod
# usb-hotspot-kr. Nothing changes when either package doesn't fit (NEMESIS older than 1.17: the
# hotspot package is descriptor 1.2), when HMG-API isn't installed, or when another wireless
# CarPlay package is installed (the owner removes that one first, in NEMESIS Manager).
#
# Writes CARPLAY-INSTALL-LOG.txt on the stick: the head unit's model line, what was found, and
# NEMESIS's and HMG-API's output. Nothing about the car or its owner (VIN, serials, phone, accounts,
# the hotspot's SSID or password). Restart the head unit afterwards.
# KitKat toolbox only: no cp, head, tail, sed, awk, cut; no heredocs (mksh needs a writable /tmp).
# (EV6KR_TEST_ROOT, EV6KR_TEST_PATH: the off-car test's fake root and stand-ins, tests/install-test.sh;
# unset on the unit)
R=${EV6KR_TEST_ROOT:-}
export PATH=${EV6KR_TEST_PATH:+$EV6KR_TEST_PATH:}/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin
NEM=$R/system/xbin/nemesis
HMGAPID=$R/system/bin/hmgapid
AP=ev6kr.usbap
MOD=wireless-carplay-kr
MP=hmgapi.$MOD
# other wireless CarPlay / Android Auto packages: the mod's NEMESIS package refuses them (mod.json
# "nemesis_conflicts"); named here so the owner hears which one before anything changes
OTHERS="hmgapi.wireless-carplay-aa wireless.projection projection.tbt enhanced.projection projection.carplay-aa projection.turn-by-turn projection.carplay-ultra carplay.session"
H=$(pwd)
LOG=$H/CARPLAY-INSTALL-LOG.txt

log() { echo "$1" >> "$LOG"; }
toast() {
    am broadcast -a com.hkmc.intent.action.TOAST -e com.hkmc.intent.extra.TOAST_MESSAGE "$1" \
        --ez com.hkmc.intent.extra.TOAST_POPUPSHOWING true >/dev/null 2>&1
    true
}
# fail <log line> <the head unit's words>
fail() {
    log "FAILED: $1"
    sync
    toast "무선 카플레이 설치: 실패 - $2 (USB의 CARPLAY-INSTALL-LOG.txt)"
    exit 1
}
# run <command...>: its output into the log, its exit status in RC
run() {
    log "> $*"
    "$@" >> "$LOG" 2>&1
    RC=$?
}
# installed <package id>: 0 when NEMESIS has it; IV = its package-version
installed() {
    IV=
    for d in $R/data/nemesis/apps/$1 $R/data/nemesis/packages/$1; do
        [ -f "$d/NEMESIS.data" ] || continue
        while IFS= read -r l; do
            case $l in package-version=*) IV=${l#package-version=}; IV=${IV#\"}; IV=${IV%%[!0-9.]*} ;; esac
        done < "$d/NEMESIS.data"
        return 0
    done
    return 1
}
# vnum <a.b.c>: one number to compare (each part below 1000); fails on anything else
vnum() {
    case $1 in ''|*[!0-9.]*|.*|*.|*..*) return 1 ;; esac
    _o=$IFS; IFS=.; set -- $1; IFS=$_o
    [ $# -le 3 ] || return 1
    echo $(( ${1:-0} * 1000000 + ${2:-0} * 1000 + ${3:-0} ))
}
# pick <package id>: Z, ZV, ZN = its zip on the stick (packages/<id>-<version>.zip, the newest)
pick() {
    Z=; ZV=; ZN=0
    for z in "$H"/packages/$1-[0-9]*.zip; do
        [ -f "$z" ] || continue
        _v=${z##*/$1-}; _v=${_v%.zip}
        _n=$(vnum "$_v") || fail "can't read the version in ${z##*/}" "USB의 설치 파일 이름이 잘못됨"
        [ "$_n" -gt "$ZN" ] && { Z=$z; ZV=$_v; ZN=$_n; }
    done
    [ -n "$Z" ] || fail "no packages/$1-<version>.zip on the stick" "USB에 설치 파일이 없음"
}
# compat <zip>: NEMESIS reads it and finds it fits this head unit
compat() {
    C=$("$NEM" compat "$1" 2>&1)
    RC=$?
    log "  compat ${1##*/}: $C"
    [ $RC = 0 ] || fail "NEMESIS can't read ${1##*/} (exit $RC): nothing changed" "NEMESIS가 설치 파일을 읽지 못함"
    case $C in *compat=incompatible*)
        fail "NEMESIS says ${1##*/} doesn't fit: most likely NEMESIS is older than 1.17 (descriptor 1.2): nothing changed" \
            "NEMESIS를 1.17.3 이상으로 올린 뒤 다시 꽂으세요" ;;
    esac
}
# put <package id> <zip> <version> <number>: install, or update when an older one is there
put() {
    if installed "$1"; then
        _in=$(vnum "$IV") || _in=0
        if [ "$_in" -ge "$4" ]; then
            log "$1 $IV is installed (the stick has $3): kept as it is"
            return 0
        fi
        log "$1 $IV is installed: updating to $3"
        run "$NEM" install --update "$2"
    else
        log "installing $1 $3"
        run "$NEM" install "$2"
        if [ $RC = 3 ]; then
            log "NEMESIS still lists $1: once more as an update"
            run "$NEM" install --update "$2"
        fi
    fi
    case $RC in
        0) ;;
        23) fail "NEMESIS: an installed package excludes $1 (above)" "다른 패키지가 남아 있어 설치되지 않음" ;;
        20) fail "NEMESIS: this head unit doesn't match $1 (above)" "이 차와 맞지 않는 설치 파일" ;;
        *) fail "NEMESIS didn't install $1 (exit $RC, above)" "NEMESIS가 설치하지 못함" ;;
    esac
    installed "$1" || fail "NEMESIS says done, but $1 isn't in its list" "설치가 확인되지 않음"
    log "installed: $1 $IV"
}
# off <package id>: uninstall it from NEMESIS when it's there
off() {
    installed "$1" || return 0
    log "$1 $IV is installed: uninstalling it"
    run "$NEM" uninstall "$1"
    [ $RC = 0 ] || fail "NEMESIS didn't uninstall $1 (exit $RC)" "$1 을(를) 지우지 못함"
}

log ""
log "== EV6 KR wireless CarPlay USB installer, $(date)"
P=$(getprop ro.build.product)
log "head unit: $P"
case $P in
    CVEV.KOR.*) ;;
    *) fail "not a Korean EV6 head unit: nothing changed" "국내형 EV6 헤드유닛이 아님" ;;
esac
[ -x "$NEM" ] || fail "no NEMESIS command at /system/xbin/nemesis" "NEMESIS가 없음"
installed nemesis && log "NEMESIS package: $IV"
[ -x "$HMGAPID" ] || fail "HMG-API isn't installed (no /system/bin/hmgapid): install HMG-API 1.1.0 first: nothing changed" "HMG-API를 먼저 설치하세요"
installed hmgapi && log "HMG-API package: $IV"
pick $AP; AZ=$Z; AV=$ZV; AN=$ZN
pick $MP; MZ=$Z; MV=$ZV; MN=$ZN
log "on the stick: $AP $AV, $MP $MV"
# before anything changes: both fit, and no other wireless CarPlay package is in the way
compat "$AZ"
compat "$MZ"
O=
for i in $OTHERS; do installed "$i" && O="$O $i"; done
[ -d "$R/data/hmgapi/mods/wireless-carplay-aa" ] && O="$O wireless-carplay-aa(HMG-API mod)"
[ -z "$O" ] || fail "another wireless CarPlay package is installed:$O: remove it in NEMESIS Manager (or the HMG-API app) first: nothing changed" \
    "다른 무선 카플레이 패키지($O )를 NEMESIS 관리자에서 먼저 지우세요"
toast "무선 카플레이 설치 중: 완료 메시지가 뜰 때까지 USB를 빼지 마세요"

# ---- 1. the hotspot it replaces
off ev6kr.usbap.sync
off usbwifi.hotspot
off hmgapi.usb-hotspot-kr
if [ -d "$R/data/hmgapi/mods/usb-hotspot-kr" ]; then
    log "HMG-API still has the old mod usb-hotspot-kr: removing it there"
    "$HMGAPID" ping >/dev/null 2>&1 || "$HMGAPID" daemon >/dev/null 2>&1
    run "$HMGAPID" engine remove usb-hotspot-kr
    [ $RC = 0 ] || fail "HMG-API didn't remove usb-hotspot-kr (exit $RC)" "이전 핫스팟 모드를 지우지 못함"
    run "$HMGAPID" engine apply
    [ $RC = 0 ] || log "note: HMG-API's apply ended with $RC (above); the mod is out of its list either way"
    [ -d "$R/data/hmgapi/mods/usb-hotspot-kr" ] && fail "the HMG-API mod usb-hotspot-kr is still there" "이전 핫스팟 모드가 남아 있음"
fi

# ---- 2. the packages: the hotspot first (the mod only needs it once CarPlay starts)
put $AP "$AZ" "$AV" "$AN"
put $MP "$MZ" "$MV" "$MN"

# ---- 3. HMG-API's map of this car: its hooks (the mod's) run once the map passed its check here
MAPOK=no
if [ -f "$R/data/hmgapi/state/map-check.json" ] && grep -q '"ok" *: *true' "$R/data/hmgapi/state/map-check.json"; then
    MAPOK=yes
fi
log "HMG-API map check on this car (state/map-check.json ok): $MAPOK"
log "done: restart the head unit (the hotspot's driver loads at boot)"
sync
if [ $MAPOK = yes ]; then
    toast "무선 카플레이 설치 완료 (핫스팟 $AV, 모드 $MV): 헤드유닛을 재시작하세요"
else
    log "the map isn't checked on this car yet: HMG-API app > Settings > Check the map on this car, then restart"
    toast "무선 카플레이 설치 완료: HMG-API 앱 설정의 'Check the map on this car'를 한 번 누른 뒤 헤드유닛을 재시작하세요"
fi
exit 0
