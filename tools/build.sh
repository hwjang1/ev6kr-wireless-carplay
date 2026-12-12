#!/bin/sh
# Build the EV6 KR wireless CarPlay packages into dist/:
#   ev6kr.usbap-<v>.zip                        NEMESIS package ev6kr.usbap: the USB Wi-Fi hotspot with our
#                                              own dongle drivers (no usbwifi.hotspot); needs the drivers
#                                              built first (driver/build.sh), NEMESIS 1.17+
#   wireless-carplay-kr-<v>.zip                the signed HMG-API mod (HMGAPI/updates on a stick, or adb)
#   wireless-carplay-kr-<v>-nemesis*.zip       the mod as NEMESIS package hmgapi.wireless-carplay-kr
#   ev6kr-wireless-carplay-usbap<v>-mod<mv>-usb.zip   the USB installer stick (unzip to a stick's root):
#                                              usbwifi.hotspot and ev6kr.usbap.sync off, ev6kr.usbap and
#                                              the mod's NEMESIS package in
#   ev6kr.usbap.sync-<v>-nemesis*.zip          the fallback: usbwifi.hotspot's sync package (stick, package)
#   ev6kr-wireless-carplay-<v>-mod<mv>-nemesis.zip  the fallback stick: the sync package + the mod (list)
#   ev6kr-preflight-usb.zip, ev6kr-trylog-usb.zip, ev6kr-carinfo-usb.zip   the other sticks
#   release/                                   the files for a GitHub release, with SHA256SUMS.txt
#
#   tools/build.sh [usbap|mod|install|apsync|bundle|sticks|all|release]   (default all)
#   tools/build.sh keygen                      make the mod signing key (once; keep it, outside the repo)
#
# Needs: a JDK (javac, java), the Android SDK (a platforms/android-*/android.jar, build-tools d8),
# python3, zip, rsvg-convert (the hotspot's icon), and HMG-API's source for its runtime classes, signing and NEMESIS wrapper: the
# release HMGAPI_TAG (default v1.1.0) taken with git archive from the clone next to this folder
# (HMGAPI_REPO, default ../HMG-API) into build/hmgapi-<tag>, so the clone's checkout doesn't
# matter; or a source tree given as HMGAPI_DIR. HMG-API is only read, never written.
#   ANDROID_HOME  SDK (default: $HOME/Android, else Homebrew's android-commandlinetools)
#   MOD_KEY       mod signing key (default ~/hmg-private/keys/ev6kr-mods.key)
set -e
cd "$(dirname "$0")/.."
ROOT=$PWD
HMGAPI_TAG=${HMGAPI_TAG:-v1.1.0}
if [ -n "$HMGAPI_DIR" ]; then
    HMG=$HMGAPI_DIR
else
    HMG=$ROOT/build/hmgapi-$HMGAPI_TAG
    if [ ! -f "$HMG/core/runtime/java/hmgapi/engine/Signing.java" ]; then
        REPO=${HMGAPI_REPO:-$ROOT/../HMG-API}
        git -C "$REPO" rev-parse -q --verify "refs/tags/$HMGAPI_TAG" >/dev/null \
            || { echo "no tag $HMGAPI_TAG in the HMG-API clone at $REPO (git -C $REPO fetch --tags, or set HMGAPI_DIR)"; exit 1; }
        rm -rf "$HMG.tmp" && mkdir -p "$HMG.tmp"
        git -C "$REPO" archive "$HMGAPI_TAG" | tar -x -C "$HMG.tmp"
        rm -rf "$HMG" && mv "$HMG.tmp" "$HMG"
        echo "HMG-API $HMGAPI_TAG taken from $REPO into $HMG"
    fi
fi
[ -f "$HMG/core/runtime/java/hmgapi/engine/Signing.java" ] || { echo "no HMG-API source at $HMG (set HMGAPI_DIR)"; exit 1; }
HMG=$(cd "$HMG" && pwd)
for s in "${ANDROID_HOME:-}" "$HOME/Android" /opt/homebrew/share/android-commandlinetools; do
    [ -n "$s" ] && ls "$s"/platforms/android-*/android.jar >/dev/null 2>&1 && { SDK=$s; break; }
