"""
The ONLY module that talks to MySQL (13.1 C1-C5).

* One connection pool, logged in as jt_app over TLS, autocommit on, UTC.
* call()   runs a stored procedure: every write, and the multi-set reads.
* query()  runs a SELECT on a view or a shared lookup table, with %s parameters.
* Errors are turned into DbError, which carries the database's own message and
  the HTTP status from the error contract (13.5). Flask never invents a message
  for a business rule.

There is no function that accepts a ready-made SQL string from a route with
values inside it: every value travels as a parameter.
"""
from __future__ import annotations

import logging
import threading
from contextlib import contextmanager
from typing import Any, Iterator

import mysql.connector
from mysql.connector import errorcode
from mysql.connector.pooling import MySQLConnectionPool

log = logging.getLogger(__name__)
_pool: MySQLConnectionPool | None = None


# =============================================================================
#  Errors (13.5)
# =============================================================================
class DbError(Exception):
    """A database error, translated for the user."""

    def __init__(self, code: int, message: str, http_status: int, user_message: str):
        super().__init__(f"{code} {message}")
        self.code = code                    # MySQL error number, e.g. 5001
        self.db_message = message           # MESSAGE_TEXT, for the log
        self.http_status = http_status
        self.user_message = user_message    # what the page or toast shows

    @property
    def is_not_found(self) -> bool:
        return self.code == 5021

    @property
    def is_deactivated(self) -> bool:
        return self.code == 5019


# CHECK constraint name -> the form field to highlight (13.5, row 3819)
CHECK_FIELDS = {
    "chk_users_email": "email", "chk_users_phone": "phone", "chk_users_grad_year": "graduation_year",
    "chk_users_name_not_blank": "full_name", "chk_contacts_email": "email", "chk_contacts_phone": "phone",
    "chk_contacts_linkedin": "linkedin_url", "chk_contacts_name_not_blank": "full_name",
    "chk_offers_salary": "base_salary", "chk_offers_bonus": "signing_bonus",
    "chk_offers_bonus_pct": "annual_bonus_pct", "chk_offers_start": "start_date",
    "chk_offers_deadline": "response_deadline", "chk_applications_priority": "priority",
    "chk_interviews_duration": "duration_minutes", "chk_user_skills_proficiency": "proficiency",
    "chk_user_skills_years": "years_experience", "chk_user_preferences_salary": "desired_salary_min",
    "chk_resumes_title_not_blank": "title", "chk_reminders_title_not_blank": "title",
}


def translate(err: mysql.connector.Error, where: str) -> DbError:
    """Map a MySQL error to (HTTP status, message shown to the user)."""
    code = err.errno or 0
    msg = err.msg or ""
    if code == 5021:
        return DbError(code, msg, 404, msg)
    if 5001 <= code <= 5099 and code not in (5009, 5016):
        # Business rules: the message was written for users (Deliverable 6).
        http = 422 if code == 5023 else 409
        return DbError(code, msg, http, msg)
    if code == errorcode.ER_CHECK_CONSTRAINT_VIOLATED:              # 3819
        field = next((f for name, f in CHECK_FIELDS.items() if name in msg), None)
        text = f"Please check the value of “{field.replace('_', ' ')}”." if field else \
            "Please check the highlighted values."
        return DbError(code, msg, 422, text)
    # connection lost or refused, TLS failure, or a wrong host, database or password in .env
    if code in (2003, 2005, 2006, 2013, 2026, 2055, 1044, 1045, 1049):
        log.error("cannot use the database in %s: %s", where, msg)
        return DbError(code, msg, 503, "The database is not reachable. Try again in a minute.")
    # 5009/5016 (history or audit edited), 1142/1370 (permission), anything else:
    # these cannot happen through the procedures, so they are bugs. Log the
    # routine name and the error, never the arguments (they may be personal data).
    log.error("unexpected database error in %s: %s %s", where, code, msg)
    return DbError(code, msg, 500, "Something went wrong. It has been logged.")


