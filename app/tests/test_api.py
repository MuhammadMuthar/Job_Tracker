"""Deliverable 15: the parts of the app that do not render a page."""
import db
from tests.conftest import DEMO_EMAIL, login


def open_job_id():
    return db.scalar("SELECT job_id FROM v_job_search ORDER BY posted_date DESC, job_id DESC LIMIT 1")


def test_login_wrong_password_gives_one_generic_message(client):
    r = login(client, DEMO_EMAIL, "wrong-password")
    assert r.status_code == 302 and r.headers["Location"].endswith("/login")
    with client.session_transaction() as s:
        assert "user_id" not in s
        assert s["_flashes"][0][1] == "Wrong email or password."


def test_login_unknown_email_gives_the_same_message(client):
    login(client, "nobody@example.invalid", "whatever-password")
    with client.session_transaction() as s:
        assert s["_flashes"][0][1] == "Wrong email or password."


def test_login_sets_the_session_from_the_database(demo):
    with demo.session_transaction() as s:
        assert s["user_id"] and s["full_name"].startswith("Ayesha")
        assert "password_hash" not in s


def test_pages_need_login(client):
    assert client.get("/applications").status_code == 302
    r = client.get("/api/dashboard")
    assert r.status_code == 401 and r.json["ok"] is False


def test_dashboard_json_has_the_four_sets(demo):
    j = demo.get("/api/dashboard").json
    assert j["ok"] and j["kpi"]["total_applications"] > 0
    assert len(j["weekly"]) == 12 and len(j["funnel"]) == 5


def test_autocomplete_is_prefix_and_escapes_wildcards(demo):
    assert all(r["text"].lower().startswith("py") for r in demo.get("/api/skills?q=py").json)
    assert demo.get("/api/skills?q=%25").json == []          # "%" is a character, not "everything"


def test_calendar_feed_is_iso_with_offsets(demo):
    events = demo.get("/api/calendar?start=2020-01-01T00:00:00Z&end=2030-01-01T00:00:00Z").json
    assert events and all("T" in e["start"] and ("+" in e["start"] or "Z" in e["start"]) for e in events)


def test_kanban_illegal_move_returns_409_with_the_trigger_message(fresh):
    job = open_job_id()
    r = fresh.post(f"/jobs/{job}/apply", data={"priority": "3"})
    assert r.status_code == 302
    app_id = int(r.headers["Location"].rsplit("/", 1)[1])
    accepted = 6
    r = fresh.post(f"/api/applications/{app_id}/status", json={"status_id": accepted})
    assert r.status_code == 409
    assert r.json == {"ok": False, "code": 5001,
                      "message": "Cannot move an application from Applied to Accepted."}
    r = fresh.post(f"/api/applications/{app_id}/status", json={"status_id": 2})   # Screening: legal
    assert r.status_code == 200 and r.json["application"]["status_code"] == "screening"


def test_another_users_application_looks_missing(fresh, app):
    other = db.scalar("SELECT application_id FROM v_application_overview ORDER BY application_id LIMIT 1")
    r = fresh.post(f"/api/applications/{other}/status", json={"status_id": 2})
    assert r.status_code == 404 and r.json["code"] == 5021


def test_duplicate_application_message_comes_from_the_database(fresh):
    job = open_job_id()
    fresh.post(f"/jobs/{job}/apply", data={})
    r = fresh.post(f"/jobs/{job}/apply", data={}, headers={"Referer": "http://localhost/jobs"})
    assert r.status_code == 302
    with fresh.session_transaction() as s:
        category, message = s["_flashes"][-1]
        assert category == "danger" and message.startswith("You have already applied to this job")


def test_bad_shape_is_caught_before_the_database(fresh):
    r = fresh.post("/api/applications/1/status", json={"status_id": "abc"})
    assert r.status_code == 422 and r.json["message"] == "Choose a status."