done
[ -n "$SDK" ] || { echo "no Android SDK with a platforms/android-*/android.jar (set ANDROID_HOME)"; exit 1; }
ANDROID_JAR=$(ls "$SDK"/platforms/android-*/android.jar | tail -1)   # compile only; the code uses API 19
D8=$(ls "$SDK"/build-tools/*/d8 2>/dev/null | tail -1)
[ -x "$D8" ] || D8=$(command -v d8) || { echo "no d8"; exit 1; }
MOD_KEY=${MOD_KEY:-$HOME/hmg-private/keys/ev6kr-mods.key}
B=$ROOT/build
DIST=$ROOT/dist
mkdir -p "$B" "$DIST"
JAVAC="javac --release 8 -Xlint:-options -nowarn"

# zipdir <dir> <zip>: fixed order and times, so the same input gives the same zip
zipdir() {
    rm -f "$2"
    (cd "$1" && find . -type f | TZ=UTC xargs touch -d 2026-01-01T00:00:00 && find . -type f | sed 's#^\./##' | sort | zip -q -X -D "$2" -@)
}

engine() {
    [ -f "$B/engine-host/hmgapi/engine/Signing.class" ] && return 0
    rm -rf "$B/engine-host" && mkdir -p "$B/engine-host"
    $JAVAC -d "$B/engine-host" "$HMG"/core/runtime/java/hmgapi/engine/*.java 2>/dev/null
}

keygen() {
    engine
    [ -f "$MOD_KEY" ] && { echo "$MOD_KEY already exists; not replacing it (installed mods are tied to its key)"; exit 1; }
    mkdir -p "$(dirname "$MOD_KEY")"
    (umask 077 && java -cp "$B/engine-host" hmgapi.engine.Signing keygen "$MOD_KEY")
    echo "made $MOD_KEY: keep a copy somewhere safe and never commit it"
}

apsync() {
    V=$(sed -n 's/^package-version=//p' apsync/NEMESIS.data)
    S=$B/apsync/pkg
    rm -rf "$B/apsync" && mkdir -p "$B/apsync/classes" "$S"
    $JAVAC -cp "$ANDROID_JAR" -d "$B/apsync/classes" apsync/java/ev6kr/cpw/SoftApConf.java
    cp apsync/NEMESIS.data "$S/"
    cp -r apsync/scripts apsync/svc apsync/bin "$S/"
    cp shared/rtwlan.sh "$S/scripts/"
    "$D8" --release --min-api 19 --lib "$ANDROID_JAR" --output "$S/bin/softapconf.jar" $(find "$B/apsync/classes" -name '*.class')
    chmod 755 "$S"/scripts/*.sh "$S"/svc/*.sh "$S"/bin/*.sh
    # NEMESIS refuses a short-desc over 64 and a detailed-desc over 256 characters
    python3 -I - "$S/NEMESIS.data" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
for k, n in (("short-desc", 64), ("detailed-desc", 256)):
    m = re.search(r'^%s="?(.*?)"?$' % k, t, re.M)
    if m and len(m.group(1)) > n:
        sys.exit("%s is %d characters (max %d)" % (k, len(m.group(1)), n))
PY
    P=$DIST/ev6kr.usbap.sync-$V-nemesis-package.zip
    zipdir "$S" "$P"
    T=$B/apsync/stick
    mkdir -p "$T/packages"
    cp "$P" "$T/packages/ev6kr.usbap.sync.zip"
    printf '[nemesis]\nversion=1.0\ntype=install\npath=packages/ev6kr.usbap.sync.zip\n' > "$T/NEMESIS.data"
    zipdir "$T" "$DIST/ev6kr.usbap.sync-$V-nemesis.zip"
    echo "$DIST/ev6kr.usbap.sync-$V-nemesis.zip"
    echo "$P"
}

mod() {
    [ -f "$MOD_KEY" ] || { echo "no mod signing key at $MOD_KEY: run tools/build.sh keygen first (or set MOD_KEY)"; exit 1; }
    engine
    ID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' mod/mod.json)
    V=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' mod/mod.json)
    rm -rf "$B/mod" && mkdir -p "$B/mod/runtime-stubs" "$B/mod/runtime" "$B/mod/stubs" "$B/mod/classes" "$B/mod/pkg/$ID"
    # HMG-API's runtime (hook API the mod calls), as build.sh's runtime(): compile only, never in hooks.jar
    $JAVAC -cp "$ANDROID_JAR" -d "$B/mod/runtime-stubs" $(find "$HMG/core/runtime/stubs" -name '*.java')
    $JAVAC -cp "$ANDROID_JAR:$B/mod/runtime-stubs" -d "$B/mod/runtime" $(find "$HMG/core/runtime/java" -name '*.java')
    # stubs/: the car's own libraries (iAP2 client, Broadcom BT manager), compile only
    $JAVAC -cp "$ANDROID_JAR" -d "$B/mod/stubs" $(find mod/stubs -name '*.java')
    $JAVAC -cp "$ANDROID_JAR:$B/mod/runtime:$B/mod/stubs" -d "$B/mod/classes" $(find mod/src -name '*.java')
    "$D8" --release --min-api 19 --lib "$ANDROID_JAR" --classpath "$B/mod/runtime" --classpath "$B/mod/stubs" \
        --output "$B/mod/pkg/$ID/hooks.jar" $(find "$B/mod/classes" -name '*.class')
    for f in mod/*; do
        case "${f##*/}" in src|tools|native|build.sh|test.sh) ;; *) cp -r "$f" "$B/mod/pkg/$ID/" ;; esac
    done
    java -cp "$B/engine-host" hmgapi.engine.Signing sign "$B/mod/pkg/$ID" "$MOD_KEY"
    java -cp "$B/engine-host" hmgapi.engine.Signing verify "$B/mod/pkg/$ID"
    Z=$DIST/$ID-$V.zip
    zipdir "$B/mod/pkg/$ID" "$Z"
    echo "$Z"
    sh "$HMG/tools/mknemesismod.sh" "$Z" "$DIST"
}

