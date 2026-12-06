#!/usr/bin/env python3
"""
DEV CHECK for Deliverable 13 (13_api_contract.md). LOCAL TEST SERVER ONLY.

It uses the test password that dev/07_security_test.sh sets for the jt_
accounts, so run that script first and NEVER point this at the shared database.

    cd /tmp && python3 /mnt/project-files/deliverables/sql/dev/13_contract_check.py seedtest

What it proves:
  1. Every sp_/fn_/v_ name in the contract exists in the database.
  2. Every routine and view the app account can reach is used by the contract
     (nothing granted that the GUI does not need), and every routine or view
     the contract uses for the GUI is reachable by jt_app (nothing missing).
  3. Logged in AS jt_app over TLS, every read in section 13.3 runs for a demo
     user, and every multi-set procedure returns exactly the columns listed in
     section 13.4.
Exit code 0 means all checks passed.
"""
import pathlib
import re
import sys

import mysql.connector

DB = sys.argv[1] if len(sys.argv) > 1 else "seedtest"
HOST, TEST_PW = "127.0.0.1", "Test#Pass123"          # local test values only
CONTRACT = pathlib.Path(__file__).resolve().parents[2] / "13_api_contract.md"
DEMO_EMAIL = "ayesha@demo.jobtracker.test"

# Names the contract mentions only as future work or as the housekeeping account's.
FUTURE = {"sp_add_private_posting", "v_deleted_applications"}
JOBS_ONLY = {"sp_run_housekeeping", "sp_job_list_resume_files"}
HELPERS = {"sp_assert_active_user", "sp_lock_application"}   # internal, never called by Flask
NOT_FOR_APP = {"v_status_consistency_check", "v_anon_outcomes_by_industry",
               "sp_job_expire_postings", "sp_job_create_stale_reminders", "sp_job_purge_soft_deleted"}

fails = 0


def result(ok, label):
    global fails
    fails += 0 if ok else 1
    print(("PASS  " if ok else "FAIL  ") + label)


def connect(user, pw):
    return mysql.connector.connect(host=HOST, user=user, password=pw, database=DB,
                                   ssl_disabled=False, autocommit=True)


text = CONTRACT.read_text(encoding="utf-8")
named = set(re.findall(r"\b((?:sp|fn|v)_[a-z0-9_]+)\b", text)) - FUTURE

# ---------------------------------------------------------------- 1. existence
owner = connect("avnadmin", TEST_PW)
cur = owner.cursor()
cur.execute("SELECT routine_name FROM information_schema.routines WHERE routine_schema = %s", (DB,))
routines = {r[0] for r in cur}
cur.execute("SELECT table_name FROM information_schema.views WHERE table_schema = %s", (DB,))
views = {r[0] for r in cur}
missing = sorted(n for n in named if n not in routines | views)
result(not missing, f"1. all {len(named)} names in the contract exist" + (f"  missing: {missing}" if missing else ""))

# ------------------------------------------------- 2. grants match the contract
app = connect("jt_app", TEST_PW)
acur = app.cursor()
acur.execute("SET ROLE ALL")        # no-op when privileges were granted directly
acur.execute("SELECT routine_name FROM information_schema.routines WHERE routine_schema = %s", (DB,))
app_routines = {r[0] for r in acur}
acur.execute("SELECT table_name FROM information_schema.views WHERE table_schema = %s", (DB,))
app_views = {r[0] for r in acur}
reachable = app_routines | app_views
gui_names = named - JOBS_ONLY - HELPERS - NOT_FOR_APP
unused = sorted(reachable - named)
not_granted = sorted(gui_names - reachable)
result(not unused, f"2a. all {len(reachable)} routines and views jt_app can reach are used by a route"
       + (f"  unused: {unused}" if unused else ""))
result(not not_granted, f"2b. every routine and view the GUI routes use is granted to jt_app"
       + (f"  not granted: {not_granted}" if not_granted else ""))
