"""D. Applications: board, detail, status, edit, delete/restore, stale list (13.3 D1-D8),
plus the forms on the detail page: schedule an interview (E1), record and answer an offer (F1, F2)."""
from flask import Blueprint, current_app, jsonify, render_template, request, url_for

import db
import forms
from core import allowed_moves, done, login_required, lookups, uid

bp = Blueprint("applications", __name__)

# One static statement for every sort and filter: the user's choice travels as
# a parameter into CASE expressions, so no SQL text is ever built from input.
BOARD_SQL = """
SELECT * FROM v_application_overview
 WHERE user_id = %(user)s
   AND (%(status)s IS NULL OR status_id = %(status)s)
 ORDER BY CASE WHEN %(sort)s = 'company'  THEN company_name     END,
          CASE WHEN %(sort)s = 'company'  THEN title            END,
          CASE WHEN %(sort)s = 'applied'  THEN applied_date     END DESC,
          CASE WHEN %(sort)s = 'activity' THEN last_activity_at END DESC,
          priority DESC, last_activity_at DESC, application_id DESC"""
SORTS = ("priority", "applied", "activity", "company")


@bp.get("/applications")
@login_required
def board():
    user = uid()
    view = "list" if request.args.get("view") == "list" else "board"
    sort = request.args.get("sort", "priority")
    sort = sort if sort in SORTS else "priority"
    status = request.args.get("status", "")
    apps = db.query(BOARD_SQL, {"user": user, "sort": sort,
                                "status": int(status) if status.isdigit() else None})
    columns = {s["status_id"]: [] for s in lookups()["statuses"]}
    for a in apps:
        columns.setdefault(a["status_id"], []).append(a)
    moves: dict[int, list[int]] = {}
    for t in lookups()["transitions"]:
        moves.setdefault(t["from_status_id"], []).append(t["to_status_id"])
    return render_template("applications/board.html", view=view, apps=apps, columns=columns,
                           moves=moves, sort=sort, status=status)


@bp.get("/applications/<int:application_id>")
@login_required
def detail(application_id: int):
    user = uid()
    header, timeline, interviews, offer, reminders = db.call_sets(
        "sp_get_application_detail", user, application_id)
    app_row = header[0]
    skills = db.query("SELECT * FROM v_user_job_skill_gap WHERE user_id = %s AND job_id = %s "
                      "ORDER BY is_required DESC, i_have_it, skill_name", (user, app_row["job_id"]))
    contacts = db.query("SELECT contact_id, full_name FROM v_user_contacts WHERE user_id = %s "
                        "ORDER BY full_name", (user,))
    resumes = db.call_sets("sp_get_profile", user)[3]
    return render_template("applications/detail.html", app=app_row, timeline=timeline,
                           interviews=interviews, offer=offer[0] if offer else None,
                           reminders=reminders, skills=skills, contacts=contacts, resumes=resumes,
                           moves=allowed_moves(app_row["status_id"]))


def _change_status(application_id: int, status_id: int | None, note: str | None, changed_at) -> None:
    if status_id is None:
        raise forms.BadInput("Choose a status.")
    db.call("sp_change_application_status", uid(), application_id, status_id, note, changed_at)


@bp.post("/api/applications/<int:application_id>/status")
@login_required
def api_status(application_id: int):
    """Kanban drop (SortableJS). An illegal move returns 409 with the trigger's message."""
    body = request.get_json(silent=True) or {}
    try:
        status_id = int(body.get("status_id"))
    except (TypeError, ValueError):
        raise forms.BadInput("Choose a status.") from None
    _change_status(application_id, status_id, (body.get("note") or "").strip() or None, None)
    row = db.query_one("SELECT * FROM v_application_overview WHERE user_id = %s AND application_id = %s",
                       (uid(), application_id))
    return jsonify(ok=True, application=row)


@bp.post("/applications/<int:application_id>/status")
@login_required
def status(application_id: int):
    _change_status(application_id, forms.integer("status_id"), forms.text("note"),
                   forms.local_datetime("changed_at"))
    return done("Status updated.", "applications.detail", application_id=application_id)


@bp.post("/applications/<int:application_id>/edit")
@login_required
def edit(application_id: int):
    db.call("sp_update_application", uid(), application_id, forms.integer("resume_id"),
            forms.integer("channel_id"), forms.integer("referral_contact_id"), forms.day("applied_date"),
            forms.integer("priority"), forms.text("cover_letter"), forms.text("notes"))
    return done("Application updated.", "applications.detail", application_id=application_id)


@bp.post("/applications/<int:application_id>/delete")
@login_required
def delete(application_id: int):
    db.call("sp_delete_application", uid(), application_id)
    # The flash carries an Undo button that POSTs to restore (13.3 D6).
    return done(f"Application deleted.|undo:{url_for('applications.restore', application_id=application_id)}",
                "applications.board")


@bp.post("/applications/<int:application_id>/restore")
@login_required
def restore(application_id: int):
    db.call("sp_restore_application", uid(), application_id)
    return done("Application restored.", "applications.detail", application_id=application_id)


@bp.get("/applications/stale")
@login_required
def stale():
    days = request.args.get("days", "")
    days = int(days) if days.isdigit() else current_app.config["STALE_DAYS"]
    rows = db.query("SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s "
                    "ORDER BY days_inactive DESC", (uid(), days))
    return render_template("applications/stale.html", apps=rows, days=days)


# ---- forms on the detail page -------------------------------------------------
@bp.post("/applications/<int:application_id>/interviews")
@login_required
def schedule_interview(application_id: int):
    db.call_out("sp_schedule_interview", uid(), application_id, forms.integer("interview_type_id"),
                forms.text("mode"), forms.local_datetime("scheduled_at"), forms.integer("duration_minutes"),
                forms.text("location_or_link"), forms.id_list_json("interviewer_ids"))
    return done("Interview scheduled. A preparation reminder was added for the day before.",
                "applications.detail", application_id=application_id)


@bp.post("/applications/<int:application_id>/offer")
@login_required
def record_offer(application_id: int):
    db.call_out("sp_record_offer", uid(), application_id, forms.decimal("base_salary"),
                forms.text("currency_code"), forms.integer("pay_period_id"), forms.decimal("signing_bonus"),
                forms.decimal("annual_bonus_pct"), forms.text("equity_description"),
                forms.text("benefits_summary"), forms.day("received_date"), forms.day("start_date"),
                forms.day("response_deadline"))
    return done("Offer saved.", "applications.detail", application_id=application_id)


@bp.post("/applications/<int:application_id>/offer/respond")
@login_required
def respond_offer(application_id: int):
    accept = request.form.get("accept")
    if accept not in {"0", "1"}:
        raise forms.BadInput("Choose accept or decline.")
    db.call("sp_respond_to_offer", uid(), application_id, accept == "1", forms.text("note"))
    return done("Congratulations!" if accept == "1" else "Offer declined.",
                "applications.detail", application_id=application_id)
