"""F4-F6. Reminders."""
from flask import Blueprint, render_template, request

import db
import forms
from core import done, login_required, uid

bp = Blueprint("reminders", __name__)

STATES = {   # tab -> reminder_state values of v_reminders
    "upcoming": ("upcoming", "due_today"),
    "overdue": ("overdue",),
    "done": ("done",),
}


@bp.get("/reminders")
@login_required
def index():
    tab = request.args.get("state", "upcoming")
    tab = tab if tab in STATES else "upcoming"
    states = STATES[tab] + ("",) * (2 - len(STATES[tab]))       # always two parameters
    # Static SQL: done reminders newest first, the others soonest first.
    rows = db.query("SELECT * FROM v_reminders WHERE user_id = %s AND reminder_state IN (%s, %s) "
                    "ORDER BY CASE WHEN %s = 'done' THEN due_at END DESC, due_at LIMIT 200",
                    (uid(), *states, tab))
    apps = db.query("SELECT application_id, title, company_name FROM v_application_overview "
                    "WHERE user_id = %s AND status_outcome = 'in_progress' ORDER BY company_name",
                    (uid(),))
    return render_template("reminders.html", reminders=rows, tab=tab, apps=apps)


@bp.post("/reminders")
@login_required
def add():
    db.call_out("sp_add_reminder", uid(), forms.integer("application_id"), forms.integer("interview_id"),
                forms.text("reminder_type") or "custom", forms.text("title"), forms.local_datetime("due_at"))
    return done("Reminder added.")


@bp.post("/reminders/<int:reminder_id>/complete")
@login_required
def complete(reminder_id: int):
    db.call("sp_complete_reminder", uid(), reminder_id)
    return done("Done. Nice work.")


@bp.post("/reminders/<int:reminder_id>/delete")
@login_required
def delete(reminder_id: int):
    db.call("sp_delete_reminder", uid(), reminder_id)
    return done("Reminder deleted.")
