#!/usr/bin/env python3
"""
Deliverable 10 - CSV import, step 2 FALLBACK: fill the staging tables from Python.

Use it when the host has local_infile = OFF (LOAD DATA LOCAL fails with error
3948), or on Windows where the mysql client is awkward. It fills exactly the
same staging tables as import_2_load_local.sql, so step 3 is the same.

    pip install mysql-connector-python
    python import_csv.py --folder ~/Downloads/linkedin-jobs \
        --host <host> --port <port> --user <owner> --database <db>

The password is read from the DB_PASSWORD environment variable, or asked for.
It is never passed on the command line (it would end up in the shell history).
Rows go in batches of 5,000 per INSERT with a commit after each batch, so a
dropped connection loses at most one batch: use --resume to continue.

SMALLER IMPORTS for the shared free-tier database (see 10_seed_and_import_notes.md):
    --limit 100000     only the first 100,000 postings, and only the skills and
                       summaries of those postings
    --no-summaries     skip job_summary.csv (by far the largest file): postings
                       get no description, everything else works
"""
import argparse
import csv
import getpass
import os
import re
import sys
import time

import mysql.connector

BATCH = 5000
# Same rule as the generated external_ref column of the staging tables:
# the digits at the end of the link, before an optional "/" and query string.
REF = re.compile(r"([0-9]+)/?(\?.*)?$")


def ref_of(link):
    m = REF.search(link or "")
    return m.group(1) if m else None

# file name -> (staging table, {staging column: CSV header})
FILES = {
    "linkedin_job_postings.csv": ("stg_job_postings", {
        "job_link": "job_link", "job_title": "job_title", "company": "company",
        "job_location": "job_location", "first_seen": "first_seen",
        "search_city": "search_city", "search_country": "search_country",
        "job_level": "job_level", "job_type": "job_type",
    }),
    "job_skills.csv": ("stg_job_skills", {"job_link": "job_link", "job_skills": "job_skills"}),
    "job_summary.csv": ("stg_job_summary", {"job_link": "job_link", "job_summary": "job_summary"}),
}


def load_file(conn, path, table, mapping, resume, limit=None, keep_refs=None):
    """Load one CSV. limit: stop after that many rows. keep_refs: a set of job ids;
    rows of other postings are skipped. Returns the set of job ids loaded."""
    cur = conn.cursor()
    skip = 0
    if resume:
        cur.execute(f"SELECT COUNT(*) FROM {table}")
        skip = cur.fetchone()[0]
    cols = list(mapping)
    sql = (f"INSERT INTO {table} ({', '.join(cols)}) "
           f"VALUES ({', '.join(['%s'] * len(cols))})")
    batch, done, kept, refs, started = [], 0, 0, set(), time.time()
    with open(path, newline="", encoding="utf-8", errors="replace") as fh:
        reader = csv.DictReader(fh)
        missing = [h for h in mapping.values() if h not in (reader.fieldnames or [])]
        if missing:
            sys.exit(f"{path}: missing CSV columns {missing}")
        for row in reader:
            if limit is not None and kept >= limit:
                break
            ref = ref_of(row["job_link"])
            if keep_refs is not None and ref not in keep_refs:
                continue
            kept += 1                       # counts rows that pass the filter, so
            refs.add(ref)                   # --resume skips exactly what was loaded
            if kept <= skip:
                continue
            batch.append(tuple((row[h] or None) for h in mapping.values()))
            if len(batch) == BATCH:
                cur.executemany(sql, batch)
                conn.commit()
                done += len(batch)
                batch = []
                print(f"\r  {table}: {skip + done:,} rows", end="", flush=True)
        if batch:
            cur.executemany(sql, batch)
            conn.commit()
            done += len(batch)
    print(f"\r  {table}: {skip + done:,} rows ({done:,} new) in {time.time() - started:.0f} s")
    return refs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--folder", required=True, help="folder with the three CSV files")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=3306)
    ap.add_argument("--user", required=True)
    ap.add_argument("--database", required=True)
    ap.add_argument("--resume", action="store_true",
                    help="continue after a dropped connection (skips rows already loaded)")
    ap.add_argument("--limit", type=int, default=None,
                    help="import only the first N postings (and their skills and summaries)")
    ap.add_argument("--no-summaries", action="store_true",
                    help="skip job_summary.csv: postings get no description")
    args = ap.parse_args()

    csv.field_size_limit(10 * 1024 * 1024)       # job summaries can be long
    password = os.environ.get("DB_PASSWORD") or getpass.getpass("Database password: ")
    conn = mysql.connector.connect(host=args.host, port=args.port, user=args.user,
                                   password=password, database=args.database,
                                   charset="utf8mb4", autocommit=False)
    keep = None
    for name, (table, mapping) in FILES.items():
        if name == "job_summary.csv" and args.no_summaries:
            print("  stg_job_summary: skipped (--no-summaries)")
            continue
        path = os.path.join(os.path.expanduser(args.folder), name)
        if not os.path.exists(path):
            sys.exit(f"Not found: {path}")
        if name == "linkedin_job_postings.csv":
            refs = load_file(conn, path, table, mapping, args.resume, limit=args.limit)
            keep = refs if args.limit is not None else None
        else:
            load_file(conn, path, table, mapping, args.resume, keep_refs=keep)
    conn.close()
    print("Staging loaded. Next: run import_3_transform.sql")


if __name__ == "__main__":
    main()
