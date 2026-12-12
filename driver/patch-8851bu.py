#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
# Gen5W changes for fofajardo/rtl8851bu (Realtek RTL8851BU/RTL8831BU driver v1.19.10).
# Run in the driver's source tree (driver/inside.sh does). Patches, as part of a GPL-2.0
# driver, are GPL-2.0 too.
#
#   1. usbfs can't open the dongle: the head unit's projection stack opens every USB device to
#      ask for Android accessory (AOA) mode, and the dongle doesn't take that well. While we
#      hold the dongle, its usb_device carries a device number no /dev/bus/usb node has, so
#      usbdev_open() finds nothing. Set first thing in probe; put back on disconnect (and on a
#      failed probe), before the USB core removes the node.
#   2. A pulled dongle is marked gone before the netdev teardown: the stock disconnect
#      unregisters the netdevs (hostapd's stop_ap, ndo_stop, ...) first and sets "surprise
#      removed" after, so that teardown talks to a device that isn't there any more.
#   3. ethtool driver info without a parent device: answered from the driver's own name instead
#      of following a NULL pointer (a kernel panic on ETHTOOL_GDRVINFO, which Android's netd
#      sends). The bus_info line didn't even check wdev. 3b: the TX path's station lookup
#      followed an uninitialized pointer for an address with no station.
#   4. Build options: PHY parameters and the efuse built in (no files from the unit), errors and
#      warnings in dmesg, the /proc debug entries on (the upstream default, checked), a plain
#      little-endian cfg80211 platform instead of the x86 PC one; under kbuild, the platform
#      files found and each flag passed once (so that srcversion covers the sources); one
#      interface per dongle (no concurrent mode: the hotspot takes the newest rtwlan interface,
#      and a second one would be that); no full MAC debug dump on a failed chip start (it filled
#      the kernel log).
#   5. The ipTIME AX900UA / AX900MINI (0bda:b831, "RTL8831BU") in the USB ID table.
#   6. What GCC 4.7 and Linux 3.18 need to build it, each commented below.
# RF / TX power tables, rates and A-MPDU are left as upstream has them. Interface names
# (rtwlan%d), the country and NAPI/GRO are module parameters, set by the loader (ev6kr.usbap's
# service, driver/modules.txt), not patched here.
import sys

DEVT_MARK = "0x00080000U"


def patch(path, old, new, count=1):
    with open(path) as f:
        text = f.read()
    if text.count(old) != count:
        sys.exit("%s: expected text found %d times, not %d:\n%s" % (path, text.count(old), count, old))
    text = text.replace(old, new)
    with open(path, "w") as f:
        f.write(text)


def makefile(old, new):
    patch("Makefile", "\n" + old + "\n", "\n" + new + "\n")


# 4. build options
makefile("CONFIG_EFUSE_CONFIG_FILE = y", "CONFIG_EFUSE_CONFIG_FILE = n")
makefile("CONFIG_LOAD_PHY_PARA_FROM_FILE = y", "CONFIG_LOAD_PHY_PARA_FROM_FILE = n")
makefile("CONFIG_FILE_FWIMG = n", "CONFIG_FILE_FWIMG = n")  # firmware built in (checked)
makefile("CONFIG_PROC_DEBUG = y", "CONFIG_PROC_DEBUG = y")  # /proc/net/rtl8851bu/ (checked)
# RTW_ERR/RTW_WARN and PHL_ERR/PHL_WARN only exist with CONFIG_RTW_DEBUG; 3 = errors + warnings
makefile("CONFIG_RTW_DEBUG = n", "CONFIG_RTW_DEBUG = y")
makefile("CONFIG_RTW_LOG_LEVEL = 4", "CONFIG_RTW_LOG_LEVEL = 3")
makefile("CONFIG_RTW_PHL_LOG_LEVEL = 4", "CONFIG_RTW_PHL_LOG_LEVEL = 3")
# one netdev per dongle: an AP only, and the hotspot runs on the newest rtwlan interface
makefile("CONFIG_CONCURRENT_MODE = y", "CONFIG_CONCURRENT_MODE = n")
# no full MAC debug dump when the chip doesn't start (hal_init / hal_fast_init): it reads out every
# debug port, more than the head unit's whole kernel log (128 KB), and that pushed out the line
# saying which step failed (car log 2026-12-12). The step's own error line ("[MAC] [ERR]...") and
# the short firmware-download failure dump stay. (The debug package itself can't be turned off:
# the HAL calls into it.)
patch("phl/hal_g6/mac/mac_ax/init.c",
      "\t\tdbg_en.mac_dbg_port = 1;\n\t\tdbg_en.plersvd_dbg = 1;\n"
      "\t\tmac_ops->dbg_status_dump(adapter, &dbg_val, &dbg_en);\n",
      "\t\tdbg_en.mac_dbg_port = 1;\n\t\tdbg_en.plersvd_dbg = 1;\n"
      "\t\t/* ev6kr: no dump, see patch-8851bu.py 4. */\n", count=2)
