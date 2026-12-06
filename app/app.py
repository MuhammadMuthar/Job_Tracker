"""
Job Application & Employment Tracker: the Flask application.

    flask run                    development server (FLASK_APP=app.py in .env)
    flask check-db               connection, TLS and EXECUTE rights in one second (13.3 J2)
    flask housekeeping           scheduler-off fallback + orphan resume files (13.3 J1)
    flask reload-lookups         after an import (13.6)

One blueprint per screen group of the API contract (13_api_contract.md, 13.3).
Every route calls exactly what the contract says, and nothing else.
"""
from __future__ import annotations

import functools
import logging
import time
from pathlib import Path

import click
import mysql.connector
from flask import Flask
import core
import db
from extensions import csrf, limiter


def create_app(config_object: object | None = None) -> Flask:
    app = Flask(__name__)
    if config_object is None:
        from config import Config
        config_object = Config
    app.config.from_object(config_object)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    db.init_pool(app.config["DB"], app.config["DB_POOL_SIZE"])
    Path(app.config["UPLOAD_FOLDER"]).mkdir(parents=True, exist_ok=True)
    csrf.init_app(app)
    limiter.init_app(app)
    core.register(app)

    if app.config.get("TRUST_PROXY"):
        # Behind Railway's proxy: without this every visitor looks like the proxy's
        # address (one shared rate-limit bucket) and request.is_secure is False.
        from werkzeug.middleware.proxy_fix import ProxyFix
        app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)

    @app.get("/healthz")
    @limiter.exempt
    def healthz():                      # for the host's health check; touches no database
        return "ok", 200

    @app.after_request
    def _security_headers(resp):
        resp.headers.setdefault("X-Content-Type-Options", "nosniff")
        resp.headers.setdefault("X-Frame-Options", "DENY")
        resp.headers.setdefault("Referrer-Policy", "same-origin")
        if app.config.get("SESSION_COOKIE_SECURE"):
            resp.headers.setdefault("Strict-Transport-Security", "max-age=31536000")
        return resp

    from blueprints import (api, applications, auth, contacts, dashboard, insights, interviews,
                            jobs, offers, profile, reminders)
    for bp in (auth.bp, dashboard.bp, jobs.bp, applications.bp, interviews.bp, offers.bp,
               reminders.bp, contacts.bp, profile.bp, insights.bp, api.bp):
        app.register_blueprint(bp)

    _register_cli(app)
    return app


# What to do about the database errors a CLI command can meet (shown instead of a
# traceback). The run guide's troubleshooting table (Deliverable 17) lists the same.
_CLI_HINTS = {
    1045: "wrong user or password: check the user and password lines in .env "
          "(put the password in single quotes).",
    1049: "unknown database: check DB_NAME in .env.",
    1044: "this account has no rights on DB_NAME: run sql/07_security.sql on THIS database.",
    1142: "missing rights: run sql/07_security.sql on this database (the accounts' rights "
          "belong to the database it was last run on).",
    1370: "missing EXECUTE rights: run sql/07_security.sql again (re-running 03, 05 or 06 drops them).",
    2003: "cannot reach DB_HOST:DB_PORT: is the server running, and are host and port right?",
    2005: "unknown host: check DB_HOST in .env.",
    2026: "TLS failed: check DB_SSL_CA, or that the server has TLS turned on.",
    3159: "the server requires TLS: leave the connection encrypted.",
}


def _cli_errors(f):
    """Turn a database error in a CLI command into one clear line and exit code 1."""
    @functools.wraps(f)
    def wrapper(*args, **kwargs):
        try:
            return f(*args, **kwargs)
        except (db.DbError, mysql.connector.Error) as err:
            code = getattr(err, "code", None) or getattr(err, "errno", None)
            text = getattr(err, "db_message", None) or getattr(err, "msg", None) or str(err)
            raise click.ClickException(f"MySQL error {code}: {text}\n  -> "
                                       + _CLI_HINTS.get(code, "see the troubleshooting table in RUN_GUIDE.md."))
    return wrapper


def _register_cli(app: Flask) -> None:
    @app.cli.command("check-db")
    @_cli_errors
    def check_db():
        """Check the connection, TLS and the app account's rights."""
        cipher = db.query("SHOW SESSION STATUS LIKE 'Ssl_cipher'")[0]["Value"]
        db.call("sp_get_login", "nobody@example.invalid")
        version = db.scalar("SELECT VERSION()")
        click.echo(f"OK: MySQL {version}, TLS cipher {cipher or 'NONE (!)'}, EXECUTE rights work.")
        if not cipher:
            raise click.ClickException("The connection is not encrypted.")

    @app.cli.command("reload-lookups")
    def reload_lookups():
        """Forget the cached lookup lists (after an import)."""
        core.reload_lookups()
        click.echo("Lookups will be reloaded on the next request.")

    @app.cli.command("housekeeping")
    @click.option("--dry-run", is_flag=True, help="Skip the database jobs and only LIST orphan files.")
    @_cli_errors
    def housekeeping(dry_run: bool):
        """Run the three database jobs, then delete resume files no row points to."""
        if not app.config["JOBS_DB_PASSWORD"]:
            raise click.ClickException("JOBS_DB_PASSWORD is not set in .env")
        jobs_db = dict(app.config["DB"], user=app.config["JOBS_DB_USER"],
                       password=app.config["JOBS_DB_PASSWORD"])
        cnx = db.one_off_connection(jobs_db)
        try:
            cur = cnx.cursor()
            if dry_run:
                click.echo("Dry run: database jobs skipped.")
            else:
                cur.callproc("sp_run_housekeeping")
                res = next(cur.stored_results())
                summary = dict(zip([d[0] for d in res.description], res.fetchone()))
                click.echo("Database jobs: " + ", ".join(f"{k}={v}" for k, v in summary.items()))
            cur.callproc("sp_job_list_resume_files")
            in_use = {row[0] for res in cur.stored_results() for row in res.fetchall()}
        finally:
            cnx.close()

        # A file is an orphan when no resume row points to it AND it is older than
        # one day (a file saved a moment before its sp_add_resume commits is not).
        base = Path(app.config["UPLOAD_FOLDER"])
        cutoff = time.time() - 86400
        removed = 0
        for path in base.rglob("*.pdf"):
            rel = path.relative_to(base.parent).as_posix()          # "uploads/<uid>/<name>.pdf"
            if rel not in in_use and path.stat().st_mtime < cutoff:
                click.echo(("would delete " if dry_run else "deleting ") + rel)
                if not dry_run:
                    path.unlink()
                removed += 1
        click.echo(f"Orphan resume files: {removed} {'found' if dry_run else 'deleted'}.")


if __name__ == "__main__":
    create_app().run(debug=True)
