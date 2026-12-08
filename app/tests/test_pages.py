"""Deliverable 16: every screen renders, for a user with data and for a new one."""
import io

import pytest

import db


def my_ids(client):
    with client.session_transaction() as s:
        uid = s["user_id"]
    app_id = db.scalar("SELECT application_id FROM v_application_overview WHERE user_id = %s "
                       "ORDER BY (SELECT COUNT(*) FROM v_interview_calendar i WHERE i.application_id = "
                       "v_application_overview.application_id) DESC LIMIT 1", (uid,))
    job_id = db.scalar("SELECT job_id FROM v_job_search ORDER BY posted_date DESC LIMIT 1")
    return uid, app_id, job_id


PAGES = [
    ("/", ["Add application", "needs you today"]),
    ("/insights", ["How far your applications got", "Applications per week", "By source", "chart-funnel"]),
    ("/jobs", ["Search jobs"]),
    ("/jobs?q=data+analyst", ["Search jobs"]),
    ("/jobs/recommended", ["Jobs for you"]),
    ("/saved", ["Saved jobs"]),
    ("/applications", ["kanban-list", "kanban-moves", "Sortable.min.js"]),
    ("/applications?view=list&sort=company", ["Company A to Z"]),
    ("/applications/stale", ["Needs follow-up"]),
    ("/calendar", ["fullcalendar.index.global.min.js"]),
    ("/offers", ["Compare offers"]),
    ("/reminders", ["Reminders"]),
    ("/reminders?state=done", ["Reminders"]),
    ("/contacts", ["Contacts"]),
    ("/profile", ["My profile", "tab-profile", "tab-preferences"]),
    ("/profile?tab=skills", ["Add skill", "tab-skills", "tab-resumes"]),
    ("/profile?tab=security", ["Settings", "Change password"]),
    ("/insights", ["My progress", "c-resume"]),
    ("/market", ["Skills most in demand", "What jobs pay"]),
]


@pytest.mark.parametrize("url,expected", PAGES)
def test_every_screen_renders_for_the_demo_user(demo, url, expected):
    r = demo.get(url)
    assert r.status_code == 200, r.data[:500]
    html = r.data.decode()
    for text in expected:
        assert text in html, f"{text!r} missing on {url}"
    assert 'name="csrf-token"' in html                  # every page carries the CSRF token


def test_job_and_application_pages(demo):
    _, app_id, job_id = my_ids(demo)
    r = demo.get(f"/jobs/{job_id}")
    assert r.status_code == 200 and "Skill match" in r.data.decode()
    r = demo.get(f"/applications/{app_id}")
    html = r.data.decode()
    assert r.status_code == 200 and "Status history" in html and "Interviews" in html and "Reminders" in html


def test_another_users_application_page_is_404(demo):
    uid, _, _ = my_ids(demo)
    other = db.scalar("SELECT application_id FROM v_application_overview WHERE user_id <> %s LIMIT 1", (uid,))
    r = demo.get(f"/applications/{other}")
    assert r.status_code == 404 and "Application not found." in r.data.decode()


def test_new_user_sees_empty_states_not_errors(fresh):
    for url in ("/", "/applications", "/offers", "/insights", "/jobs/recommended", "/saved", "/contacts"):
        assert fresh.get(url).status_code == 200, url


def test_full_flow_through_the_forms(fresh):
    """Contact -> skill -> resume upload -> apply -> interview -> reminder, all via the real forms."""
    job_id = db.scalar("SELECT job_id FROM v_job_search ORDER BY posted_date DESC LIMIT 1 OFFSET 3")
    skill_id = db.scalar("SELECT MIN(skill_id) FROM skills")
    ok = lambda r: r.status_code == 302 and "/login" not in r.headers["Location"]
    assert ok(fresh.post("/contacts", data={"full_name": "Sana Recruiter", "email": "sana@example.com"}))
    assert ok(fresh.post("/profile/skills", data={"skill_id": skill_id, "proficiency": "4"}))
    assert ok(fresh.post("/resumes", data={"title": "My CV", "file": (io.BytesIO(b"%PDF-1.4 x"), "cv.pdf")},
                         content_type="multipart/form-data"))
    r = fresh.post(f"/jobs/{job_id}/apply", data={"priority": "5", "notes": "Dream job"})
    assert ok(r)
    app_id = int(r.headers["Location"].rsplit("/", 1)[1])
    page = fresh.get(f"/applications/{app_id}").data.decode()
    assert "Dream job" in page and "My CV" in page
    with fresh.session_transaction() as s:
        uid = s["user_id"]
    contact = db.scalar("SELECT contact_id FROM v_user_contacts WHERE user_id = %s", (uid,))
    r = fresh.post(f"/applications/{app_id}/interviews", data={
        "interview_type_id": "2", "mode": "video", "scheduled_at": "2030-01-15T10:00",
        "duration_minutes": "45", "interviewer_ids": [str(contact)]})
    assert ok(r)
    page = fresh.get(f"/applications/{app_id}").data.decode()
    assert "Round 1" in page and "Sana Recruiter" in page and "Interviewing" in page
    assert ok(fresh.post("/reminders", data={"title": "Send thank-you note", "due_at": "2030-01-16T09:00",
                                             "application_id": app_id, "reminder_type": "follow_up"}))
    assert "Send thank-you note" in fresh.get("/reminders").data.decode()
    pdf = fresh.get(f"/resumes/{db.scalar('SELECT 1')}/download")       # resume id 1 is not this user's
    assert pdf.status_code == 404


def test_failed_post_keeps_what_was_typed(fresh):
    r = fresh.post("/contacts", data={"full_name": "Typo Person", "phone": "0300-123"},
                   headers={"Referer": "http://localhost/contacts"})
    assert r.status_code == 302
    page = fresh.get("/contacts").data.decode()
    assert "Please check the value of “phone”." in page          # chk_contacts_phone, mapped to its field
    assert 'value="Typo Person"' in page and 'value="0300-123"' in page


def test_delete_offers_undo(fresh):
    job_id = db.scalar("SELECT job_id FROM v_job_search ORDER BY posted_date DESC LIMIT 1 OFFSET 5")
    r = fresh.post(f"/jobs/{job_id}/apply", data={})
    app_id = int(r.headers["Location"].rsplit("/", 1)[1])
    fresh.post(f"/applications/{app_id}/delete")
    page = fresh.get("/applications").data.decode()
    assert "Application deleted." in page and f"/applications/{app_id}/restore" in page
    assert fresh.post(f"/applications/{app_id}/restore").status_code == 302
    assert fresh.get(f"/applications/{app_id}").status_code == 200


def test_dashboard_embeds_iso_dates(demo):
    """|tojson must use the app's JSON provider: ISO dates, not 'Mon, 14 Sep 2026 00:00:00 GMT'."""
    html = demo.get("/insights").get_data(as_text=True)
    assert "GMT" not in html.split('id="dashboard-data"', 1)[1].split("</script>", 1)[0]