# the platform: generic little-endian ARM with cfg80211, like i386_pc.mk minus the host-kernel
# lookup (KSRC, uname); the driver includes every platform/*.mk
makefile("CONFIG_PLATFORM_I386_PC = y", "CONFIG_PLATFORM_I386_PC = n\nCONFIG_PLATFORM_GEN5W = y")
with open("platform/gen5w.mk", "w") as f:
    f.write("# SPDX-License-Identifier: GPL-2.0\n"
            "# ev6kr: Gen5W head unit (Telechips tcc803x/tcc897x, ARMv7, Linux 3.18), see patch-8851bu.py\n"
            "ifeq ($(CONFIG_PLATFORM_GEN5W), y)\n"
            "EXTRA_CFLAGS += -DCONFIG_LITTLE_ENDIAN\n"
            "EXTRA_CFLAGS += -DCONFIG_IOCTL_CFG80211 -DRTW_USE_CFG80211_STA_EVENT\n"
            "EXTRA_CFLAGS += -DCONFIG_RADIO_WORK\n"
            "_PLATFORM_FILES += platform/platform_ops.o\n"
            "endif\n")
# the platform/*.mk files are looked up from $(TopDIR), which is the shell's folder: under
# kbuild (make -C <kernel> M=<driver>) that's the kernel's object folder, not the driver
makefile("DRV_PATH = $(TopDIR)", "DRV_PATH = $(src)")
# Linux 3.18's kbuild adds EXTRA_CFLAGS to ccflags-y by itself, so with the driver's own
# "ccflags-y = $(EXTRA_CFLAGS)" every driver flag went to gcc twice. That made each compile line
# 4100-4300 characters, and modpost skips .cmd lines over 4095 when it sums the sources for
# srcversion: the module's srcversion was the same whatever its source (usb-hotspot-kr tells its
# own driver from another same-named one by srcversion). The flags, and the code, are the same.
with open("Makefile") as f:
    mk = f.read()
if mk.count("\nccflags-y = $(EXTRA_CFLAGS)\n") < 2 or "ccflags-y +=" in mk:
    sys.exit("Makefile: ccflags-y isn't set the way patch-8851bu.py expects")
with open("Makefile", "a") as f:
    f.write("\n# ev6kr: kbuild (3.18) adds EXTRA_CFLAGS itself; see patch-8851bu.py\nccflags-y =\n")

# 5. ipTIME AX900UA / AX900MINI
patch("os_dep/linux/usb_intf.c",
      "\t/*=== EDIMAX EW-7611UXB ===*/\n",
      "\t/*=== ev6kr: RTL8831BU (ipTIME AX900UA, AX900MINI) ===*/\n"
      "\t{USB_DEVICE_AND_INTERFACE_INFO(USB_VENDER_ID_REALTEK, 0xB831, 0xff, 0xff, 0xff), .driver_info = RTL8851B},\n\n"
      "\t/*=== EDIMAX EW-7611UXB ===*/\n")