# =============================================================================
#  Pool
# =============================================================================
_pool_settings: tuple[dict, int] | None = None
_pool_lock = threading.Lock()


def init_pool(db: dict, size: int) -> None:
    """Remember the settings; the pool itself is opened on first use.

    Lazy on purpose (Deliverable 17): if the database is down or a password in
    .env is wrong, the app still starts, pages answer 503 with a clear message,
    and `flask check-db` prints a hint instead of a traceback while loading."""
    global _pool, _pool_settings
    _pool, _pool_settings = None, (db, size)


def _get_pool() -> MySQLConnectionPool:
    global _pool
    if _pool is None:
        if _pool_settings is None:
            raise RuntimeError("init_pool() was not called")
        with _pool_lock:
            if _pool is None:
                db, size = _pool_settings
                _pool = MySQLConnectionPool(pool_name="jobtracker", pool_size=size, **connect_args(db))
    return _pool


def connect_args(db: dict) -> dict:
    args = {
        "host": db["host"], "port": db["port"], "database": db["database"],
        "user": db["user"], "password": db["password"],
        "autocommit": True,                 # C5: each procedure owns its transaction
        "time_zone": "+00:00",              # C6: the database works in UTC
        "charset": "utf8mb4", "collation": "utf8mb4_0900_ai_ci",
        "ssl_disabled": False,              # the accounts REQUIRE SSL
        "connection_timeout": 10,
    }
    if db.get("ssl_ca"):                    # managed host: also verify who we talk to
        args.update(ssl_ca=db["ssl_ca"], ssl_verify_cert=True)
    return args


@contextmanager
def _cursor(where: str) -> Iterator[Any]:
    try:
        cnx = _get_pool().get_connection()
    except mysql.connector.Error as err:
        raise translate(err, where) from err
    try:
        cur = cnx.cursor()
        try:
            yield cur
        finally:
            cur.close()
    except mysql.connector.Error as err:
        raise translate(err, where) from err
    finally:
        cnx.close()                         # returns the connection to the pool


def _rows(cur) -> list[dict]:
    names = [d[0] for d in cur.description]
    return [dict(zip(names, row)) for row in cur.fetchall()]


# =============================================================================
#  Public helpers
# =============================================================================
def call(proc: str, *args: Any) -> tuple[tuple, list[list[dict]]]:
    """
    CALL a stored procedure (C3, C4).
    Returns (args after the call, [rows of set 1, rows of set 2, ...]).
    An OUT parameter is passed as None and read back from the args, e.g.
        out, _ = call("sp_apply_to_job", uid, job_id, ..., None); new_id = out[-1]
    """
    if not proc.replace("_", "").isalnum():
        raise ValueError("bad procedure name")         # names are code, never input
    with _cursor(proc) as cur:
        out = cur.callproc(proc, args)
        sets = [_rows(r) for r in cur.stored_results()]
        return tuple(out), sets


def call_sets(proc: str, *args: Any) -> list[list[dict]]:
    """CALL a read procedure and return only its result sets."""
    return call(proc, *args)[1]


def call_out(proc: str, *args: Any) -> Any:
    """CALL a write procedure whose LAST parameter is OUT; returns that value."""
    out, _ = call(proc, *args, None)
    return out[-1]


def query(sql: str, params: tuple | dict = ()) -> list[dict]:
    """SELECT from a view or a shared table. Values ONLY through %s placeholders."""
    with _cursor("query") as cur:
        cur.execute(sql, params)
        return _rows(cur)


def query_one(sql: str, params: tuple | dict = ()) -> dict | None:
    rows = query(sql, params)
    return rows[0] if rows else None


def scalar(sql: str, params: tuple | dict = ()) -> Any:
    with _cursor("scalar") as cur:
        cur.execute(sql, params)
        row = cur.fetchone()
        return row[0] if row else None


def one_off_connection(db: dict):
    """A single connection outside the pool (CLI commands with another account)."""
    try:
        return mysql.connector.connect(**connect_args(db))
    except mysql.connector.Error as err:
        raise translate(err, "connect") from err
