"""B. Dashboard (13.3 B1-B2)."""
from flask import Blueprint, current_app, jsonify, render_template

import db
from core import login_required, uid

bp = Blueprint("dashboard", __name__)


def _stats() -> dict:
    kpi, pipeline, funnel, weekly = db.call_sets("sp_dashboard_stats", uid(),
                                                 current_app.config["STALE_DAYS"])
    return {"kpi": kpi[0], "pipeline": pipeline, "funnel": funnel, "weekly": weekly}


@bp.get("/")
@login_required
def index():
    user = uid()
    return render_template(
        "dashboard.html",
        stats=_stats(),
        upcoming=db.query("SELECT * FROM v_upcoming_interviews WHERE user_id = %s "
                          "ORDER BY start_at LIMIT 5", (user,)),
        overdue=db.query("SELECT * FROM v_overdue_reminders WHERE user_id = %s "
                         "ORDER BY due_at LIMIT 5", (user,)),
        stale=db.query("SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s "
                       "ORDER BY days_inactive DESC LIMIT 5", (user, current_app.config["STALE_DAYS"])),
        by_channel=db.query("SELECT channel, applications, response_rate_pct, interview_rate_pct "
                            "FROM v_success_by_channel WHERE user_id = %s ORDER BY applications DESC",
                            (user,)),
    )


@bp.get("/api/dashboard")
@login_required
def api_dashboard():
    """The same numbers as JSON, so the charts refresh after a Kanban drag."""
    return jsonify(ok=True, **_stats())
