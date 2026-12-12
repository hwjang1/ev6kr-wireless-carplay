#!/system/bin/sh
# ev6kr.usbap preinstall (NEMESIS, root, cwd the staging folder): refuses while the old HMG-API mod
# usb-hotspot-kr is there (both would load a driver and run hostapd on the same dongle).
# usbwifi.hotspot and ev6kr.usbap.sync are refused by depends="!..." in NEMESIS.data.
R=${EV6KR_TEST_ROOT:-}
if [ -d "$R/data/hmgapi/mods/usb-hotspot-kr" ]; then
    echo "The HMG-API mod usb-hotspot-kr is still installed: remove it first (the USB installer does), then install this."
    echo "HMG-API 모드 usb-hotspot-kr이 아직 설치되어 있습니다. 먼저 지우세요(USB 설치기가 지워 줍니다)."
    exit 1
fi
exit 0
