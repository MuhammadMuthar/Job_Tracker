# Deliverable 15: Flask project skeleton, notes and evidence

**Folder:** `app/`, about 1,800 lines of Python. It runs on Python 3.11 or later; tested on 3.13 with the exact versions in `requirements.txt`.
**It implements:** every route of the API contract (`13_api_contract.md`, 13.3): 58 routes in 11 blueprints, plus 3 CLI commands.
**Evidence:** `tests/test_api.py` has 16 integration tests against the real database, logged in as `jt_app` over TLS. All 16 pass (15.5). The templates follow in Deliverable 16.

## 15.1 Folder structure

```
app/
├── app.py               create_app() factory, blueprint registration, CLI: check-db, housekeeping, reload-lookups
├── config.py            settings from .env; refuses to start without SECRET_KEY / DB_PASSWORD
├── db.py                the ONLY module that talks to MySQL: pool, call(), query(), error translation
├── core.py              login_required, uid(), lookup cache, recommendation cache, error handlers, Jinja filters
├── forms.py             form SHAPE parsing (int, date, UTC datetime, JSON id list); no business rules
├── extensions.py        CSRFProtect and Limiter
├── requirements.txt     exact versions
├── .env.example         every setting, no secrets; copy to .env
├── .gitignore           .env, uploads/, venv/ ...
├── blueprints/          one per screen group of the contract (13.3)
│   ├── auth.py          A  register, login, logout
│   ├── dashboard.py     B  dashboard + /api/dashboard
│   ├── jobs.py          C  search, recommended, detail, save, apply
│   ├── applications.py  D  board, detail, status (form + JSON), edit, delete/restore, stale; E1, F1, F2
│   ├── interviews.py    E  edit, interviewers, outcome, calendar + /api/calendar
│   ├── offers.py        F3 comparison
│   ├── reminders.py     F4-F6
│   ├── contacts.py      F7-F9
│   ├── profile.py       G  profile, preferences, skills, resumes (upload/download), password, deactivate
│   ├── insights.py      H  insights, CSV export, market
│   └── api.py           I  autocomplete: skills, locations, companies
├── templates/           Deliverable 16
├── static/              Deliverable 16
├── uploads/             resumes, uploads/<user_id>/<random>.pdf (not in Git)
└── tests/
    ├── conftest.py      app + logged-in clients (demo user, or a throw-away user per test)
    └── test_api.py      16 integration tests
```

## 15.2 How the brief's requirements are met

| Brief | Where | How |
|---|---|---|
| `config.py` reads DB credentials from `.env` | `config.py` | `python-dotenv`. A missing secret stops start-up with a clear message, instead of falling back to a default that could leak. |
| `db.py`: connection pool and helpers calling procedures and views | `db.py` | `MySQLConnectionPool` (5 connections) as `jt_app`, with `ssl_disabled=False` (and CA verification when `DB_SSL_CA` is set), `autocommit=True` and `time_zone='+00:00'`. `call()` returns `(out_args, [set1, set2, …])`; `call_out()` returns the new id; `query()` / `query_one()` / `scalar()` serve views and lookups. |
| `app.py` with blueprints per screen | `app.py`, `blueprints/` | 11 blueprints, named after the contract's sections A–I. |
| Password hashing with werkzeug | `auth.py`, `profile.py` | `generate_password_hash` (scrypt) at registration and password change; `check_password_hash` at login, password change and account closing. The plain password never reaches the database. |
| Session-based login | `core.py` | `@login_required`. The user id is read **only** from the signed session (`uid()`), never from a URL or form. The session is cleared at login. |
| **Parameterized queries only (no string-built SQL)** | everywhere | Every value is a `%s` / `%(name)s` parameter or a procedure argument. Even the sort order of the board and the reminders is a **parameter** inside a static `ORDER BY CASE …`, not a column name pasted in. A test scans the source and fails on any f-string, `+` or `%` formatting near SQL keywords (15.5, T16). |
| GUI holds no business logic | `forms.py`, `db.translate()` | Flask checks only the *shape* of input. Every rule (ownership, legal moves, dates, duplicates, ranges) is decided by the database, and Flask shows its message. Test T8 checks the exact text of trigger 5001 arriving at the browser. |

## 15.3 Design decisions worth pointing out

