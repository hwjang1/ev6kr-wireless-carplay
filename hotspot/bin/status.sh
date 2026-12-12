#!/system/bin/sh
# ev6kr.usbap's Launch entry (NEMESIS drawer tile, My Packages > Launch): what it prints shows as a
# toast. The hotspot's state, as the service last wrote it; when the guard has the drivers off
# (quick restarts in a row after loading one), this turns them back on for the next boot.
DATA=${EV6KR_TEST_ROOT:-}/data/local/ev6kr_usbap
if [ -f "$DATA/drivers.off" ]; then
    rm -f "$DATA/drivers.off" "$DATA/boots"
    echo "USB 핫스팟: 자동으로 꺼 두었던 드라이버를 다시 켰습니다. 재부팅하면 올라갑니다 (재부팅이 또 이어지면 다시 꺼짐)"
    exit 0
fi
S=""
[ -f "$DATA/state" ] && read -r S < "$DATA/state"
echo "USB 핫스팟: ${S:-서비스가 아직 상태를 남기지 않음 (NEMESIS > My Packages에서 서비스 확인)}"
exit 0
