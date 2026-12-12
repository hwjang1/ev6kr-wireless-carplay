#!/bin/sh
# Off-car test of the USB installer stick (usb/install/NEMESIS.sh) and ev6kr.usbap's preinstall
# (hotspot/scripts/preinstall.sh), on a fake root with stand-ins for the unit's commands:
#   nemesis   compat, install [--update], uninstall: the id and version from the zip's NEMESIS.data,
#             depends="!..." (exit 23), a package another one depends on can't go (exit 24), exit 3
#             for an install over an installed id, the zip's own preinstall run in a staging folder,
#             descriptor 1.2 incompatible on an old NEMESIS
#   hmgapid   ping, engine remove <mod>, engine apply
#   getprop, am
#   tests/install-test.sh       (STICK_SH=mksh to run the stick with mksh, as on the unit)
set -e
cd "$(dirname "$0")/.."
TOP=$PWD
T=$(mktemp -d "${TMPDIR:-/tmp}/ev6kr-install-test.XXXXXX")
T=$(cd "$T" && pwd)
trap 'rm -rf "$T"' EXIT
BIN=$T/bin
mkdir -p "$BIN"
FAILS=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; FAILS=$((FAILS + 1)); }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; echo "     want: $2"; echo "     got:  $3"; fi; }
has() { case $3 in *"$2"*) ok "$1" ;; *) bad "$1"; echo "     wanted in it: $2"; echo "$3" | sed 's/^/     | /' ;; esac; }
hasnt() { case $3 in *"$2"*) bad "$1"; echo "     not wanted: $2" ;; *) ok "$1" ;; esac; }

cat > "$BIN/nemesis.py" <<'PY'
import fnmatch, os, shutil, subprocess, sys, zipfile
r = os.environ["EV6KR_TEST_ROOT"]
apps = r + "/data/nemesis/apps"
args = sys.argv[1:]
open(r + "/calls.log", "a").write("nemesis " + " ".join(a.replace(r, "").split("/")[-1] if "/" in a else a for a in args) + "\n")
def meta_text(t):
    m = {}
    for l in t.splitlines():
        if "=" in l and not l.startswith("["):
            k, v = l.split("=", 1)
            m.setdefault(k, v.strip('"'))
    return m
def meta(z):
    return meta_text(zipfile.ZipFile(z).read("NEMESIS.data").decode())
def deps(m):
    return [d.strip() for d in m.get("depends", "").split(",") if d.strip()]
if os.path.exists(r + "/nemesis.fail." + args[0]):
    print("simulated failure"); sys.exit(5)
if args[0] == "compat":
    m = meta(args[1])
    prod = open(r + "/product").read().strip()
    ok = any(fnmatch.fnmatch(prod, g.strip()) for g in m["os"].split(","))
    if os.path.exists(r + "/nemesis.old") and m.get("version") == "1.2":   # NEMESIS before 1.17 reads up to 1.1
        ok = False
    print("compat=" + ("full" if ok else "incompatible")); sys.exit(0)
if args[0] == "uninstall":
    i = args[1]
    if not os.path.isdir(apps + "/" + i):
        print("not installed: " + i); sys.exit(1)
    for o in os.listdir(apps):
        if o != i and i in [d.split("@")[0] for d in deps(meta_text(open(apps + "/" + o + "/NEMESIS.data").read()))]:
            print("needed by " + o); sys.exit(24)
    if os.path.exists(r + "/nemesis.refuse." + i):
        print("preuninstall failed"); sys.exit(6)
    shutil.rmtree(apps + "/" + i)
    print("uninstalled " + i); sys.exit(0)
if args[0] == "install":
    upd = "--update" in args
    z = args[-1]
    m = meta(z)
    i = m["id"]
    for d in deps(m):
        if d.startswith("!") and os.path.isdir(apps + "/" + d[1:].split("@")[0]):
            print("conflict " + d[1:]); sys.exit(23)
    if os.path.isdir(apps + "/" + i) and not upd:
        print("already installed: pass --update"); sys.exit(3)
    st = r + "/data/local/tmp/nemesis/stage/" + i
    shutil.rmtree(st, ignore_errors=True); os.makedirs(st)
    zipfile.ZipFile(z).extractall(st)
    if m.get("preinstall"):
        p = subprocess.run(["sh", m["preinstall"]], cwd=st)
        if p.returncode != 0:
            print("preinstall failed"); sys.exit(6)
    if os.path.isdir(apps + "/" + i):
        shutil.rmtree(apps + "/" + i)
    shutil.copytree(st, apps + "/" + i)
    shutil.rmtree(st)
    print("installed " + i); sys.exit(0)
