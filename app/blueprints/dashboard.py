"""B. Today page (13.3 B1-B2): only what needs attention, plus a first-visit checklist."""
from datetime import datetime

from flask import Blueprint, current_app, jsonify, render_template

import db
import forms
from core import login_required, uid

bp = Blueprint("dashboard", __name__)


def greeting() -> tuple[str, str]:
    """('Good morning', 'Tuesday 8 December') in the student's own time zone."""
    now = datetime.now(forms.user_tz())
    part = "Good morning" if now.hour < 12 else "Good afternoon" if now.hour < 18 else "Good evening"
    return part, f"{now:%A} {now.day} {now:%B}"


def _stats() -> dict:
    kpi, pipeline, funnel, weekly = db.call_sets("sp_dashboard_stats", uid(),
                                                 current_app.config["STALE_DAYS"])
    return {"kpi": kpi[0], "pipeline": pipeline, "funnel": funnel, "weekly": weekly}


@bp.get("/")
@login_required
def index():
    user = uid()
    stats = _stats()
    hello, today = greeting()
    start = None
    if not stats["kpi"]["total_applications"]:                 # first visit: show the 3-step checklist
        _me, _prefs, skills, resumes = db.call_sets("sp_get_profile", user)
        start = {"skills": len(skills), "resumes": len(resumes)}
    return render_template(
        "dashboard.html",
        stats=stats, hello=hello, today=today, start=start,
        upcoming=db.query("SELECT * FROM v_upcoming_interviews WHERE user_id = %s "
                          "ORDER BY start_at LIMIT 5", (user,)),
        overdue=db.query("SELECT * FROM v_overdue_reminders WHERE user_id = %s "
                         "ORDER BY due_at LIMIT 5", (user,)),
        stale=db.query("SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s "
                       "ORDER BY days_inactive DESC LIMIT 5", (user, current_app.config["STALE_DAYS"])),
    )


@bp.get("/api/dashboard")
@login_required
def api_dashboard():
    """The same numbers as JSON, so the charts refresh after a Kanban drag."""
    return jsonify(ok=True, **_stats())
