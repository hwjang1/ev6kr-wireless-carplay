#!/bin/sh
# Container side of driver/build.sh: fetch (once) the toolchain, the kernel source and the
# drivers, prepare the kernel for the car's config in its own object folder, apply
# patch-<driver>.py to a fresh copy of each driver and build it.
#   /kb      cache volume       /drv   this folder (read only)
#   /out     output folder      /kconfig   the car's kernel config (from its /proc/config.gz)
#   DRIVERS  the drivers to build: 88x2bu and/or 8851bu (default: both)
#   REV, DRV_URL  another commit / repository, only when DRIVERS is a single driver
set -e
KB=/kb
PLATFORM=${PLATFORM:-tcc803x}
DRIVERS=${DRIVERS:-88x2bu 8851bu}
TOOLCHAIN_URL=${TOOLCHAIN_URL:-https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/arm/arm-eabi-4.7/+archive/refs/heads/kitkat-release.tar.gz}
KERNEL_URL=${KERNEL_URL:-https://cdn.kernel.org/pub/linux/kernel/v3.x/linux-3.18.24.tar.xz}
KSRC=$KB/linux-3.18.24
export PATH=$KB/arm-eabi-4.7/bin:$PATH

set -- $DRIVERS
if [ $# -gt 1 ] && [ -n "$REV$DRV_URL" ]; then
    echo "REV / DRV_URL: build one driver at a time"
    exit 1
fi

# <driver>: its upstream, the commit its patch was written for, the kbuild symbol that builds it
driver() {
    case "$1" in
    88x2bu)  # Realtek RTL8812BU/RTL8822BU v5.13.1
        URL=https://github.com/morrownr/88x2bu-20210702.git
        PIN=418d71cc00cd18b4a671f8c49ecce9b19cbfd3c9
        SYM=CONFIG_RTL8822BU ;;
    8851bu)  # Realtek RTL8851BU/RTL8831BU v1.19.10
        URL=https://github.com/fofajardo/rtl8851bu.git
        PIN=9e37e7a1101316a05d5daede91549ea779b64539
        SYM=CONFIG_RTL8851BU ;;
    *) echo "unknown driver: $1 (88x2bu or 8851bu)"; exit 1 ;;
    esac
    URL=${DRV_URL:-$URL}
    PIN=${REV:-$PIN}
}
for d in $DRIVERS; do driver "$d"; done

if [ ! -x "$KB/arm-eabi-4.7/bin/arm-eabi-gcc" ]; then
    echo "fetching the arm-eabi-4.7 toolchain (AOSP kitkat-release)"
    rm -rf "$KB/arm-eabi-4.7" && mkdir -p "$KB/arm-eabi-4.7"
    curl -fsSL "$TOOLCHAIN_URL" | tar -xz -C "$KB/arm-eabi-4.7"
fi
if [ ! -f "$KSRC/Makefile" ]; then
    echo "fetching linux-3.18.24 (kernel.org)"
    rm -rf "$KSRC"
    curl -fsSL "$KERNEL_URL" | tar -xJ -C "$KB"
fi
# the object folder keeps the source tree clean (a seeded tree may have been built in place)
[ -f "$KSRC/.config" ] && make -s -C "$KSRC" mrproper

OBJ=$KB/obj-$PLATFORM
# the car's =y symbols that kernel.org's Kconfig would drop (see carconfig.py: one of them,
# a 64-bit dma_addr_t, changes struct urb), kept by a Kconfig fragment sourced from arch/arm/Kconfig.
# PREP names this way of preparing: an object folder prepared another way is prepared again.
PREP=carconfig-1
grep -q 'Kconfig.ev6kr-car' "$KSRC/arch/arm/Kconfig" \
    || printf '\n# ev6kr-wireless-carplay driver/inside.sh\nsource "arch/arm/Kconfig.ev6kr-car"\n' >> "$KSRC/arch/arm/Kconfig"
if ! cmp -s /kconfig "$OBJ/.config.car" || [ "$(cat "$OBJ/.ev6kr-prep" 2>/dev/null)" != "$PREP" ]; then
    echo "preparing the kernel for $PLATFORM"
    rm -rf "$OBJ" && mkdir -p "$OBJ"
    python3 /drv/carconfig.py fragment /kconfig "$KSRC" > "$KSRC/arch/arm/Kconfig.ev6kr-car"
    cp /kconfig "$OBJ/.config.car"
    cp /kconfig "$OBJ/.config"
    make -s -C "$KSRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-eabi- olddefconfig
    make -s -C "$KSRC" O="$OBJ" ARCH=arm CROSS_COMPILE=arm-eabi- modules_prepare
    python3 /drv/carconfig.py check /kconfig "$KSRC" "$OBJ/.config"
    echo "$PREP" > "$OBJ/.ev6kr-prep"
fi
# (module builds don't read Kconfig again, so another platform's fragment later doesn't matter)
grep -q '^CONFIG_ARCH_DMA_ADDR_T_64BIT=y' /kconfig && ! grep -q '^CONFIG_ARCH_DMA_ADDR_T_64BIT=y' "$OBJ/.config" \
    && { echo "the prepared kernel lacks the car's 64-bit dma_addr_t: modules would not work"; exit 1; }
echo "kernel release: $(cat "$OBJ/include/config/kernel.release")"

for d in $DRIVERS; do
    driver "$d"
    SRC0=$KB/$d-$PIN
    if [ ! -f "$SRC0/Makefile" ]; then
        echo "fetching $d at $PIN"
        rm -rf "$SRC0" && mkdir -p "$SRC0"
        git -C "$SRC0" init -q
        git -C "$SRC0" fetch -q --depth 1 "$URL" "$PIN"
        git -C "$SRC0" checkout -q FETCH_HEAD
    fi
    # 88x2bu keeps the folder it was first built in (the paths end up in the module)
    if [ "$d" = 88x2bu ]; then W=$KB/work-$PLATFORM; else W=$KB/work-$d-$PLATFORM; fi
    rm -rf "$W" && cp -a "$SRC0" "$W" && rm -rf "$W/.git"
    (cd "$W" && python3 "/drv/patch-$d.py")
    make -C "$KSRC" O="$OBJ" M="$W" ARCH=arm CROSS_COMPILE=arm-eabi- "$SYM=m" -j"$(nproc)" modules 2>&1 \
        | tee "$W/build.log" | grep -E 'warning|error|LD \[M\]' || true
    echo "$d: $(grep 'warning:' "$W/build.log" | grep -vc 'warning: (near initialization') compiler warnings (all in $W/build.log)"
    [ -f "$W/$d.ko" ] || { echo "the build made no $d.ko"; exit 1; }
    arm-eabi-strip --strip-debug -o "/out/${d}_$PLATFORM.ko" "$W/$d.ko"
    echo "$PIN" > "/out/${d}_$PLATFORM.rev"
    echo "built /out/${d}_$PLATFORM.ko from $PIN"
done