1. **One error path.** `db.translate()` maps every MySQL error to an HTTP status and a user message (13.5). `core.register()` shows it as a flash message with the form re-filled (POST), an error page (GET), or JSON (`/api/…`). Routes therefore contain no `try/except` for business errors, and there is one place to change the policy.
2. **What the user typed survives a failed POST.** `forms.remember_form()` keeps the fields in the session for one request, skipping anything named like a password or the CSRF token.
3. **Time zones.** The database works in UTC (each pooled connection sets `time_zone='+00:00'`, like the events). `forms.local_datetime()` converts the user's input to UTC, and the `localtime` filter converts back for display. The calendar feed sends ISO strings with the user's offset.
4. **Uploads.** The original file name is discarded. Files are stored as `uploads/<uid>/<uuid4>.pdf` (which passes `chk_resumes_path`), the `%PDF-` magic bytes are checked, and the size is capped at 2 MB by Werkzeug before our code runs. If `sp_add_resume` fails, the saved file is deleted. A download looks the path up in **your own** resume list (`sp_get_profile`), so a path can never come from the request.
5. **`flask housekeeping`** logs in as `jt_jobs` (its own `.env` entry). It runs `sp_run_housekeeping`, then deletes files under `uploads/` that no resume row points to and that are older than one day. `--dry-run` only lists them. This is the scheduler-off fallback promised in Deliverable 8; Deliverable 17 schedules it.
6. **`flask check-db`** proves the connection, TLS cipher and EXECUTE rights in one second. Run it before a demo.
7. **Caches.** The lookup lists are cached per process. Recommendations are cached per user for 10 minutes and dropped when skills or preferences change. Neither cache can change an answer, only how often it is computed.

## 15.4 How to run (the full guide is Deliverable 17)

```
cd app
python -m venv .venv && . .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env                                  # then fill in the passwords from 07_security.sql
flask check-db
flask run
```

## 15.5 Evidence: integration tests (`python -m pytest -q` in `app/`)

Run against the local `seedtest` database, logged in as `jt_app` over TLS: **16 passed in 2.0 s.**

| # | Test | Proves |
|---|---|---|
| T1 | Wrong password → "Wrong email or password." | The login message reveals nothing |
| T2 | Unknown e-mail → the *same* message | Registered e-mails can't be discovered |
| T3 | Login fills the session from `sp_get_login`, with no hash in it | Session-based login |
| T4 | A page redirects to login; an API call gets 401 JSON | `@login_required` |
| T5 | `/api/dashboard` returns `sp_dashboard_stats`'s 4 sets (12 weeks, 5 stages) | `call()` and multi-set reading |
| T6 | Autocomplete is a prefix search, and `%` is escaped | No LIKE-wildcard abuse |
| T7 | Calendar feed: ISO datetimes with an offset | UTC ↔ local conversion |
| T8 | **Kanban: Applied → Accepted gives 409 and exactly `Cannot move an application from Applied to Accepted.`**; Applied → Screening gives 200 and the updated card | The trigger's message reaches the GUI unchanged |
| T9 | Another user's application id → 404, code 5021 | Ownership is checked by the database |
| T10 | Applying twice → the database's duplicate message in the flash | Errors come from the database |
| T11 | `status_id = "abc"` → 422 before any database call | Shape checks only |
| T12 | With CSRF on, a POST without a token → 400 | CSRF protection |
| T13 | CSV export has exactly my applications | Per-user filtering |
| T14 | `flask housekeeping --dry-run`, then a real run, as `jt_jobs` | The CLI and the second account |
| T15 | An old orphan file is deleted; a new file and a file in use are kept | Orphan clean-up is safe |
| T16 | **Source scan: no SQL built with f-strings, `+`, `%` or `.format()`** (checked to fail on a planted f-string query) | "Parameterized queries only" |

Also checked: `flask routes` lists 58 routes; `flask check-db` → `OK: MySQL 8.0.46, TLS cipher TLS_AES_128_GCM_SHA256, EXECUTE rights work.`; `13_contract_check.py` still passes.

**The tests write to the database** (a throw-away user per test, deactivated afterwards), so run them on a local copy, not the shared database. `sql/10_tests.sql` deletes such users the next time it runs.

## 15.6 What a strict marker might criticise

| Criticism | Response |
|---|---|
| "The routes still contain SQL text (`SELECT * FROM v_…`)." | Only `SELECT` from views and shared lookup tables, with every value as a parameter: exactly what the brief allows ("every read goes through a view or procedure"). All logic is in the view. Every write is a `CALL`, and the app account couldn't do anything else even if it tried (`jt_app` has no table write rights). |
| "In-process caches don't work with several servers." | True, and harmless here: one process serves a class demo. Neither cache can change an answer, only how often it's computed. With several workers, each keeps its own copy for 10 minutes. A shared cache (Redis) is named as future work. |
| "Integration tests need a database, so they are slow and can't run in CI." | They take 2 s, and their value is that they test the *real* chain (Flask → pool → TLS → procedures → triggers) instead of mocks that could hide exactly the errors this project is about. In CI, a MySQL service container can run scripts 01–08 first (Deliverable 17). |

**Updated in Deliverable 17:** the connection pool now opens on first use, so the app starts while the database is down (pages answer 503). `flask check-db` and `flask housekeeping` turn a database error into one line naming the fix (wrong password, wrong database, 07 run on another database, host unreachable) instead of a traceback. A 17th test (`test_cli_wrong_password_gives_a_hint_not_a_traceback`) guards it: the full suite is now 40 tests.
