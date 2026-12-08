"""
Shared plumbing for the blueprints: login, the current user, cached lookups,
the recommendation cache, JSON and error responses, and Jinja filters.
No business rules live here.
"""
from __future__ import annotations

import threading
import time
from datetime import date, datetime, timezone
from decimal import Decimal
from functools import wraps
from typing import Any, Callable

from flask import (Flask, abort, current_app, flash, g, jsonify, redirect, render_template,
                   request, session, url_for)
from flask.json.provider import DefaultJSONProvider
from jinja2 import Undefined

import db
import forms


# =============================================================================
#  Login (13.1 C2, C11)
# =============================================================================
def login_required(view: Callable) -> Callable:
    @wraps(view)
    def wrapped(*args, **kwargs):
        if "user_id" not in session:
            if request.path.startswith("/api/"):
                return jsonify(ok=False, code=401, message="Please log in again."), 401
            return redirect(url_for("auth.login", next=request.path))
        return view(*args, **kwargs)
    return wrapped


def uid() -> int:
    """The logged-in user. ALWAYS from the signed session, never from the request."""
    return int(session["user_id"])


def start_session(row: dict) -> None:
    session.clear()                                   # drop anything from before login
    session.permanent = True
    session["user_id"] = row["user_id"]
    session["full_name"] = row["full_name"]
    session["timezone"] = row.get("timezone") or "UTC"


# =============================================================================
#  Lookups (13.6): shared reference rows, loaded once per process
# =============================================================================
_LOOKUP_SQL = {
    "work_modes": "SELECT work_mode_id AS id, label FROM work_modes ORDER BY work_mode_id",
    "experience_levels": "SELECT experience_level_id AS id, label FROM experience_levels ORDER BY seniority_rank",
    "employment_types": "SELECT employment_type_id AS id, label FROM employment_types ORDER BY label",
    "channels": "SELECT channel_id AS id, label FROM application_channels ORDER BY channel_id",
    "interview_types": "SELECT interview_type_id AS id, code, label FROM interview_types ORDER BY interview_type_id",
    "pay_periods": "SELECT pay_period_id AS id, code, label FROM pay_periods ORDER BY annual_multiplier DESC",
    "currencies": "SELECT currency_code AS id, CONCAT(currency_code, ' - ', name) AS label FROM currencies ORDER BY currency_code",
    "statuses": "SELECT * FROM v_status_catalog ORDER BY sort_order",
    "transitions": "SELECT from_status_id, to_status_id, to_label FROM v_allowed_transitions",
    "industries": "SELECT industry_id AS id, name AS label FROM industries ORDER BY name",
    "countries": "SELECT country_code AS id, name AS label FROM countries ORDER BY name",
}
_lookups: dict[str, list[dict]] = {}
_lookup_lock = threading.Lock()


# The UI palette for the status colours stored in application_statuses.color_hex.
# The database stays the source of truth for WHICH colour a status has; this only
# swaps the stock Bootstrap hex codes for calmer tones that work in light and dark
# mode. An unknown colour (a status someone adds later) is shown as stored.
STATUS_TONES = {            # the "Campus Notebook" palette: muted, readable on paper
    "#0d6efd": "#3f63ad",   # applied
    "#6610f2": "#6f5fb0",   # screening
    "#6f42c1": "#94569f",   # assessment
    "#fd7e14": "#cf7a22",   # interviewing
    "#20c997": "#2c8a7e",   # offer
    "#198754": "#3a8a4a",   # accepted
    "#adb5bd": "#9c9686",   # declined
    "#dc3545": "#c0453a",   # rejected
    "#6c757d": "#767b88",   # withdrawn
    "#ffc107": "#b98a1d",   # ghosted / no response
}


def tone(value: str | None) -> str:
    if not value:
        return "#8a90a6"
    return STATUS_TONES.get(value.lower(), value)


def lookups() -> dict[str, list[dict]]:
    if not _lookups:
        with _lookup_lock:
            if not _lookups:
                for key, sql in _LOOKUP_SQL.items():
                    _lookups[key] = db.query(sql)
    return _lookups


def reload_lookups() -> None:
    _lookups.clear()


def allowed_moves(status_id: int) -> list[dict]:
    return [t for t in lookups()["transitions"] if t["from_status_id"] == status_id]


# =============================================================================
#  Recommendation cache (13.3 C2): sp_recommend_jobs takes ~0.9 s on 1M postings
#  A per-process dict, not the session cookie (20 rows would not fit in 4 KB).
#  With several worker processes each keeps its own copy, which is harmless:
#  the cache only saves time, it never changes an answer.
# =============================================================================
_rec_cache: dict[int, tuple[float, list[dict]]] = {}


def recommendations(user_id: int, limit: int = 20) -> list[dict]:
    ttl = current_app.config["RECOMMEND_CACHE_SECONDS"]
    hit = _rec_cache.get(user_id)
    if hit and time.monotonic() - hit[0] < ttl:
        return hit[1]
    rows = db.call_sets("sp_recommend_jobs", user_id, limit)[0]
    _rec_cache[user_id] = (time.monotonic(), rows)
    return rows


def forget_recommendations(user_id: int) -> None:
    _rec_cache.pop(user_id, None)


# =============================================================================
#  Responses
# =============================================================================
def is_api() -> bool:
    return request.path.startswith("/api/")


def back(default_endpoint: str = "dashboard.index", **kwargs) -> Any:
    """Redirect to where the form was (Post/Redirect/Get, 13.1 C8)."""
    target = request.form.get("next") or request.referrer
    if target and target.startswith(request.host_url):
        return redirect(target)
    return redirect(url_for(default_endpoint, **kwargs))