# bundle: one USB stick with both NEMESIS packages (type=list: NEMESIS Manager's Package
# Store opens on them; install the sync package first, then the mod)
bundle() {
    AV=$(sed -n 's/^package-version=//p' apsync/NEMESIS.data)
    MV=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' mod/mod.json)
    MID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' mod/mod.json)
    L=$B/bundle
    rm -rf "$L" && mkdir -p "$L/packages"
    cp "$DIST/ev6kr.usbap.sync-$AV-nemesis-package.zip" "$L/packages/ev6kr.usbap.sync.zip"
    cp "$DIST/$MID-$MV-nemesis-package.zip" "$L/packages/hmgapi.$MID.zip"
    ini() { unzip -p "$1" NEMESIS.data | sed -n "s/^$2=//p" | head -1 | sed 's/^"\(.*\)"$/\1/'; }
    {
        printf '[nemesis]\nversion=1.1\ntype=list\n'
        i=0
        for p in ev6kr.usbap.sync.zip "hmgapi.$MID.zip"; do
            printf '\n[package.%s]\npath=packages/%s\nname=%s\nshort-desc=%s\npublished=2026-11-07\n' \
                "$i" "$p" "$(ini "$L/packages/$p" name)" "$(ini "$L/packages/$p" short-desc)"
            i=$((i + 1))
        done
    } > "$L/NEMESIS.data"
    cp README.md "$L/README-ev6kr.md"
    # named by both versions: a new mod with the same sync package is a new file, never a changed one
    zipdir "$L" "$DIST/ev6kr-wireless-carplay-$AV-mod$MV-nemesis.zip"
    echo "$DIST/ev6kr-wireless-carplay-$AV-mod$MV-nemesis.zip"
}