# 1. keep usbfs off the dongle while the driver has it
patch("os_dep/linux/usb_intf.c",
      "\tstruct dvobj_priv *dvobj;\n\n\tRTW_INFO(\"+%s\\n\", __func__);\n\n\t/* step 0. */\n",
      "\tstruct dvobj_priv *dvobj;\n\n"
      "\t/* ev6kr: no usbfs open (AOA probing) while we hold the dongle; see rtw_dev_remove() */\n"
      "\tinterface_to_usbdev(pusb_intf)->dev.devt |= " + DEVT_MARK + ";\n\n"
      "\tRTW_INFO(\"+%s\\n\", __func__);\n\n\t/* step 0. */\n")
patch("os_dep/linux/usb_intf.c",
      "free_dvobj:\n\tusb_dvobj_deinit(pusb_intf);\nexit:\n\treturn -ENODEV;\n}\n",
      "free_dvobj:\n\tusb_dvobj_deinit(pusb_intf);\nexit:\n"
      "\tinterface_to_usbdev(pusb_intf)->dev.devt &= ~" + DEVT_MARK + ";\n"
      "\treturn -ENODEV;\n}\n")
patch("os_dep/linux/usb_intf.c",
      "\tdevobj_trx_resource_deinit(dvobj);\n\tusb_dvobj_deinit(pusb_intf);\n\n\tRTW_INFO(\"-%s done\\n\", __func__);\n",
      "\tdevobj_trx_resource_deinit(dvobj);\n\n"
      "\t/* ev6kr: the device number back, so the USB core removes the right /dev node */\n"
      "\tinterface_to_usbdev(pusb_intf)->dev.devt &= ~" + DEVT_MARK + ";\n\n"
      "\tusb_dvobj_deinit(pusb_intf);\n\n\tRTW_INFO(\"-%s done\\n\", __func__);\n")

# 2. a dongle that was pulled out is gone before the netdev teardown starts. dev_set_surprise_removed()
#    also tells the PHL layer (rtw_phl_dev_terminate_ntf: its command dispatcher stops, the HAL is
#    told MSG_EVT_SURPRISE_REMOVE), as the stock code does a few lines later anyway.
patch("os_dep/linux/usb_intf.c",
      "\tdvobj->processing_dev_remove = _TRUE;\n\n\t/* TODO: use rtw_os_ndevs_deinit",
      "\tdvobj->processing_dev_remove = _TRUE;\n\n"
      "\t/* ev6kr: pulled out (not rmmod): no USB I/O from the teardown below */\n"
      "\tif (interface_to_usbdev(pusb_intf)->state == USB_STATE_NOTATTACHED)\n"
      "\t\tdev_set_surprise_removed(dvobj);\n\n"
      "\t/* TODO: use rtw_os_ndevs_deinit")

# 3. ethtool driver info without a parent device (both the strscpy and the strlcpy branch)
with open("os_dep/linux/os_intfs.c") as f:
    src = f.read()
start = src.find("static void rtw_ethtool_get_drvinfo(")
if start < 0:
    sys.exit("os_intfs.c: rtw_ethtool_get_drvinfo not found")
end = src.find("\n}\n", start)
body = src[start:end]
for old, new, n in (
        ("\tif (wdev) {\n\t\tstrscpy(info->driver, wiphy_dev(wdev->wiphy)->driver->name,",
         "\tif (wdev && wiphy_dev(wdev->wiphy) && wiphy_dev(wdev->wiphy)->driver) {\n"
         "\t\tstrscpy(info->driver, wiphy_dev(wdev->wiphy)->driver->name,", 1),
        ("\tif (wdev) {\n\t\tstrlcpy(info->driver, wiphy_dev(wdev->wiphy)->driver->name,",
         "\tif (wdev && wiphy_dev(wdev->wiphy) && wiphy_dev(wdev->wiphy)->driver) {\n"
         "\t\tstrlcpy(info->driver, wiphy_dev(wdev->wiphy)->driver->name,", 1),
        ("\t\tstrscpy(info->driver, \"N/A\", sizeof(info->driver));",
         "\t\tstrscpy(info->driver, DRV_NAME, sizeof(info->driver));", 1),
        ("\t\tstrlcpy(info->driver, \"N/A\", sizeof(info->driver));",
         "\t\tstrlcpy(info->driver, DRV_NAME, sizeof(info->driver));", 1),
        ("\tstrscpy(info->bus_info, dev_name(wiphy_dev(wdev->wiphy)),\n\t\tsizeof(info->bus_info));",
         "\tif (wdev && wiphy_dev(wdev->wiphy))\n"
         "\t\tstrscpy(info->bus_info, dev_name(wiphy_dev(wdev->wiphy)),\n\t\t\tsizeof(info->bus_info));\n"
         "\telse\n\t\tstrscpy(info->bus_info, \"usb\", sizeof(info->bus_info));", 1)):
    if body.count(old) != n:
        sys.exit("os_intfs.c: rtw_ethtool_get_drvinfo has an unexpected shape:\n" + body)
    body = body.replace(old, new)
