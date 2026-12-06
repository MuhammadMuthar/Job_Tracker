"""A. Account: register, log in, log out (13.3 A1-A5)."""
from flask import Blueprint, flash, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

import db
import forms
from core import start_session
from extensions import limiter

bp = Blueprint("auth", __name__)

MIN_PASSWORD = 10
LOGIN_FAILED = "Wrong email or password."      # one message for every failure (A4)


@bp.get("/register")
def register():
    return render_template("auth/register.html")


@bp.post("/register")
@limiter.limit("10 per hour")           # open registration on the public internet
def register_post():
    password = request.form.get("password", "")
    if len(password) < MIN_PASSWORD:
        raise forms.BadInput(f"Use a password of at least {MIN_PASSWORD} characters.")
    if password != request.form.get("confirm", ""):
        raise forms.BadInput("The two passwords are not the same.")
    # The hash is made HERE because a plain password must never reach the
    # database (not even its log). werkzeug's default is scrypt.
    user_id = db.call_out("sp_register_user", forms.text("full_name"), forms.text("email"),
                          generate_password_hash(password))
    row = db.call_sets("sp_get_login", forms.text("email"))[0][0]
    start_session(row)
    db.call("sp_record_login", user_id)
    flash("Welcome! Add your skills so job matching can work for you.", "success")
    return redirect(url_for("profile.index", tab="skills"))


@bp.get("/login")
def login():
    if "user_id" in session:
        return redirect(url_for("dashboard.index"))
    return render_template("auth/login.html")


@bp.post("/login")
@limiter.limit("10 per minute")
def login_post():
    email = forms.text("email") or ""
    rows = db.call_sets("sp_get_login", email)[0]
    row = rows[0] if rows else None
    # Same message whether the e-mail is unknown, the password wrong, or the
    # account deactivated: nobody can learn which e-mails are registered.
    if not row or not row["is_active"] or not check_password_hash(row["password_hash"],
                                                                 request.form.get("password", "")):
        forms.remember_form()
        flash(LOGIN_FAILED, "danger")
        return redirect(url_for("auth.login"))
    start_session(row)
    db.call("sp_record_login", row["user_id"])
    target = request.args.get("next", "")
    # Only a local path: never redirect to another site after login.
    return redirect(target if target.startswith("/") and not target.startswith("//")
                    else url_for("dashboard.index"))


@bp.post("/logout")
def logout():
    session.clear()
    flash("You have been logged out.", "info")
    return redirect(url_for("auth.login"))