# sticks: the preflight, trylog and carinfo USB sticks as zips. Their names carry no version, so a
# release's direct link stays the same; each release has its own copy.
sticks() {
    for s in preflight trylog carinfo; do
        rm -rf "$B/stick-$s" && mkdir -p "$B/stick-$s"
        cp "usb/$s/NEMESIS.data" "usb/$s/NEMESIS.sh" "$B/stick-$s/"
        zipdir "$B/stick-$s" "$DIST/ev6kr-$s-usb.zip"
        echo "$DIST/ev6kr-$s-usb.zip"
    done
}

# release: the files for a GitHub release in dist/release/. The installer stick also goes in under a
# name without versions (ev6kr-wireless-carplay-usb.zip) for a fixed "latest" download link.
release() {
    V=$(cat hotspot/VERSION)
    AV=$(sed -n 's/^package-version=//p' apsync/NEMESIS.data)
    MV=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' mod/mod.json)
    MID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' mod/mod.json)
    R=$DIST/release
    rm -rf "$R" && mkdir -p "$R"
    cp "$DIST/ev6kr-wireless-carplay-usbap$V-mod$MV-usb.zip" "$DIST/ev6kr.usbap-$V.zip" "$R/"
    cp "$DIST/ev6kr-wireless-carplay-usbap$V-mod$MV-usb.zip" "$R/ev6kr-wireless-carplay-usb.zip"
    cp "$DIST/ev6kr-wireless-carplay-$AV-mod$MV-nemesis.zip" "$R/"
    cp "$DIST/ev6kr.usbap.sync-$AV-nemesis.zip" "$DIST/$MID-$MV-nemesis.zip" "$R/"
    cp "$DIST/ev6kr-preflight-usb.zip" "$DIST/ev6kr-trylog-usb.zip" "$DIST/ev6kr-carinfo-usb.zip" "$R/"
    (cd "$R" && shasum -a 256 *.zip > SHA256SUMS.txt)
    ls "$R"
}


