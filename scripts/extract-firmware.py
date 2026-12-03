#!/usr/bin/env python3
"""
Build rtl8852bd_eco4.bin from Realtek's rtl8852bd_mp_chip_new.dat.

The .dat is Realtek's proprietary "BTNIC003" container shipped inside the Windows
driver (e.g. Windows/System32/DriverStore/FileRepository/rtkbtfilter.inf_amd64_*/rtl8852bd_mp_chip_new.dat).
This script repacks its firmware records into the "E4RD" container expected by
the patched btrtl kernel module.

Usage:
    uv run python scripts/extract-firmware.py firmware/rtl8852bd_mp_chip_new.dat -o firmware/rtl8852bd_eco4.bin
"""
import argparse
import hashlib
import struct
import sys

BTNIC_MAGIC = b"BTNIC003"
OUT_MAGIC = b"E4RD"
HDR_LEN = 0x29
LOAD_MIN, LOAD_MAX = 0x80100000, 0x80FFFFFF


def _u32(data: bytes, offset: int) -> int:
    return struct.unpack_from("<I", data, offset)[0]


def _header_at(data: bytes, pos: int):
    if pos + HDR_LEN > len(data):
        return None
    load = _u32(data, pos + 0x08)
    field = _u32(data, pos + 0x20)
    blob_len, index = field >> 8, field & 0xFF
    if not (LOAD_MIN <= load <= LOAD_MAX):
        return None
    if blob_len == 0 or pos + HDR_LEN + blob_len > len(data):
        return None
    return load, blob_len, index


def parse_dat(data: bytes):
    if not data.startswith(BTNIC_MAGIC):
        sys.exit("error: not a BTNIC003 container (bad magic) -- wrong .dat file?")

    records, pos = [], 0x200
    while pos < len(data):
        hdr = _header_at(data, pos)
        if hdr is None:
            pos += 1
            continue
        load, blob_len, index = hdr
        start = pos + HDR_LEN
        records.append((index, load, data[start : start + blob_len]))
        pos = start + blob_len
    return records


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("dat", help="path to rtl8852bd_mp_chip_new.dat")
    parser.add_argument("-o", "--output", default="rtl8852bd_eco4.bin")
    args = parser.parse_args()

    try:
        with open(args.dat, "rb") as f:
            data = f.read()
    except OSError as exc:
        sys.exit(f"error: cannot read {args.dat}: {exc}")

    recs = parse_dat(data)
    if not recs:
        sys.exit("error: no firmware records found in the .dat")

    hdr_count = _u32(data, 0x14)
    if hdr_count != len(recs):
        print(
            f"warning: header says {hdr_count} records, found {len(recs)}",
            file=sys.stderr,
        )

    out = bytearray(OUT_MAGIC + struct.pack("<I", len(recs)))
    for index, load, blob in recs:
        print(f"  record {index}: load=0x{load:08x} len={len(blob)}")
        out += struct.pack("<II", load, len(blob)) + blob

    try:
        with open(args.output, "wb") as f:
            f.write(out)
    except OSError as exc:
        sys.exit(f"error: cannot write {args.output}: {exc}")

    digest = hashlib.sha256(out).hexdigest()
    print(f"wrote {args.output}: {len(recs)} records, {len(out)} bytes, sha256 {digest}")


if __name__ == "__main__":
    main()