leaked = sorted(reachable & (JOBS_ONLY | HELPERS | NOT_FOR_APP))
result(not leaked, "2c. helpers, jobs and admin-only views are NOT reachable by jt_app"
       + (f"  leaked: {leaked}" if leaked else ""))

# ------------------------------------------- 3. run every read as jt_app
dcur = app.cursor(dictionary=True)
dcur.callproc("sp_get_login", (DEMO_EMAIL,))
uid = [r for s in dcur.stored_results() for r in s.fetchall()][0]["user_id"]
dcur.execute("SELECT application_id, job_id, status_id FROM v_application_overview "
             "WHERE user_id = %s ORDER BY application_id LIMIT 1", (uid,))
app_row = dcur.fetchone()
dcur.execute("SELECT job_id FROM v_job_search ORDER BY posted_date DESC, job_id DESC LIMIT 1")
job_id = dcur.fetchone()["job_id"]

view_reads = [   # (route, SQL, params): the reads of section 13.3, as Flask will send them
    ("B1", "SELECT * FROM v_upcoming_interviews WHERE user_id = %s ORDER BY start_at LIMIT 5", (uid,)),
    ("B1", "SELECT * FROM v_overdue_reminders WHERE user_id = %s ORDER BY due_at LIMIT 5", (uid,)),
    ("B1", "SELECT * FROM v_stale_applications WHERE user_id = %s ORDER BY days_inactive DESC LIMIT 5", (uid,)),
    ("C3", "SELECT * FROM v_job_search WHERE job_id = %s", (job_id,)),
    ("C3", "SELECT description FROM job_postings WHERE job_id = %s", (job_id,)),
    ("C3", "SELECT * FROM v_user_job_skill_gap WHERE user_id = %s AND job_id = %s", (uid, job_id)),
    ("C3", "SELECT * FROM v_user_job_match WHERE user_id = %s AND job_id = %s", (uid, job_id)),
    ("C1", "SELECT fn_match_score(%s, %s) AS m", (uid, job_id)),
    ("C6", "SELECT * FROM v_saved_jobs WHERE user_id = %s ORDER BY saved_at DESC", (uid,)),
    ("C7", "SELECT * FROM application_channels", ()),
    ("C7", "SELECT * FROM v_user_contacts WHERE user_id = %s ORDER BY full_name", (uid,)),
    ("D1", "SELECT * FROM v_status_catalog ORDER BY sort_order", ()),
    ("D1", "SELECT * FROM v_allowed_transitions", ()),
    ("D1", "SELECT * FROM v_application_overview WHERE user_id = %s "
           "ORDER BY priority DESC, last_activity_at DESC", (uid,)),
    ("D3", "SELECT * FROM v_allowed_transitions WHERE from_status_id = %s", (app_row["status_id"],)),
    ("D8", "SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s", (uid, 14)),
    ("E6", "SELECT * FROM v_interview_calendar WHERE user_id = %s AND start_at < %s AND end_at >= %s",
           (uid, "2030-01-01", "2020-01-01")),
    ("E6", "SELECT * FROM v_reminders WHERE user_id = %s AND completed_at IS NULL", (uid,)),
    ("F3", "SELECT * FROM v_offer_comparison WHERE user_id = %s ORDER BY rank_by_total", (uid,)),
    ("F4", "SELECT * FROM v_reminders WHERE user_id = %s AND reminder_state IN ('upcoming','due_today') "
           "ORDER BY due_at", (uid,)),
    ("H1", "SELECT * FROM v_conversion_rates WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_application_funnel WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_avg_days_to_response WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_pipeline_by_status WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_success_by_resume WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_success_by_channel WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_success_by_platform WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_user_role_summary WHERE user_id = %s", (uid,)),
    ("H1", "SELECT * FROM v_user_skill_summary WHERE user_id = %s AND NOT i_have_it", (uid,)),
    ("H3", "SELECT * FROM v_application_outcomes WHERE user_id = %s ORDER BY applied_date", (uid,)),
    ("H2", "SELECT * FROM v_top_skills_by_industry WHERE demand_rank <= 15 LIMIT 50", ()),
    ("H2", "SELECT * FROM v_salary_benchmarks LIMIT 50", ()),
    ("I1", "SELECT skill_id, name FROM skills WHERE name LIKE CONCAT(%s, '%') ORDER BY name LIMIT 20", ("Py",)),
    ("I2", "SELECT l.location_id, l.city, c.name FROM locations l JOIN countries c "
           "ON c.country_code = l.country_code WHERE l.city LIKE CONCAT(%s, '%') LIMIT 20", ("La",)),
    ("I3", "SELECT company_id, name FROM companies WHERE name_normalized LIKE CONCAT(LOWER(%s), '%') "
           "LIMIT 20", ("a",)),
]
for lookup in ("work_modes", "experience_levels", "employment_types", "interview_types", "pay_periods",
               "currencies", "industries", "countries", "skill_categories"):
    view_reads.append(("13.6", f"SELECT * FROM {lookup}", ()))