print("not in this test"); sys.exit(2)
PY
cat > "$BIN/hmgapid.py" <<'PY'
import os, shutil, sys
r = os.environ["EV6KR_TEST_ROOT"]
a = sys.argv[1:]
open(r + "/calls.log", "a").write("hmgapid " + " ".join(a) + "\n")
if a == ["ping"]: print("ok"); sys.exit(0)
if a[:2] == ["engine", "remove"]:
    if os.path.exists(r + "/hmgapid.refuse"): print("refused"); sys.exit(1)
    shutil.rmtree(r + "/data/hmgapi/mods/" + a[2]); sys.exit(0)
if a[:2] == ["engine", "apply"]: print("applied"); sys.exit(0)
sys.exit(2)
PY
cat > "$BIN/getprop" <<'SH'
#!/bin/sh
[ "$1" = ro.build.product ] && cat "$EV6KR_TEST_ROOT/product"
exit 0
SH
cat > "$BIN/am" <<'SH'
#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = com.hkmc.intent.extra.TOAST_MESSAGE ] && echo "$2" >> "$EV6KR_TEST_ROOT/toasts.log"; shift; done
exit 0
SH
chmod +x "$BIN"/*

# appzip <version> <out>: ev6kr.usbap as tools/build.sh makes it (no drivers: the stick doesn't look)
appzip() {
    p=$T/ap-$1
    rm -rf "$p" && mkdir -p "$p/scripts"
    sed "s/@VERSION@/$1/g" "$TOP/hotspot/NEMESIS.data.in" > "$p/NEMESIS.data"
    cat "$TOP/hotspot/scripts/preinstall.sh" > "$p/scripts/preinstall.sh"
    rm -f "$2"; (cd "$p" && zip -q -r "$2" .)
}
# modzip <version> <out>: the mod's NEMESIS package as HMG-API's mknemesismod.sh makes it (its descriptor)
modzip() {
    p=$T/mod-$1
    rm -rf "$p" && mkdir -p "$p/mod"
    d=$(python3 -I -c 'import json,sys; print(",".join(["hmgapi@>=1.0"] + ["!" + i for i in json.load(open(sys.argv[1]))["nemesis_conflicts"]]))' "$TOP/mod/mod.json")
    printf '[nemesis]\nversion=1.1\nid=hmgapi.wireless-carplay-kr\ntype=application\npackage-version=%s\nos="CVEV.KOR.*,CVEV.KOR.*.260902"\nmodels="any"\ndepends="%s"\n' "$1" "$d" > "$p/NEMESIS.data"
    echo zip > "$p/mod/package.zip"
    rm -f "$2"; (cd "$p" && zip -q -r "$2" .)
}
# pkg <id> <version> [depends]: an installed NEMESIS package
pkg() {
    mkdir -p "$R/data/nemesis/apps/$1"
    printf '[nemesis]\nid=%s\npackage-version=%s\ndepends="%s"\n' "$1" "$2" "${3:-}" > "$R/data/nemesis/apps/$1/NEMESIS.data"
}
# unit [usbwifi|none]: the car with HMG-API and NEMESIS; usbwifi: usbwifi.hotspot + the sync package
unit() {
    R=$T/unit
    rm -rf "$R" "$T/stick"
    mkdir -p "$R/system/xbin" "$R/system/bin" "$R/data/nemesis/apps" "$R/data/hmgapi/mods" "$R/data/hmgapi/state" "$T/stick/packages"
    echo CVEV.KOR.0000.V039.001.260902 > "$R/product"
    printf '#!/bin/sh\nexec python3 -I %s "$@"\n' "$BIN/nemesis.py" > "$R/system/xbin/nemesis"
    printf '#!/bin/sh\nexec python3 -I %s "$@"\n' "$BIN/hmgapid.py" > "$R/system/bin/hmgapid"
    chmod +x "$R/system/xbin/nemesis" "$R/system/bin/hmgapid"
    : > "$R/calls.log"; : > "$R/toasts.log"
    pkg nemesis 1.17.3
    pkg hmgapi 1.1.0
    case ${1:-usbwifi} in
        usbwifi) pkg usbwifi.hotspot 1.4.0; pkg ev6kr.usbap.sync 0.2.0 usbwifi.hotspot ;;
    esac
    cat "$TOP/usb/install/NEMESIS.sh" > "$T/stick/NEMESIS.sh"
    appzip "${2:-0.1.0}" "$T/stick/packages/ev6kr.usbap-${2:-0.1.0}.zip"
    modzip "${3:-0.3.0}" "$T/stick/packages/hmgapi.wireless-carplay-kr-${3:-0.3.0}.zip"
}
stick() {
    set +e
    (cd "$T/stick" && EV6KR_TEST_ROOT=$R EV6KR_TEST_PATH=$BIN:$PATH ${STICK_SH:-sh} NEMESIS.sh)
    RC=$?
    set -e
}
log() { cat "$T/stick/CARPLAY-INSTALL-LOG.txt"; }
calls() { cat "$R/calls.log"; }
toasts() { cat "$R/toasts.log"; }
there() { [ -d "$R/data/nemesis/apps/$1" ] && echo yes || echo no; }
ver() { sed -n 's/^package-version=//p' "$R/data/nemesis/apps/$1/NEMESIS.data" 2>/dev/null; }

echo "-- from usbwifi.hotspot + ev6kr.usbap.sync, map not checked"
unit usbwifi
stick
check "exit 0" 0 "$RC"
check "sync package gone" no "$(there ev6kr.usbap.sync)"
check "usbwifi.hotspot gone" no "$(there usbwifi.hotspot)"
check "ev6kr.usbap in" 0.1.0 "$(ver ev6kr.usbap)"
check "mod package in" 0.3.0 "$(ver hmgapi.wireless-carplay-kr)"
check "order: compat both, sync off, usbwifi off, hotspot in, mod in" "nemesis compat ev6kr.usbap-0.1.0.zip
nemesis compat hmgapi.wireless-carplay-kr-0.3.0.zip
nemesis uninstall ev6kr.usbap.sync
nemesis uninstall usbwifi.hotspot
nemesis install ev6kr.usbap-0.1.0.zip
nemesis install hmgapi.wireless-carplay-kr-0.3.0.zip" "$(calls)"
has "log: model line" "head unit: CVEV.KOR.0000.V039.001.260902" "$(log)"
has "log: versions" "NEMESIS package: 1.17.3" "$(log)"
has "log: map not checked" "map check on this car (state/map-check.json ok): no" "$(log)"
has "toast: map step" "Check the map on this car" "$(toasts)"

echo "-- the same stick again: both kept, nothing changes"
: > "$R/calls.log"; : > "$R/toasts.log"
echo '{"folder":"kia/ev6/kor/260902","ok":true,"points":120}' > "$R/data/hmgapi/state/map-check.json"
stick
check "exit 0" 0 "$RC"
has "kept ev6kr.usbap" "ev6kr.usbap 0.1.0 is installed (the stick has 0.1.0): kept as it is" "$(log)"
hasnt "no install" "nemesis install" "$(calls)"
hasnt "no uninstall" "nemesis uninstall" "$(calls)"
has "toast: restart" "헤드유닛을 재시작하세요" "$(toasts)"
hasnt "toast: no map step" "Check the map" "$(toasts)"

echo "-- newer packages: updates"
: > "$R/calls.log"
rm "$T/stick/packages"/*.zip
appzip 0.1.1 "$T/stick/packages/ev6kr.usbap-0.1.1.zip"
modzip 0.3.1 "$T/stick/packages/hmgapi.wireless-carplay-kr-0.3.1.zip"
stick
check "exit 0" 0 "$RC"
has "update hotspot" "nemesis install --update ev6kr.usbap-0.1.1.zip" "$(calls)"
has "update mod" "nemesis install --update hmgapi.wireless-carplay-kr-0.3.1.zip" "$(calls)"
check "new hotspot" 0.1.1 "$(ver ev6kr.usbap)"

echo "-- the newest of two zips on the stick"
unit none
appzip 0.0.9 "$T/stick/packages/ev6kr.usbap-0.0.9.zip"
stick
check "exit 0" 0 "$RC"
check "0.1.0 in, not 0.0.9" 0.1.0 "$(ver ev6kr.usbap)"

echo "-- another wireless CarPlay package: nothing changes"
unit usbwifi
pkg wireless.projection 2.0.0
stick
check "exit 1" 1 "$RC"
has "log: which one" "another wireless CarPlay package is installed: wireless.projection" "$(log)"
check "only compat ran" "nemesis compat ev6kr.usbap-0.1.0.zip
nemesis compat hmgapi.wireless-carplay-kr-0.3.0.zip" "$(calls)"
check "usbwifi.hotspot stays" yes "$(there usbwifi.hotspot)"
has "toast: remove it" "NEMESIS 관리자에서 먼저 지우세요" "$(toasts)"

echo "-- HMG-API's own wireless-carplay-aa mod: nothing changes"
unit usbwifi
mkdir -p "$R/data/hmgapi/mods/wireless-carplay-aa"
stick
check "exit 1" 1 "$RC"
has "log: names it" "wireless-carplay-aa(HMG-API mod)" "$(log)"
check "usbwifi.hotspot stays" yes "$(there usbwifi.hotspot)"

echo "-- NEMESIS before 1.17: nothing changes"
unit usbwifi
: > "$R/nemesis.old"
stick
check "exit 1" 1 "$RC"
has "log: old NEMESIS" "most likely NEMESIS is older than 1.17" "$(log)"
has "toast: update NEMESIS" "NEMESIS를 1.17.3 이상으로" "$(toasts)"
check "usbwifi.hotspot stays" yes "$(there usbwifi.hotspot)"
check "no ev6kr.usbap" no "$(there ev6kr.usbap)"

echo "-- no HMG-API: nothing changes"
unit usbwifi
rm "$R/system/bin/hmgapid"
stick
check "exit 1" 1 "$RC"
has "log: no HMG-API" "HMG-API isn't installed" "$(log)"
check "no calls" "" "$(calls)"

echo "-- not a Korean EV6"
unit usbwifi
echo CVEV.USA.0000.V039.001.260507 > "$R/product"
stick
check "exit 1" 1 "$RC"
has "log: not KR" "not a Korean EV6 head unit" "$(log)"

echo "-- the old HMG-API mod usb-hotspot-kr (from the HMG-API app)"
unit none
mkdir -p "$R/data/hmgapi/mods/usb-hotspot-kr"
stick
check "exit 0" 0 "$RC"
has "engine remove" "hmgapid engine remove usb-hotspot-kr" "$(calls)"
has "engine apply" "hmgapid engine apply" "$(calls)"
check "mod gone" no "$([ -d "$R/data/hmgapi/mods/usb-hotspot-kr" ] && echo yes || echo no)"
check "ev6kr.usbap in" 0.1.0 "$(ver ev6kr.usbap)"

echo "-- usb-hotspot-kr that HMG-API won't remove: stops before installing"
unit none
mkdir -p "$R/data/hmgapi/mods/usb-hotspot-kr"
: > "$R/hmgapid.refuse"
stick
check "exit 1" 1 "$RC"
has "log: didn't remove" "HMG-API didn't remove usb-hotspot-kr" "$(log)"
check "no ev6kr.usbap" no "$(there ev6kr.usbap)"

echo "-- the old mod's NEMESIS package hmgapi.usb-hotspot-kr"
unit none
pkg hmgapi.usb-hotspot-kr 0.1.3
stick
check "exit 0" 0 "$RC"
has "uninstalled" "nemesis uninstall hmgapi.usb-hotspot-kr" "$(calls)"
check "ev6kr.usbap in" 0.1.0 "$(ver ev6kr.usbap)"

echo "-- preinstall alone: refuses while usb-hotspot-kr is there"
unit none
mkdir -p "$R/data/hmgapi/mods/usb-hotspot-kr"
set +e
O=$(cd "$TOP/hotspot" && EV6KR_TEST_ROOT=$R ${STICK_SH:-sh} scripts/preinstall.sh 2>&1); PRC=$?
set -e
check "preinstall exit 1" 1 "$PRC"
has "preinstall says why" "usb-hotspot-kr is still installed" "$O"

echo "-- usbwifi.hotspot that won't uninstall"
unit usbwifi
: > "$R/nemesis.refuse.usbwifi.hotspot"
stick
check "exit 1" 1 "$RC"
has "log: didn't uninstall" "NEMESIS didn't uninstall usbwifi.hotspot" "$(log)"
check "no ev6kr.usbap" no "$(there ev6kr.usbap)"

echo "-- the log has nothing of the hotspot's name or password"
hasnt "no ssid" "ssid=" "$(log)"
hasnt "no passphrase" "passphrase" "$(log)"

echo
if [ "$FAILS" = 0 ]; then echo "all passed"; else echo "$FAILS failed"; exit 1; fi
