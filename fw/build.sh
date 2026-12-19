#!/usr/bin/env bash
# Build the firmware images.
#
#   bash fw/build.sh             build into fw/build/ and compare with fw/images/
#   bash fw/build.sh --install   also copy the new images into fw/images/
#
# Needs a bare-metal RISC-V GCC (riscv32-unknown-elf- or riscv64-unknown-elf-;
# set CROSS to choose), srec_cat (SRecord) and python3.
#
# The images in fw/images/ are the ones used by the simulations and the
# bitstream. They were built with the lowRISC GCC; another compiler version
# gives working but not byte-identical images, so check the regression after
# installing new ones.
set -euo pipefail

FW="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="$FW/src"
OUT="$FW/build"
IMG="$FW/images"
PAD="$FW/../scripts/fw/pad_vmem.py"
STALE="$FW/../scripts/fw/make_stale_pass_image.py"

INSTALL=0
[[ "${1:-}" == "--install" ]] && INSTALL=1

if [[ -z "${CROSS:-}" ]]; then
    for p in riscv32-unknown-elf- riscv64-unknown-elf-; do
        if command -v "${p}gcc" >/dev/null 2>&1; then CROSS=$p; break; fi
    done
    # lowRISC toolchain unpacked under ~/tools
    if [[ -z "${CROSS:-}" ]]; then
        for d in "$HOME"/tools/riscv32/*/bin; do
            [[ -x "$d/riscv32-unknown-elf-gcc" ]] && { export PATH="$d:$PATH"; CROSS=riscv32-unknown-elf-; break; }
        done
    fi
fi
for t in "${CROSS:-none-}gcc" srec_cat python3; do
    command -v "$t" >/dev/null 2>&1 || { echo "ERROR: $t not found"; exit 1; }
done

CC="${CROSS}gcc"
ARCH=(-march=rv32im -mabi=ilp32)
CFLAGS=("${ARCH[@]}" -mcmodel=medany -msmall-data-limit=0 -O2 -std=c11
        -ffreestanding -fno-builtin -nostdlib -nostartfiles -Wall -Wextra -Werror)
mkdir -p "$OUT"

# elf -> vmem (32-bit words), placed at RAM byte offset $2, padded to 16 KiB
to_vmem() {
    local name=$1 offset=$2
    "${CROSS}objcopy" -O binary "$OUT/$name.elf" "$OUT/$name.bin"
    srec_cat "$OUT/$name.bin" -binary -offset "$offset" -byte-swap 4 \
        -o "$OUT/$name.vmem" -vmem 32
    python3 "$PAD" "$OUT/$name.vmem" >/dev/null
}

# C programs: start-up code, linker script and (optionally) the platform layer
build_c() {
    local name=$1; shift
    "$CC" "${CFLAGS[@]}" -I"$SRC/platform" -T "$SRC/linker/firmware.ld" \
        -Wl,-Map="$OUT/$name.map" "$SRC/startup/start.S" "$@" -o "$OUT/$name.elf"
    "${CROSS}readelf" -h "$OUT/$name.elf" | grep -q 'Entry point address:.*0x100080' ||
        { echo "ERROR: $name: entry point is not 0x00100080"; exit 1; }
    to_vmem "$name" 0x80
}

BM="$SRC/apps/battery_monitor"
build_c smoke_test           "$SRC/apps/smoke_test/main.c"
build_c hal_test             "$SRC/platform/platform.c" "$SRC/apps/hal_test/main.c"
build_c battery_monitor      -I"$BM" "$SRC/platform/platform.c" \
                             "$BM/main.c" "$BM/battery_monitor.c" "$BM/battery_dataset.c"
build_c battery_monitor_demo -DBATTERY_BOARD_DEMO -I"$BM" "$SRC/platform/platform.c" \
                             "$BM/main.c" "$BM/battery_monitor.c" "$BM/battery_dataset.c"

# The stale-PASS test image needs the result buffer at a fixed address.
sym=$("${CROSS}nm" -S "$OUT/battery_monitor.elf" | awk '$NF == "battery_results" {print $1, $2}')
if [[ "$sym" != "00100968 00000070" ]]; then
    echo "ERROR: battery_results is at '$sym', expected 00100968 00000070"
    echo "       (scripts/fw/make_stale_pass_image.py assumes that address)"
    exit 1
fi
python3 "$STALE" "$OUT/battery_monitor.vmem" "$OUT/battery_monitor_stale_pass.vmem" >/dev/null
python3 "$PAD" "$OUT/battery_monitor_stale_pass.vmem" >/dev/null

# Assembly tests. The double-fault binary goes to RAM word 0 so that its
# trap handler is at boot_addr; the heartbeat test starts at 0x80.
"$CC" "${ARCH[@]}" -nostdlib -nostartfiles -T "$SRC/asm/asm_test.ld" \
    "$SRC/asm/heartbeat.S" -o "$OUT/heartbeat.elf"
to_vmem heartbeat 0x80
"$CC" "${ARCH[@]}" -nostdlib -nostartfiles -T "$SRC/asm/asm_test.ld" \
    "$SRC/asm/double_fault.S" -o "$OUT/double_fault.elf"
to_vmem double_fault 0x0

echo "Compiler: $("$CC" --version | head -1)"
for v in "$OUT"/*.vmem; do
    n=$(basename "$v")
    if cmp -s "$v" "$IMG/$n"; then s="same as fw/images"; else s="differs from fw/images"; fi
    printf '  %-32s %s\n' "$n" "$s"
    [[ $INSTALL == 1 ]] && cp "$v" "$IMG/$n"
done
[[ $INSTALL == 1 ]] && echo "Images copied to $IMG"
exit 0