bad = []
for route, sql, params in view_reads:
    try:
        dcur.execute(sql, params)
        dcur.fetchall()
    except mysql.connector.Error as e:
        bad.append(f"{route}: {e.errno} {e.msg}")
result(not bad, f"3a. all {len(view_reads)} view and lookup reads run as jt_app" + (f"  {bad}" if bad else ""))

# expected columns, parsed from the table in section 13.4
section = text.split("## 13.4", 1)[1].split("## 13.5", 1)[0]
expected, proc = {}, None
for line in section.splitlines():
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) != 4 or not re.match(r"^\d", cells[1]):
        continue
    m = re.match(r"`((?:sp)_[a-z_]+)`", cells[0])
    proc = m.group(1) if m else proc
    set_no = int(cells[1].split()[0])
    m = re.match(r"all of `(v_[a-z_]+)`(?: \+ `([a-z_]+)`)?", cells[3])
    if m:
        dcur.execute(f"SELECT * FROM {m.group(1)} LIMIT 0")
        dcur.fetchall()
        cols = [d[0] for d in dcur.description] + ([m.group(2)] if m.group(2) else [])
    else:
        cols = [c.strip() for c in re.match(r"`([^`]+)`", cells[3]).group(1).split(",")]
    expected[(proc, set_no)] = cols

calls = {   # the procedure calls of section 13.3, with demo arguments
    "sp_get_login": (DEMO_EMAIL,),
    "sp_get_profile": (uid,),
    "sp_get_application_detail": (uid, app_row["application_id"]),
    "sp_dashboard_stats": (uid, 14),
    "sp_search_jobs": (uid, "data analyst", None, None, None, None, None, 1, 20),
    "sp_recommend_jobs": (uid, 20),
}
for name, args in calls.items():
    dcur.callproc(name, args)
    got = [[d[0] for d in s.description] for s in dcur.stored_results()]
    want = [expected[k] for k in sorted(k for k in expected if k[0] == name)]
    result(got == want, f"3b. {name}: {len(got)} result set(s), columns as in 13.4")
    if got != want:
        for i, (g, w) in enumerate(zip(got, want), 1):
            if g != w:
                print(f"      set {i}: got {g}\n             want {w}")

jobs_cnx = connect("jt_jobs", TEST_PW)   # keep a reference, or the cursor loses its connection
jobs = jobs_cnx.cursor()
jobs.execute("SET ROLE ALL")
jobs.callproc("sp_job_list_resume_files")
got = [[d[0] for d in s.description] for s in jobs.stored_results()]
result(got == [expected[("sp_job_list_resume_files", 1)]], "3c. jt_jobs: sp_job_list_resume_files columns as in 13.4")

print(f"=== {'ALL PASSED' if not fails else f'{fails} FAILED'}")
sys.exit(1 if fails else 0)
