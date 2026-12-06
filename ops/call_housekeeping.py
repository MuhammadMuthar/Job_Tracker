#!/usr/bin/env python3
"""
Deliverable 17 - the scheduler-off fallback (Deliverable 8, 8.4), as one small
script that cron, Windows Task Scheduler and GitHub Actions can all run.

It logs in as the restricted housekeeping account jt_jobs (it may only
EXECUTE sp_run_housekeeping), over TLS, runs the three daily jobs, and prints
the one-row summary. Exit code 0 = done, 1 = failed (so cron mails you and the
GitHub Actions run turns red).

Settings come from environment variables, or from ops/housekeeping.env next to
this script (copy housekeeping.env.example; it is in .gitignore), so no password
is ever written into a command line, a crontab or a file in Git:
    DB_HOST, DB_PORT (default 3306), DB_NAME, JOBS_DB_PASSWORD
    JOBS_DB_USER (default jt_jobs), DB_SSL_CA (optional path to the CA file)

    pip install mysql-connector-python==9.1.0
    python ops/call_housekeeping.py

It does NOT delete orphan resume files: files live on the machine that runs
the app, so that part is `flask housekeeping` on that machine (RUN_GUIDE 6.5).
"""
import os
import sys

import mysql.connector

ENV_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "housekeeping.env")


def load_env_file(path: str = ENV_FILE) -> None:
    """KEY=VALUE lines; '#' starts a comment line; one pair of quotes around a value is
    removed. A variable that is already set (GitHub Actions secrets) wins."""
    if not os.path.isfile(path):
        return
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = (part.strip() for part in line.split("=", 1))
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
                value = value[1:-1]
            os.environ.setdefault(key, value)


def main() -> int:
    load_env_file()
    missing = [k for k in ("DB_HOST", "DB_NAME", "JOBS_DB_PASSWORD") if not os.environ.get(k)]
    if missing:
        print("Missing environment variable(s): " + ", ".join(missing), file=sys.stderr)
        return 1
    args = dict(host=os.environ["DB_HOST"], port=int(os.environ.get("DB_PORT", "3306")),
                database=os.environ["DB_NAME"], user=os.environ.get("JOBS_DB_USER", "jt_jobs"),
                password=os.environ["JOBS_DB_PASSWORD"], ssl_disabled=False, connection_timeout=20)
    if os.environ.get("DB_SSL_CA"):
        args.update(ssl_ca=os.environ["DB_SSL_CA"], ssl_verify_cert=True)
    try:
        cnx = mysql.connector.connect(**args)
        try:
            cur = cnx.cursor()
            cur.callproc("sp_run_housekeeping")
            res = next(cur.stored_results())
            row = dict(zip([d[0] for d in res.description], res.fetchone()))
        finally:
            cnx.close()
    except mysql.connector.Error as err:
        print(f"Housekeeping FAILED: MySQL error {err.errno}: {err.msg}", file=sys.stderr)
        return 1
    print("Housekeeping done: " + ", ".join(f"{k}={v}" for k, v in row.items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