def done(message: str, endpoint: str | None = None, **kwargs) -> Any:
    flash(message, "success")
    tab = request.form.get("tab", "")
    if endpoint == "applications.detail" and tab in {"overview", "interviews", "offer", "notes", "history"}:
        kwargs["tab"] = tab                                 # stay on the tab the form was on
    return redirect(url_for(endpoint, **kwargs)) if endpoint else back()


def not_found() -> Any:
    abort(404)


class JSONProvider(DefaultJSONProvider):
    """ISO dates (FullCalendar, Chart.js) and plain numbers for DECIMAL columns."""

    @staticmethod
    def default(o: Any) -> Any:
        if isinstance(o, datetime):
            return o.isoformat()
        if isinstance(o, date):
            return o.isoformat()
        if isinstance(o, Decimal):
            return float(o)
        return DefaultJSONProvider.default(o)


def register(app: Flask) -> None:
    """Error handlers, request hooks and template helpers."""
    app.json_provider_class = JSONProvider
    app.json = JSONProvider(app)
    # The Jinja environment may already exist and would keep Flask's old encoder
    # for |tojson (dates as 'Mon, 14 Sep 2026 00:00:00 GMT'); point it at ours.
    app.jinja_env.policies["json.dumps_function"] = app.json.dumps

    @app.before_request
    def _old_input():
        # What the user typed before a failed POST, for re-filling the form once.
        g.old = forms.pop_form() if request.method == "GET" else {}

    @app.errorhandler(db.DbError)
    def _db_error(err: db.DbError):
        if err.is_deactivated and "user_id" in session:
            session.clear()
            flash("This account is deactivated.", "warning")
            return (jsonify(ok=False, code=err.code, message=err.user_message), 401) if is_api() \
                else redirect(url_for("auth.login"))
        if is_api():
            return jsonify(ok=False, code=err.code, message=err.user_message), err.http_status
        if request.method == "GET":
            if err.is_not_found:
                return render_template("error.html", code=404, message=err.user_message), 404
            return render_template("error.html", code=err.http_status, message=err.user_message), err.http_status
        forms.remember_form()                         # keep what was typed
        flash(err.user_message, "danger")
        return back()

    @app.errorhandler(forms.BadInput)
    def _bad_input(err: forms.BadInput):
        if is_api():
            return jsonify(ok=False, code=422, message=str(err)), 422
        forms.remember_form()
        flash(str(err), "danger")
        return back()

    @app.errorhandler(404)
    def _404(_err):
        if is_api():
            return jsonify(ok=False, code=404, message="Not found."), 404
        return render_template("error.html", code=404, message="That page does not exist."), 404

    @app.errorhandler(413)
    def _too_big(_err):
        flash("The file is larger than 2 MB.", "danger")
        return back()

    @app.context_processor
    def _globals():
        overdue = 0
        if "user_id" in session and not is_api():
            # Red badge in the navbar on every page (13.3 F4).
            try:
                overdue = db.scalar("SELECT COUNT(*) FROM v_overdue_reminders WHERE user_id = %s",
                                    (uid(),)) or 0
            except db.DbError:          # never let the badge break an error page
                overdue = 0
        return {"overdue_count": overdue, "old": g.get("old", {}), "lookups": lookups,
                "status_tones": STATUS_TONES}

    @app.template_filter("tone")
    def _tone(value: str | None) -> str:
        """A status colour from the database, mapped onto the UI palette (see STATUS_TONES)."""
        return tone(value)

    @app.template_filter("localtime")
    def _localtime(value: datetime | None, fmt: str = "%d %b %Y, %H:%M") -> str:
        if not value:
            return ""
        return value.replace(tzinfo=timezone.utc).astimezone(forms.user_tz()).strftime(fmt)

    @app.template_filter("friendly")
    def _friendly(value: datetime | None) -> str:
        """'Today, 8:00 pm' / 'Tomorrow, 10:30 am' / 'Fri 11 Dec, 2:00 pm' in the user's time zone."""
        if not value:
            return ""
        tz = forms.user_tz()
        local = value.replace(tzinfo=timezone.utc).astimezone(tz)
        days = (local.date() - datetime.now(tz).date()).days
        clock = local.strftime("%I:%M %p").lstrip("0").lower()
        day = {0: "Today", 1: "Tomorrow", -1: "Yesterday"}.get(days) or local.strftime("%a %d %b")
        return f"{day}, {clock}"

    @app.template_filter("daysago")
    def _daysago(value: datetime | None) -> str:
        """'3 days ago' / 'yesterday' / 'earlier today' for a past moment (calendar days, user's time zone)."""
        if not value:
            return ""
        tz = forms.user_tz()
        days = (datetime.now(tz).date() - value.replace(tzinfo=timezone.utc).astimezone(tz).date()).days
        if days <= 0:
            return "earlier today"
        return "yesterday" if days == 1 else f"{days} days ago"

    @app.template_filter("localinput")
    def _localinput(value: datetime | None) -> str:
        """For <input type="datetime-local" value="...">."""
        if not value:
            return ""
        return value.replace(tzinfo=timezone.utc).astimezone(forms.user_tz()).strftime("%Y-%m-%dT%H:%M")

    @app.template_filter("dmy")
    def _dmy(value: date | None) -> str:
        return value.strftime("%d %b %Y") if value else ""

    @app.template_filter("money")
    def _money(value: Any, currency: str = "") -> str:
        if value is None or isinstance(value, Undefined):     # a new user has no rows yet
            return "–"
        return f"{currency} {Decimal(value):,.0f}".strip()

    @app.template_filter("pct")
    def _pct(value: Any) -> str:
        if value is None or isinstance(value, Undefined):
            return "–"
        return f"{Decimal(value):.0f}%"
