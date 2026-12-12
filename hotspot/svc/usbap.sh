#!/system/bin/sh
# ev6kr.usbap's service usbap, started at boot (and right after an install) and restarted by NEMESIS
# (root, output in /data/nemesis/logs/ev6kr.usbap/usbap.log): see scripts/usbap.sh.
umask 022
case $0 in */svc/*) MOD_DIR=${0%/svc/*} ;; esac
. "${MOD_DIR:-/data/nemesis/apps/ev6kr.usbap}/scripts/usbap.sh"
usbap_main
