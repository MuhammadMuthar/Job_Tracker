"""E. Interviews and the calendar (13.3 E2-E6). Scheduling (E1) is on the application page."""
from datetime import datetime, timezone

from flask import Blueprint, jsonify, render_template, request, url_for

import db
import forms
from core import done, login_required, uid

bp = Blueprint("interviews", __name__)


@bp.post("/interviews/<int:interview_id>/edit")
@login_required
def edit(interview_id: int):
    db.call("sp_update_interview", uid(), interview_id, forms.integer("interview_type_id"),
            forms.text("mode"), forms.local_datetime("scheduled_at"), forms.integer("duration_minutes"),
            forms.text("location_or_link"))
    return done("Interview updated. Its preparation reminder moved with it.")


@bp.post("/interviews/<int:interview_id>/interviewers")
@login_required
def interviewers(interview_id: int):
    db.call("sp_set_interview_contacts", uid(), interview_id, forms.id_list_json("interviewer_ids"))
    return done("Interviewers updated.")


@bp.post("/interviews/<int:interview_id>/outcome")
@login_required
def outcome(interview_id: int):
    db.call("sp_record_interview_outcome", uid(), interview_id, forms.text("outcome"),
            forms.text("feedback"))
    # The status is NOT changed (a failed round 1 is not always a rejection);
    # the page suggests the next move instead.
    return done("Outcome saved. Update the application status if this changes it.")


@bp.get("/calendar")
@login_required
def calendar():
    return render_template("calendar.html")


def _parse_range(name: str, default: datetime) -> datetime:
    """FullCalendar sends ISO strings with an offset; the database compares in UTC."""
    raw = request.args.get(name, "")
    try:
        value = datetime.fromisoformat(raw.replace("Z", "+00:00"))
    except ValueError:
        return default
    if value.tzinfo is None:
        value = value.replace(tzinfo=forms.user_tz())
    return value.astimezone(timezone.utc).replace(tzinfo=None)


def _iso_local(value: datetime) -> str:
    return value.replace(tzinfo=timezone.utc).astimezone(forms.user_tz()).isoformat()


@bp.get("/api/calendar")
@login_required
def api_calendar():
    user = uid()
    now = datetime.now(timezone.utc).replace(tzinfo=None)
    start = _parse_range("start", now.replace(day=1))
    end = _parse_range("end", now.replace(day=28))
    events = []
    for i in db.query("SELECT * FROM v_interview_calendar WHERE user_id = %s "
                      "AND start_at < %s AND end_at >= %s ORDER BY start_at", (user, end, start)):
        events.append({
            "id": f"i{i['interview_id']}",
            "title": i["event_title"],
            "start": _iso_local(i["start_at"]), "end": _iso_local(i["end_at"]),
            "url": url_for("applications.detail", application_id=i["application_id"]),
            # Colour comes from the stylesheet (theme-aware): jt-ev-* classes in app.css.
            "classNames": ["jt-ev-muted" if i["outcome"] in ("cancelled", "no_show") else "jt-ev-interview"],
            "extendedProps": {"kind": "interview", "mode": i["mode"], "outcome": i["outcome"],
                              "interviewers": i["interviewers"]},
        })
    for r in db.query("SELECT * FROM v_reminders WHERE user_id = %s AND completed_at IS NULL "
                      "AND due_at >= %s AND due_at < %s ORDER BY due_at", (user, start, end)):
        events.append({
            "id": f"r{r['reminder_id']}",
            "title": "Reminder: " + r["title"],
            "start": _iso_local(r["due_at"]),
            "allDay": False,
            "url": url_for("applications.detail", application_id=r["application_id"])
            if r["application_id"] else url_for("reminders.index"),
            "classNames": ["jt-ev-overdue" if r["reminder_state"] == "overdue" else "jt-ev-reminder"],
            "extendedProps": {"kind": "reminder"},
        })
    return jsonify(events)