src = src[:start] + body + src[end:]
with open("os_dep/linux/os_intfs.c", "w") as f:
    f.write(src)
# 3b. rtw_get_primary_stainfo_by_addr() follows an uninitialized pointer when no station has the
#     address (GCC: "'mld' may be used uninitialized"). The TX path looks up every unicast
#     frame's receiver with it and drops the frame on NULL, e.g. for a phone that just left the
#     hotspot; it got a wild pointer instead.
patch("core/rtw_sta_mgt.c",
      "\tstruct rtw_phl_mld_t *mld;\n\n\tif (psta && psta->phl_sta)\n\t\tmld = psta->phl_sta->mld;\n\n"
      "\tif (mld->sta_num > 1)\n",
      "\tstruct rtw_phl_mld_t *mld = NULL; /* ev6kr: see patch-8851bu.py 3b. */\n\n"
      "\tif (psta && psta->phl_sta)\n\t\tmld = psta->phl_sta->mld;\n\n"
      "\tif (mld && mld->sta_num > 1)\n")

# 6. GCC 4.7 / Linux 3.18
# strscpy() is 4.3+ and some callers use it on every kernel. strlcpy() bounds and terminates the
# same way; none of those callers looks at the return value (the two differ there).
patch("include/osdep_service_linux.h",
      "#if (LINUX_VERSION_CODE < KERNEL_VERSION(5, 17, 0))\n#define dev_addr_mod(",
      "/* ev6kr: strscpy() is 4.3+ (no caller uses its return value) */\n"
      "#if (LINUX_VERSION_CODE < KERNEL_VERSION(4, 3, 0)) && !defined(strscpy)\n"
      "#define strscpy(dest, src, count) strlcpy(dest, src, count)\n"
      "#endif\n\n"
      "#if (LINUX_VERSION_CODE < KERNEL_VERSION(5, 17, 0))\n#define dev_addr_mod(")
# rtw_warn_on() counts with an atomic_t increment on a u16. GCC 4.7 refuses the ARM ldrex/strex
# asm on it ("output number 2 not directly addressable"), and it would be a 4-byte exclusive
# access to a 2-byte variable (alignment fault, or the neighbour's bytes). A plain increment
# keeps the debug counter (/proc/net/rtl8851bu/<if>/... "driver warn on count").
patch("os_dep/osdep_service_linux.c",
      "\t\tATOMIC_INC((ATOMIC_T *)&rtw_warn_on_cnt);\n",
      "\t\trtw_warn_on_cnt++; /* ev6kr: was an atomic_t op on a u16, see patch-8851bu.py 6. */\n")

# Built against a kernel prepared with the car's own config symbols (driver/carconfig.py): before,
# the module's struct urb (and struct device) didn't match the car kernel's and no bulk transfer
# went out. The module says so, and the line makes the srcversion differ from those builds'.
patch("os_dep/linux/os_intfs.c",
      "MODULE_LICENSE(\"GPL\");\n",
      "MODULE_LICENSE(\"GPL\");\n"
      "MODULE_INFO(ev6kr_kernel, \"car-config\"); /* ev6kr: see driver/carconfig.py */\n")

print("ev6kr Gen5W changes applied")
