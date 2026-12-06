#!/usr/bin/env python3
"""
Trim the Kaggle "1.3M LinkedIn Jobs & Skills (2024)" CSVs to a small subset for
the shared (Railway) database. Runs on YOUR laptop, reads the full files, writes
a new folder; nothing is sent anywhere and the originals are not touched.

    python3 sql/import/trim_csv.py --in ~/Downloads/linkedin-jobs \
        --out ~/linkedin-100k --limit 100000 --mode sample

--mode sample  (default) random but repeatable pick across the WHOLE file, so
               the subset has the same mix of countries/levels as the full set
               (the file is not shuffled: "first" would be one country/search).
--mode first   the first N postings.
Output: linkedin_job_postings.csv and job_skills.csv for the chosen postings
only. job_summary.csv is NOT written (team decision: no descriptions online).
Then load with:  import_csv.py --folder ~/linkedin-100k --no-summaries ...
"""
import argparse
import csv
import os
import random
import re
import sys

REF = re.compile(r"([0-9]+)/?(\?.*)?$")   # same rule as import_csv.py


def ref_of(link):
    m = REF.search(link or "")
    return m.group(1) if m else None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--in", dest="src", required=True)
    ap.add_argument("--out", required=True, help="new, empty folder")
    ap.add_argument("--limit", type=int, default=100000)
    ap.add_argument("--mode", choices=["sample", "first"], default="sample")
    ap.add_argument("--seed", type=int, default=7)
    a = ap.parse_args()
    csv.field_size_limit(10 * 1024 * 1024)
    src, out = os.path.expanduser(a.src), os.path.expanduser(a.out)
    os.makedirs(out, exist_ok=True)
    if os.listdir(out):
        sys.exit(f"{out} is not empty; use a new folder")
    pf, sf = "linkedin_job_postings.csv", "job_skills.csv"

    # pass 1: candidate ids = rows the transform would keep (id, company, title present), first of each id
    cands, seen = [], set()
    with open(os.path.join(src, pf), newline="", encoding="utf-8", errors="replace") as fh:
        for row in csv.DictReader(fh):
            r = ref_of(row.get("job_link"))
            if not r or r in seen or not (row.get("company") or "").strip() or not (row.get("job_title") or "").strip():
                continue
            seen.add(r)
            cands.append(r)
    print(f"usable postings in the full file: {len(cands):,}")
    chosen = cands[:a.limit] if a.mode == "first" else random.Random(a.seed).sample(cands, min(a.limit, len(cands)))
    keep = set(chosen)
    del cands, seen

    # pass 2: write postings, then skills, for kept ids only
    counts = {}
    for name in (pf, sf):
        n, done = 0, set()
        with open(os.path.join(src, name), newline="", encoding="utf-8", errors="replace") as fi, \
             open(os.path.join(out, name), "w", newline="", encoding="utf-8") as fo:
            rd, wr = csv.reader(fi), csv.writer(fo, lineterminator="\n")
            header = next(rd)
            wr.writerow(header)
            li = header.index("job_link")
            for row in rd:
                if len(row) <= li:
                    continue
                r = ref_of(row[li])
                if r in keep and r not in done:
                    done.add(r)
                    wr.writerow(row)
                    n += 1
        counts[name] = n
        print(f"  {name}: {n:,} rows -> {os.path.join(out, name)}")
    print("done. Sizes:")
    os.system(f"ls -lh '{out}'")


if __name__ == "__main__":
    main()