# usbap: the NEMESIS package ev6kr.usbap (hotspot/): its scripts, shared/rtwlan.sh, the softap.conf
# reader, the CD-eject commands, and each driver in build/driver (driver/build.sh) with its module
# parameters and USB driver name (driver/modules.txt). tcc803x is needed, tcc897x taken when there.
usbap() {
    command -v rsvg-convert >/dev/null || { echo "no rsvg-convert (brew install librsvg)"; exit 1; }
    DRV=$ROOT/build/driver
    V=$(cat hotspot/VERSION)
    S=$B/usbap/pkg
    rm -rf "$B/usbap" && mkdir -p "$B/usbap/classes" "$S/bin" "$S/modules"
    sed "s/@VERSION@/$V/g" hotspot/NEMESIS.data.in > "$S/NEMESIS.data"
    cp -r hotspot/scripts hotspot/svc "$S/"
    cp hotspot/bin/status.sh apsync/bin/sg-allow.bin apsync/bin/sg-eject.bin "$S/bin/"
    cp shared/rtwlan.sh "$S/scripts/"
    rsvg-convert -w 128 -h 128 hotspot/icon.svg -o "$S/icon.png"
    $JAVAC -cp "$ANDROID_JAR" -d "$B/usbap/classes" apsync/java/ev6kr/cpw/SoftApConf.java
    "$D8" --release --min-api 19 --lib "$ANDROID_JAR" --output "$S/bin/softapconf.jar" $(find "$B/usbap/classes" -name '*.class')
    n=0
    while read -r d u a; do
        case $d in ''|'#'*) continue ;; esac
        [ -f "$DRV/${d}_tcc803x.ko" ] || { echo "no $d driver for tcc803x in $DRV: run driver/build.sh <the car's kernel config> first"; exit 1; }
        for pl in tcc803x tcc897x; do
            [ -f "$DRV/${d}_$pl.ko" ] || continue
            for x in ko ids srcversion; do
                [ -s "$DRV/${d}_$pl.$x" ] || { echo "no $DRV/${d}_$pl.$x: run driver/build.sh again"; exit 1; }
                cp "$DRV/${d}_$pl.$x" "$S/modules/"
            done
            printf '%s\n' "$a" > "$S/modules/${d}_$pl.args"
            printf '%s\n' "$u" > "$S/modules/${d}_$pl.usb"
            n=$((n + 1))
        done
        cp "driver/patch-$d.py" "$S/modules/"
    done < driver/modules.txt
    # GPL-2.0: what each driver is built from, and our changes to it
    {
        echo "The dongle drivers in this folder are GPL-2.0 (Realtek's, from the repositories below), each"
        echo "with our patch-<driver>.py (this folder, GPL-2.0), built by driver/build.sh of"
        echo "ev6kr-wireless-carplay for Linux 3.18.24-tcc (the head unit's own kernel config) with AOSP's"
        echo "arm-eabi-4.7. <driver>_<platform>.args: the module parameters the hotspot loads it with."
        for f in "$S"/modules/*.ko; do
            b=${f##*/}; b=${b%.ko}
            echo
            echo "[$b]"
            case $b in
                88x2bu_*) echo "RTL8812BU/RTL8822BU: https://github.com/morrownr/88x2bu-20210702" ;;
                8851bu_*) echo "RTL8851BU/RTL8831BU: https://github.com/fofajardo/rtl8851bu" ;;
            esac
            echo "commit $(cat "$DRV/$b.rev" 2>/dev/null || echo '(see driver/inside.sh)')"
            cat "$DRV/$b.info" 2>/dev/null
        done
    } > "$S/modules/SOURCE.txt"
    chmod 755 "$S"/svc/*.sh "$S"/scripts/*.sh "$S"/bin/*.sh
    # NEMESIS refuses a short-desc over 64 and a detailed-desc over 256 characters
    python3 -I -c '
import re, sys
t = open(sys.argv[1]).read()
for k, n in (("short-desc", 64), ("detailed-desc", 256)):
    m = re.search(r"^%s=\"?(.*?)\"?$" % k, t, re.M)
    if m and len(m.group(1)) > n:
        sys.exit("%s is %d characters (max %d)" % (k, len(m.group(1)), n))
if "@" in t:
    sys.exit("NEMESIS.data still has a placeholder")
' "$S/NEMESIS.data"
    P=$DIST/ev6kr.usbap-$V.zip
    zipdir "$S" "$P"
    echo "$P ($n driver modules)"
}

# install_stick: the USB installer stick (usb/install): ev6kr.usbap and the mod's NEMESIS package in
# packages/, named <id>-<version>.zip as the installer reads them
install_stick() {
    V=$(cat hotspot/VERSION)
    MV=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' mod/mod.json)
    MID=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' mod/mod.json)
    [ -f "$DIST/ev6kr.usbap-$V.zip" ] || { echo "no $DIST/ev6kr.usbap-$V.zip: tools/build.sh usbap first"; exit 1; }
    [ -f "$DIST/$MID-$MV-nemesis-package.zip" ] || { echo "no $DIST/$MID-$MV-nemesis-package.zip: tools/build.sh mod first"; exit 1; }
    L=$B/install
    rm -rf "$L" && mkdir -p "$L/packages"
    cp usb/install/NEMESIS.data usb/install/NEMESIS.sh usb/install/README-USB.txt "$L/"
    cp "$DIST/ev6kr.usbap-$V.zip" "$L/packages/"
    cp "$DIST/$MID-$MV-nemesis-package.zip" "$L/packages/hmgapi.$MID-$MV.zip"
    zipdir "$L" "$DIST/ev6kr-wireless-carplay-usbap$V-mod$MV-usb.zip"
    echo "$DIST/ev6kr-wireless-carplay-usbap$V-mod$MV-usb.zip"
}

case "${1:-all}" in
    keygen) keygen ;;
    apsync) apsync ;;
    mod) mod ;;
    bundle) bundle ;;
    sticks) sticks ;;
    usbap) usbap ;;
    install) install_stick ;;   # only the stick, from the packages already in dist/
    all) usbap; mod; install_stick; apsync; bundle; sticks ;;
    release) usbap; mod; install_stick; apsync; bundle; sticks; release ;;
    *) echo "usage: tools/build.sh [usbap|mod|install|apsync|bundle|sticks|all|release|keygen]"; exit 2 ;;
esac
