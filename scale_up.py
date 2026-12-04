#!/usr/bin/env python3
"""
scale_up.py: grow the clinical extract so a slow design shows (the bundle did not include this script).

How: copy 0 is the supplied extract, unchanged. Copies 1..F-1 clone every patient with all their visits,
diagnoses, procedures and bills, with every ID shifted by k * 10,000,000. Broken references stay broken
the same way, so problems are copied, never invented. Birth dates move k days earlier so a copy is not a
duplicate of the same person. Specialties, departments and providers are not cloned.

Checked: sql/00_setup/scale_check.sql shows every rate identical at 1x, 4x and 12x; --factor 1 reproduces
the supplied CSVs byte for byte.
Known limit: same-name-and-birth-date matches grow with the factor (0.78 % -> 1.22 % -> 2.44 %), so
data-quality findings are counted at 1x; scaled data is for timings only.

Usage:
  python scale_up.py                 # factor 4  -> scaled/x4/data/*.csv
  python scale_up.py --factor 12     # factor 12 -> scaled/x12/data/*.csv
  No Python on Windows (PowerShell; the image is pinned to an exact build by its digest):
    docker run --rm -v "${PWD}:/lab" -w /lab `
      python:3.12.16-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016 python scale_up.py
Load with the supplied load.sql run from the scaled folder (README, "Scaling the data").
"""
import argparse
import csv
import datetime as dt
import os
import shutil
import sys
import time

DEFAULT_FACTOR = 4
OFFSET = 10_000_000  # every supplied ID is below this, so shifted copies never collide

# For each cloned table: which columns hold IDs that must be shifted in copy k.
SHIFTED_COLUMNS = {
    "patients":   ["patient_id"],
    "encounters": ["encounter_id", "patient_id"],
    "diagnoses":  ["diagnosis_id", "encounter_id"],
    "procedures": ["procedure_id", "encounter_id"],
    "billing":    ["billing_id", "encounter_id"],
}
# Copied once, unchanged.
REFERENCE_TABLES = ["specialties", "departments", "providers"]


def shift_id(value: str, k: int) -> str:
    """Shift a non-empty integer ID by k * OFFSET. Empty (NULL) stays empty."""
    if value == "":
        return value
    n = int(value)
    if not 0 <= n < OFFSET:
        sys.exit(f"ID {n} is outside 0..{OFFSET - 1}; raise OFFSET before scaling.")
    return str(n + k * OFFSET)


def shift_birth_date(value: str, k: int) -> str:
    """Move a birth date k days earlier. Empty or unparseable values are copied as-is."""
    if value == "" or k == 0:
        return value
    try:
        return (dt.date.fromisoformat(value) - dt.timedelta(days=k)).isoformat()
    except ValueError:
        return value  # a malformed date is a source problem: copy it, don't fix it


def scale_table(table: str, src_dir: str, out_dir: str, factor: int) -> int:
    """Write factor copies of one table. Returns the number of data rows written."""
    src = os.path.join(src_dir, f"{table}.csv")
    dst = os.path.join(out_dir, f"{table}.csv")
    with open(src, newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader)
        rows = list(reader)

    id_positions = [header.index(c) for c in SHIFTED_COLUMNS[table]]
    dob_position = header.index("date_of_birth") if table == "patients" else None

    written = 0
    with open(dst, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f, lineterminator="\r\n")  # same line endings as the supplied CSVs
        writer.writerow(header)
        for k in range(factor):
            for row in rows:
                if k:
                    row = list(row)
                    for p in id_positions:
                        row[p] = shift_id(row[p], k)
                    if dob_position is not None:
                        row[dob_position] = shift_birth_date(row[dob_position], k)
                writer.writerow(row)
                written += 1
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[1])
    parser.add_argument("--factor", type=int, default=DEFAULT_FACTOR,
                        help=f"how many times to grow the extract (default {DEFAULT_FACTOR})")
    parser.add_argument("--src", default="data", help="folder with the supplied CSVs")
    parser.add_argument("--out", default=None, help="output root (default scaled/x<factor>)")
    args = parser.parse_args()

    if args.factor < 1:
        sys.exit("--factor must be 1 or more")
    out_root = args.out or os.path.join("scaled", f"x{args.factor}")
    out_dir = os.path.join(out_root, "data")
    os.makedirs(out_dir, exist_ok=True)

    started = time.time()
    lines = [f"scale_up.py factor={args.factor} offset={OFFSET} src={args.src}",
             f"generated {dt.datetime.now().isoformat(timespec='seconds')}", ""]
    for table in REFERENCE_TABLES:
        shutil.copyfile(os.path.join(args.src, f"{table}.csv"),
                        os.path.join(out_dir, f"{table}.csv"))
        with open(os.path.join(out_dir, f"{table}.csv"), encoding="utf-8") as f:
            n = sum(1 for _ in csv.reader(f)) - 1
        lines.append(f"{table:<12} {n:>10,}  (copied unchanged)")
    for table in SHIFTED_COLUMNS:
        n = scale_table(table, args.src, out_dir, args.factor)
        lines.append(f"{table:<12} {n:>10,}")
    lines += ["", f"elapsed {time.time() - started:.1f} s"]

    manifest = "\n".join(lines) + "\n"
    with open(os.path.join(out_root, "MANIFEST.txt"), "w", encoding="utf-8") as f:
        f.write(manifest)
    print(manifest)


if __name__ == "__main__":
    main()
