"""G. Profile, preferences, skills, resumes, password, deactivation (13.3 G1-G10)."""
import uuid
from pathlib import Path

from flask import (Blueprint, current_app, redirect, render_template, request, send_file, session,
                   url_for)
from werkzeug.security import check_password_hash, generate_password_hash

import db
import forms
from blueprints.auth import MIN_PASSWORD
from core import done, forget_recommendations, login_required, uid

bp = Blueprint("profile", __name__)
TABS = ("profile", "preferences", "skills", "resumes", "security")


def _profile() -> dict:
    me, prefs, skills, resumes = db.call_sets("sp_get_profile", uid())
    return {"me": me[0], "prefs": prefs[0], "skills": skills, "resumes": resumes}


@bp.get("/profile")
@login_required
def index():
    tab = request.args.get("tab", "profile")
    return render_template("profile.html", tab=tab if tab in TABS else "profile", **_profile())


@bp.post("/profile")
@login_required
def update():
    db.call("sp_update_profile", uid(), forms.text("full_name"), forms.text("phone"),
            forms.text("university"), forms.text("degree"), forms.integer("graduation_year"),
            forms.integer("location_id"), forms.text("timezone"))
    me = _profile()["me"]
    session["full_name"], session["timezone"] = me["full_name"], me["timezone"]
    return done("Profile saved.", "profile.index", tab="profile")


@bp.post("/profile/preferences")
@login_required
def preferences():
    db.call("sp_set_preferences", uid(), forms.decimal("desired_salary_min"), forms.text("currency_code"),
            forms.integer("pay_period_id"), forms.integer("preferred_location_id"),
            forms.integer("work_mode_id"), forms.integer("employment_type_id"),
            forms.integer("experience_level_id"), forms.boolean("willing_to_relocate"))
    forget_recommendations(uid())
    return done("Preferences saved. Your recommendations will use them.", "profile.index", tab="preferences")


@bp.post("/profile/skills")
@login_required
def add_skill():
    skill_id = forms.integer("skill_id")
    if skill_id is None:
        raise forms.BadInput("Choose a skill from the list.")
    db.call("sp_set_user_skill", uid(), skill_id, forms.integer("proficiency"),
            forms.decimal("years_experience"))
    forget_recommendations(uid())
    return done("Skill saved.", "profile.index", tab="skills")


@bp.post("/profile/skills/<int:skill_id>/delete")
@login_required
def remove_skill(skill_id: int):
    db.call("sp_remove_user_skill", uid(), skill_id)
    forget_recommendations(uid())
    return done("Skill removed.", "profile.index", tab="skills")


# ---- resumes -------------------------------------------------------------------
@bp.post("/resumes")
@login_required
def upload_resume():
    file = request.files.get("file")
    if not file or not file.filename:
        raise forms.BadInput("Choose a PDF file.")
    head = file.stream.read(5)
    file.stream.seek(0)
    if not file.filename.lower().endswith(".pdf") or head != b"%PDF-":
        raise forms.BadInput("Only PDF files can be uploaded.")
    # The uploaded name is thrown away: the stored name is random (13.7 item 3).
    rel = Path("uploads") / str(uid()) / f"{uuid.uuid4().hex}.pdf"
    target = Path(current_app.config["UPLOAD_FOLDER"]).parent / rel
    target.parent.mkdir(parents=True, exist_ok=True)
    file.save(target)
    try:
        db.call_out("sp_add_resume", uid(), forms.text("title"), forms.text("version_label"),
                    rel.as_posix(), forms.boolean("make_default"))
    except db.DbError:
        target.unlink(missing_ok=True)          # no row, so no file either
        raise
    return done("Resume uploaded.", "profile.index", tab="resumes")


def _my_resume(resume_id: int) -> dict | None:
    """Only the user's own, live resumes: the path never comes from the request."""
    return next((r for r in _profile()["resumes"] if r["resume_id"] == resume_id), None)


@bp.get("/resumes/<int:resume_id>/download")
@login_required
def download_resume(resume_id: int):
    resume = _my_resume(resume_id)
    path = Path(current_app.config["UPLOAD_FOLDER"]).parent / resume["file_path"] if resume else None
    if not path or not path.is_file():
        return render_template("error.html", code=404, message="Resume not found."), 404
    name = f"{resume['title']} {resume['version_label'] or ''}".strip().replace("/", "-") + ".pdf"
    return send_file(path, mimetype="application/pdf", as_attachment=True, download_name=name)


@bp.post("/resumes/<int:resume_id>/default")
@login_required
def default_resume(resume_id: int):
    db.call("sp_set_default_resume", uid(), resume_id)
    return done("Default resume changed.", "profile.index", tab="resumes")


@bp.post("/resumes/<int:resume_id>/delete")
@login_required
def delete_resume(resume_id: int):
    db.call("sp_delete_resume", uid(), resume_id)
    return done("Resume deleted. Applications that used it still show it.", "profile.index", tab="resumes")


# ---- password and account --------------------------------------------------------
def _check_current_password(field: str) -> None:
    email = _profile()["me"]["email"]
    row = db.call_sets("sp_get_login", email)[0]
    if not row or not check_password_hash(row[0]["password_hash"], request.form.get(field, "")):
        raise forms.BadInput("The current password is wrong.")


@bp.post("/profile/password")
@login_required
def change_password():
    _check_current_password("current")
    new = request.form.get("new", "")
    if len(new) < MIN_PASSWORD:
        raise forms.BadInput(f"Use a password of at least {MIN_PASSWORD} characters.")
    if new != request.form.get("confirm", ""):
        raise forms.BadInput("The two new passwords are not the same.")
    db.call("sp_change_password", uid(), generate_password_hash(new))
    return done("Password changed.", "profile.index", tab="security")


@bp.post("/profile/deactivate")
@login_required
def deactivate():
    if request.form.get("confirm_text") != "DELETE":
        raise forms.BadInput("Type DELETE to confirm.")
    _check_current_password("password")
    db.call("sp_deactivate_account", uid())
    session.clear()
    return done("Your account is closed. Your data will be erased in 30 days.", "auth.login")
