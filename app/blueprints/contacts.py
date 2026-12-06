"""F7-F9. Contacts (people: referrers, recruiters, interviewers)."""
from flask import Blueprint, render_template, request

import db
import forms
from core import done, login_required, uid

bp = Blueprint("contacts", __name__)


@bp.get("/contacts")
@login_required
def index():
    q = request.args.get("q", "").strip()
    rows = db.query("SELECT * FROM v_user_contacts WHERE user_id = %s "
                    "AND (%s = '' OR full_name LIKE CONCAT('%%', %s, '%%')) ORDER BY full_name",
                    (uid(), q, q))
    return render_template("contacts.html", contacts=rows, q=q)


def _save(contact_id: int | None):
    db.call_out("sp_save_contact", uid(), contact_id, forms.integer("company_id"), forms.text("full_name"),
                forms.text("job_title"), forms.text("email"), forms.text("phone"),
                forms.text("linkedin_url"), forms.text("notes"))
    return done("Contact saved.", "contacts.index")


@bp.post("/contacts")
@login_required
def create():
    return _save(None)


@bp.post("/contacts/<int:contact_id>")
@login_required
def update(contact_id: int):
    return _save(contact_id)


@bp.post("/contacts/<int:contact_id>/delete")
@login_required
def delete(contact_id: int):
    db.call("sp_delete_contact", uid(), contact_id)
    return done("Contact deleted. Past referrals still show the name.", "contacts.index")