def test_csrf_is_enforced(app):
    app.config["WTF_CSRF_ENABLED"] = True
    try:
        r = app.test_client().post("/login", data={"email": DEMO_EMAIL, "password": "x"})
        assert r.status_code == 400                                   # no token: refused
    finally:
        app.config["WTF_CSRF_ENABLED"] = False


def test_csv_export_is_mine_only(demo):
    r = demo.get("/insights/export.csv")
    assert r.status_code == 200 and r.mimetype == "text/csv"
    lines = r.data.decode().strip().splitlines()
    with demo.session_transaction() as s:
        mine = db.scalar("SELECT COUNT(*) FROM v_application_outcomes WHERE user_id = %s", (s["user_id"],))
    assert len(lines) == mine + 1


def test_housekeeping_cli(app):
    """Runs as jt_jobs: the three jobs, then the orphan-file scan (dry run first)."""
    runner = app.test_cli_runner()
    dry = runner.invoke(args=["housekeeping", "--dry-run"])
    assert dry.exit_code == 0, dry.output
    assert "database jobs skipped" in dry.output and "Orphan resume files: 0 found" in dry.output
    real = runner.invoke(args=["housekeeping"])
    assert real.exit_code == 0, real.output
    assert "Database jobs: started_at_utc=" in real.output


def test_housekeeping_deletes_only_old_orphan_files(app, fresh):
    import os
    import time
    from pathlib import Path
    base = Path(app.config["UPLOAD_FOLDER"])
    orphan = base / "999999" / "orphan.pdf"
    orphan.parent.mkdir(parents=True, exist_ok=True)
    orphan.write_bytes(b"%PDF-1.4 orphan")
    young = base / "999999" / "just-uploaded.pdf"
    young.write_bytes(b"%PDF-1.4 young")
    two_days_ago = time.time() - 2 * 86400
    os.utime(orphan, (two_days_ago, two_days_ago))
    # A real upload through the app: its row exists, so its file must survive.
    r = fresh.post("/resumes", data={"title": "Py CV", "file": (__import__("io").BytesIO(b"%PDF-1.4 cv"), "cv.pdf")},
                   content_type="multipart/form-data")
    assert r.status_code == 302
    kept = sorted(base.glob("*/*.pdf"), key=lambda p: p.stat().st_mtime)[-1]
    os.utime(kept, (two_days_ago, two_days_ago))
    out = app.test_cli_runner().invoke(args=["housekeeping", "--dry-run"]).output
    assert out.count("would delete") == 1 and "orphan.pdf" in out
    app.test_cli_runner().invoke(args=["housekeeping"])
    assert not orphan.exists() and young.exists() and kept.exists()
    young.unlink()


def test_no_sql_is_built_from_strings():
    """The brief: parameterized queries only. No f-string or + concatenation
    that produces SQL anywhere in the app's Python code."""
    import re
    from pathlib import Path
    sql_word = re.compile(r"\b(SELECT|INSERT|UPDATE|DELETE|WHERE|ORDER BY|CALL)\b")
    offenders = []
    for path in Path(__file__).resolve().parents[1].rglob("*.py"):
        if "tests" in path.parts:
            continue
        for no, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = line.split("#", 1)[0]
            if sql_word.search(code) and (re.search(r"\bf[\"']", code) or re.search(r"[\"']\s*\+|\+\s*[\"']", code)
                                          or ".format(" in code or "%" in code.replace("%s", "").replace("%%", "").replace("%(", "")):
                offenders.append(f"{path.name}:{no}: {line.strip()}")
    assert not offenders, "\n".join(offenders)


def test_cli_wrong_password_gives_a_hint_not_a_traceback(app, monkeypatch):
    """A wrong password in .env ends a CLI command with one line saying what to fix (Deliverable 17)."""
    monkeypatch.setitem(app.config, "JOBS_DB_PASSWORD", "certainly-wrong")
    result = app.test_cli_runner().invoke(args=["housekeeping", "--dry-run"])
    assert result.exit_code == 1
    assert "MySQL error 1045" in result.output and "wrong user or password" in result.output
    assert "Traceback" not in result.output
