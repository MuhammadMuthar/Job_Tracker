"""C. Jobs: search, recommendations, detail, save, apply (13.3 C1-C8)."""
from flask import Blueprint, current_app, redirect, render_template, request, url_for

import db
import forms
from core import done, login_required, recommendations, uid

bp = Blueprint("jobs", __name__)


def _arg_int(name: str) -> int | None:
    value = request.args.get(name, "").strip()
    return int(value) if value.isdigit() else None


@bp.get("/jobs")
@login_required
def search():
    size = current_app.config["PAGE_SIZE"]
    page = max(_arg_int("page") or 1, 1)
    q = request.args.get("q", "").strip() or None
    min_salary = request.args.get("min_salary_usd", "").replace(",", "").strip()
    rows = db.call_sets(
        "sp_search_jobs", uid(), q, _arg_int("work_mode"), _arg_int("level"), _arg_int("type"),
        _arg_int("location"), int(min_salary) if min_salary.isdigit() else None, page, size,
    )[0]
    has_next = len(rows) > size                 # the procedure returns size + 1 rows (C12)
    return render_template("jobs/search.html", jobs=rows[:size], page=page, has_next=has_next,
                           args=request.args)


@bp.get("/jobs/recommended")
@login_required
def recommended():
    return render_template("jobs/recommended.html", jobs=recommendations(uid()))


@bp.get("/jobs/<int:job_id>")
@login_required
def detail(job_id: int):
    user = uid()
    job = db.query_one("SELECT * FROM v_job_search WHERE job_id = %s", (job_id,))
    if job is None:
        # A closed posting is still shown: the user may have applied to it.
        job = db.query_one(
            "SELECT jp.job_id, jp.title, c.company_id, c.name AS company_name, jp.posted_date, "
            "jp.expiry_date, jp.source_url, jp.closed_at FROM job_postings jp "
            "JOIN companies c ON c.company_id = jp.company_id WHERE jp.job_id = %s", (job_id,))
        if job is None:
            return render_template("error.html", code=404, message="Job not found."), 404
    description = db.scalar("SELECT description FROM job_postings WHERE job_id = %s", (job_id,))
    skills = db.query("SELECT * FROM v_user_job_skill_gap WHERE user_id = %s AND job_id = %s "
                      "ORDER BY is_required DESC, i_have_it, skill_name", (user, job_id))
    match = db.query_one("SELECT * FROM v_user_job_match WHERE user_id = %s AND job_id = %s",
                         (user, job_id))
    saved = db.query_one("SELECT note FROM v_saved_jobs WHERE user_id = %s AND job_id = %s",
                         (user, job_id))
    application = db.query_one("SELECT application_id, status_label, status_color FROM "
                               "v_application_overview WHERE user_id = %s AND job_id = %s",
                               (user, job_id))
    return render_template("jobs/detail.html", job=job, description=description, skills=skills,
                           match=match, saved=saved, application=application)


@bp.post("/jobs/<int:job_id>/save")
@login_required
def save(job_id: int):
    db.call("sp_save_job", uid(), job_id, forms.text("note"))
    return done("Job saved.")


@bp.post("/jobs/<int:job_id>/unsave")
@login_required
def unsave(job_id: int):
    db.call("sp_unsave_job", uid(), job_id)
    return done("Removed from saved jobs.")


@bp.get("/saved")
@login_required
def saved():
    rows = db.query("SELECT * FROM v_saved_jobs WHERE user_id = %s ORDER BY saved_at DESC", (uid(),))
    return render_template("jobs/saved.html", jobs=rows)


@bp.get("/jobs/<int:job_id>/apply")
@login_required
def apply(job_id: int):
    user = uid()
    job = db.query_one("SELECT job_id, title, company_name FROM v_job_search WHERE job_id = %s",
                       (job_id,))
    if job is None:
        return render_template("error.html", code=404, message="This job is closed or does not exist."), 404
    resumes = db.call_sets("sp_get_profile", user)[3]
    contacts = db.query("SELECT contact_id, full_name, company_name FROM v_user_contacts "
                        "WHERE user_id = %s ORDER BY full_name", (user,))
    return render_template("jobs/apply.html", job=job, resumes=resumes, contacts=contacts)


@bp.post("/jobs/<int:job_id>/apply")
@login_required
def apply_post(job_id: int):
    application_id = db.call_out(
        "sp_apply_to_job", uid(), job_id, forms.integer("resume_id"), forms.integer("channel_id"),
        forms.integer("referral_contact_id"), forms.day("applied_date"), forms.integer("priority"),
        forms.text("cover_letter"), forms.text("notes"),
    )
    return done("Application saved. A follow-up reminder was added for next week.",
                "applications.detail", application_id=application_id)
