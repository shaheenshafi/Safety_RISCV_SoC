#!/usr/bin/env python3
"""Create the battery-monitor test image with a stale PASS from a "previous run".

Takes the battery-monitor VMEM and writes a copy that also contains old
.noinit result records and a valid-looking old summary. The simulation
checks that start-up invalidates this stale PASS before it touches the
profile registers.

Usage: make_stale_pass_image.py <battery_monitor.vmem> <output.vmem>
"""

from __future__ import annotations

from pathlib import Path
import re
import sys

GOLDEN_CHECKSUM = 0xF7152312
SUMMARY_WORD_ADDRESS = 0x00000FF0  # RAM byte offset 0x3FC0 / 4
RESULT_WORD_ADDRESS = 0x0000025A   # RAM byte offset 0x0968 / 4

EXPECTED_FLAGS = [
    0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20,
    0x25, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
]


def rol32(value: int, amount: int) -> int:
    value &= 0xFFFFFFFF
    return ((value << amount) | (value >> (32 - amount))) & 0xFFFFFFFF


def calculate_golden_checksum() -> int:
    checksum = 0xA5A5A5A5
    for sequence, flags in enumerate(EXPECTED_FLAGS, start=1):
        checksum = rol32(checksum, 5) ^ sequence
        checksum = rol32(checksum, 5) ^ flags
    return checksum & 0xFFFFFFFF


def highest_vmem_word(text: str) -> int:
    """Return the highest addressed data word in a simple SRecord VMEM."""
    cursor = None
    highest = -1
    for raw_line in text.splitlines():
        line = raw_line.split("//", 1)[0].strip()
        if not line or line.startswith("/*") or line.startswith("*"):
            continue
        tokens = line.split()
        if not tokens:
            continue
        if tokens[0].startswith("@"):  # VMEM address directive
            cursor = int(tokens[0][1:], 16)
            tokens = tokens[1:]
        if cursor is None:
            continue
        for token in tokens:
            if not re.fullmatch(r"[0-9A-Fa-f]{8}", token):
                raise ValueError(f"Unexpected VMEM token: {token}")
            highest = max(highest, cursor)
            cursor += 1
    return highest


def format_words(words: list[int]) -> str:
    return " ".join(f"{word & 0xFFFFFFFF:08X}" for word in words)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    source, output = Path(sys.argv[1]), Path(sys.argv[2])

    calculated = calculate_golden_checksum()
    if calculated != GOLDEN_CHECKSUM:
        print(f"ERROR: golden checksum changed: 0x{calculated:08X}", file=sys.stderr)
        return 2

    source_text = source.read_text(encoding="ascii")
    highest = highest_vmem_word(source_text)
    if highest >= RESULT_WORD_ADDRESS:
        print("ERROR: firmware image overlaps the .noinit result buffer; "
              f"highest word=0x{highest:X}", file=sys.stderr)
        return 2

    # Result records and summary of an earlier, apparently successful run.
    stale_result_words: list[int] = []
    for sequence, flags in enumerate(EXPECTED_FLAGS, start=1):
        stale_result_words.extend([sequence, flags])

    stale_summary_words = [
        0x42545053,       # PASS marker
        0x0000000D,       # Safety profile status
        0x0000000E,       # processed sample count
        0x0000003F,       # aggregate diagnostic mask
        GOLDEN_CHECKSUM,  # rolling checksum
        0x00000000,       # application failure code
        0x00000000,       # hardware fault status
        0x00000021,       # heartbeat sequence snapshot
        0x00000021,       # heartbeat count snapshot
    ]

    text = source_text.rstrip() + "\n"
    text += f"@{RESULT_WORD_ADDRESS:08X} {format_words(stale_result_words)}\n"
    text += f"@{SUMMARY_WORD_ADDRESS:08X} {format_words(stale_summary_words)}\n"
    output.write_text(text, encoding="ascii")
    print(f"{output}: stale result records at 0x0968, stale PASS summary at 0x3FC0")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
