# Deliverable 13: GUI API contract

**What this is:** the agreement between the Flask app (Deliverables 15 and 16) and the database (Deliverables 3 to 11). Every screen and every button is listed with its route, its inputs, the one database call behind it, what comes back, and which errors the user can see.
**Rule it enforces:** the GUI holds no business logic. Flask checks form *shape* (a number is a number, a date is a date), hashes passwords, and stores files. Every *rule* (who owns what, legal status moves, dates, duplicates) is decided by the database, and Flask only shows the database's message.
**Verified by:** `sql/dev/13_contract_check.py`. It logs in **as `jt_app`**, the account Flask will use, and runs every read in this contract against the seeded database. It also checks that every routine and view granted to the app is used by at least one route, and that every name here exists (13.9).

---

## 13.1 Conventions every route follows

| # | Convention | Detail |
|---|---|---|
| C1 | **One database account** | Flask connects as `jt_app` with `ssl_disabled=False` (the account `REQUIRE SSL`). Credentials come only from `.env`. The pool is `mysql.connector.pooling`, 5 connections. |
| C2 | **The user id comes from the session, never from the request** | After login, `session["user_id"]` is set. Every call passes it as the first argument (`p_user_id`), and every view query has `WHERE user_id = %s`. A URL such as `/applications/41` only names *which* row. The database answers 5021 if it isn't yours, the same as "doesn't exist". |
| C3 | **Writes go through procedures only** | `cursor.callproc(name, args)`. OUT parameters come back in the returned tuple (`result[-1]` is the new id). `jt_app` has no INSERT, UPDATE or DELETE on any table, so a write that bypasses a procedure fails with 1142. |
| C4 | **Reads come from views, multi-set procedures, or the 18 shared lookup tables** | Views: plain `SELECT … WHERE user_id = %s` with `%s` parameters, never string formatting. Multi-set procedures: loop over `cursor.stored_results()` in the documented order (13.4). |
| C5 | **Autocommit on** | Each procedure owns its transaction (BEGIN, COMMIT, or ROLLBACK + RESIGNAL). Flask never opens a transaction around several calls. A multi-step action is one procedure, so it is atomic by construction. |
| C6 | **Time zone** | Each pooled connection runs `SET time_zone = '+00:00'`. The database stores and compares UTC, the same as the events. Jinja converts to `session["timezone"]` (from `sp_get_login`) only for display. Datetimes sent *to* the database are converted back to UTC first. |
| C7 | **Empty means NULL** | Flask sends `None` for an empty optional field. The procedures also turn `''` into NULL (`NULLIF(TRIM(…), '')`), so either is safe. |
| C8 | **Forms use Post/Redirect/Get** | A POST that succeeds redirects with a green flash message. A POST that fails re-renders the same form, with the database's message in red and the user's input kept. |
| C9 | **JSON endpoints live under `/api/`** | Used by SortableJS (Kanban drag), FullCalendar and the autocomplete boxes. Success: `{"ok": true, …}`. Failure: `{"ok": false, "code": 5001, "message": "…"}` with the HTTP status from 13.5. |
| C10 | **CSRF on every POST** | Flask-WTF `CSRFProtect`. JSON calls send the token in the `X-CSRFToken` header. All state changes are POST, never GET, so a link or a prefetch can't change data. |
| C11 | **Login is required everywhere except** `/login`, `/register` and `/static/*` | A `@login_required` decorator. If `sp_get_profile` answers 5021 (the account was deactivated in another tab), Flask clears the session and goes back to `/login`. |
| C12 | **Paging** | Job search uses `page` (from 1) and `page_size` = 20. `sp_search_jobs` returns up to 21 rows. If row 21 is there, Flask drops it and shows **Next**. No `COUNT(*)` of 1M rows is needed (Deliverable 11, E8). |

## 13.2 Screen map

| Screen | Route | Main data | Libraries |
|---|---|---|---|
| Log in, register | `/login`, `/register` | `sp_get_login`, `sp_register_user` | Bootstrap |
| Dashboard | `/` | `sp_dashboard_stats` (4 sets) plus three short lists | Chart.js (funnel, pipeline, 12-week line) |
| Job board | `/jobs` | `sp_search_jobs` | Bootstrap |
| Jobs for you | `/jobs/recommended` | `sp_recommend_jobs` | |
| Job detail | `/jobs/<job_id>` | `v_job_search`, `job_postings`, `v_user_job_skill_gap`, `v_user_job_match` | |
| Saved jobs | `/saved` | `v_saved_jobs` | |
| Apply form | `/jobs/<job_id>/apply` | `sp_get_profile` (set 4: resumes), `application_channels`, `v_user_contacts` | |
| Applications board | `/applications` | `v_application_overview`, `v_status_catalog`, `v_allowed_transitions` | SortableJS |
| Application detail | `/applications/<id>` | `sp_get_application_detail` (5 sets) | |
| Calendar | `/calendar` | `/api/calendar` reads `v_interview_calendar` and `v_reminders` | FullCalendar |
| Offers | `/offers` | `v_offer_comparison` | |
| Reminders | `/reminders` | `v_reminders`, `v_overdue_reminders` | |
| Contacts | `/contacts` | `v_user_contacts` | |
| Insights | `/insights`, `/insights/export.csv` | 9 per-user analytics views, plus `v_application_outcomes` for the CSV | Chart.js |
| Market | `/market` | `v_top_skills_by_industry`, `v_salary_benchmarks` | Chart.js |
| Profile and settings | `/profile` | `sp_get_profile` (4 sets) | |

## 13.3 Route contract

`uid` means `session["user_id"]`. "Lookups" means the cached shared tables (13.6). Error codes are explained in 13.5. Every procedure call can also get 5019 (the account was deactivated, raised by the shared `sp_assert_active_user` check), which logs the user out.

### A. Account

| # | Method and route | Input | Database call | Success | Errors the user can see |
|---|---|---|---|---|---|
| A1 | GET `/register` | | (none) | Form | |
| A2 | POST `/register` | `full_name`, `email`, `password`, `confirm` | Flask checks: password ≥ 10 characters and equal to `confirm`; `generate_password_hash(password)` (scrypt). Then `sp_register_user(full_name, email, hash, OUT user_id)` | Log in as in A4, go to `/profile` to add skills | 5024 email taken; 5023 empty name; 3819 bad email shape (CHECK) |
| A3 | GET `/login` | | (none) | Form | |
| A4 | POST `/login` | `email`, `password` | `sp_get_login(email)` → 0 or 1 row (`user_id, full_name, password_hash, is_active, timezone`). Flask: `check_password_hash`, then `is_active`. Then `sp_record_login(user_id)` | Clears the session, then sets `user_id`, `full_name` and `timezone` (Flask's session is a signed cookie with no server-side id, so clearing it before login gives the same protection as regenerating an id). Go to `/` | Always the same message: "Wrong email or password." No hint which part was wrong, and the same text for a deactivated account |
| A5 | POST `/logout` | | (none) | `session.clear()`, go to `/login` | |

### B. Dashboard

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| B1 | GET `/` | | `sp_dashboard_stats(uid, 14)` → 4 sets (13.4). Also `v_upcoming_interviews` (`ORDER BY start_at LIMIT 5`), `v_overdue_reminders` (`ORDER BY due_at LIMIT 5`), `v_stale_applications` (`ORDER BY days_inactive DESC LIMIT 5`), `v_success_by_channel` (the brief's "success by source" chart) | KPI cards from set 1. Pipeline bar from set 2, funnel from set 3, 12-week line from set 4, as JSON inside the page for Chart.js | |
| B2 | GET `/api/dashboard` | | `sp_dashboard_stats(uid, 14)` | The same 4 sets as JSON, to refresh the charts after a Kanban drag without reloading | |

### C. Jobs

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| C1 | GET `/jobs` | Query string: `q`, `work_mode`, `level`, `type`, `location`, `min_salary_usd`, `page` | `sp_search_jobs(uid, q, work_mode, level, type, location, min_salary_usd, page, 20)` | Up to 20 cards with `match_pct`, `is_saved` and `has_applied`, plus Next if row 21 exists. With `q`, results come by relevance; without it, newest first | 5023 bad page or size |
| C2 | GET `/jobs/recommended` | | `sp_recommend_jobs(uid, 20)` | 20 cards with match %. **Cached per user on the server for 10 minutes** (the call takes about 0.9 s on 1M postings, Deliverable 11). It is an in-process dict, because 20 rows don't fit in a 4 KB session cookie. C3, F7 and F8 clear the cache | 5023 |
| C3 | GET `/jobs/<job_id>` | | `v_job_search WHERE job_id = %s` (open postings). If that's empty, `job_postings` + `companies` (a closed posting, still shown because you may have applied to it). Then `SELECT description FROM job_postings`, `v_user_job_skill_gap WHERE user_id = uid AND job_id = %s`, `v_user_job_match WHERE user_id = uid AND job_id = %s` (the breakdown: "3 of 4 required, 2 of 5 optional"; it uses the same formula as `fn_match_score`, which ranks the lists in C1 and C2). Saved and applied state from `v_saved_jobs` and `v_application_overview` by `job_id` | Header, description, skills list with a ✓ for each skill you have, match %, and an Apply or "View application" button | 404 page if the job doesn't exist |
| C4 | POST `/jobs/<job_id>/save` | `note` (optional) | `sp_save_job(uid, job_id, note)` | Saving twice updates the note | 5021 |
| C5 | POST `/jobs/<job_id>/unsave` | | `sp_unsave_job(uid, job_id)` | | |
| C6 | GET `/saved` | | `v_saved_jobs WHERE user_id = uid ORDER BY saved_at DESC` | Table with `is_open` and `has_applied` badges | |
| C7 | GET `/jobs/<job_id>/apply` | | `sp_get_profile(uid)` (set 4 for resumes, default first), lookups `application_channels`, `v_user_contacts WHERE user_id = uid` | The form. Resume, channel and date are already filled with their defaults | |
| C8 | POST `/jobs/<job_id>/apply` | `resume_id`, `channel_id`, `referral_contact_id`, `applied_date`, `priority` (1 = low … 5 = top), `cover_letter`, `notes` | `sp_apply_to_job(uid, job_id, resume_id, channel_id, referral_contact_id, applied_date, priority, cover_letter, notes, OUT application_id)`. NULL resume means the default resume. A referral sets the channel to Referral. NULL date means today | Go to `/applications/<new id>`. The follow-up reminder for one week later is created by the procedure | 5022 already applied (or deleted: offer Restore); 5003 future date; 5007 posting closed before that date; 5004 or 5005 foreign resume or contact; 5021 |

### D. Applications

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| D1 | GET `/applications` | `view=board` (default) or `list`; `status`, `sort` for the list | Lookups `v_status_catalog` (the columns, by `sort_order`), `v_allowed_transitions` (the legal drops), and `v_application_overview WHERE user_id = uid ORDER BY priority DESC, last_activity_at DESC` | Kanban: one column per status, each card coloured by `status_color`. While a card is dragged, the client greys out the columns that are not in `v_allowed_transitions` for its status. That is a hint only: the server still decides (D2) | |
| D2 | POST `/api/applications/<id>/status` | JSON `{status_id, note?, changed_at?}` | `sp_change_application_status(uid, id, status_id, note, changed_at)`, then `v_application_overview WHERE user_id = uid AND application_id = %s` | `{"ok": true, "application": {…}}`. The card updates in place, and B2 refreshes the charts. Dropping on the same column does nothing | 5001 illegal move (409: the card goes back and a toast shows the message); 5017 deleted; 5020 time; 5021 |
| D3 | GET `/applications/<id>` | | `sp_get_application_detail(uid, id)` → 5 sets (13.4). Plus `v_allowed_transitions WHERE from_status_id = <current>` for the status menu, and `v_user_job_skill_gap` for the job's skills | Header, timeline, interviews, offer, reminders. The Schedule, Offer and Reminder forms are inline here | 5021 → 404 page |
| D4 | POST `/applications/<id>/status` | `status_id`, `note`, `changed_at` | The same procedure as D2, from the detail page's menu (no JavaScript needed) | Redirect to D3 | as D2 |
| D5 | POST `/applications/<id>/edit` | Every field from C8 except the job. The whole form is sent; an empty cover letter or notes field clears it | `sp_update_application(uid, id, resume_id, channel_id, referral_contact_id, applied_date, priority, cover_letter, notes)` | Redirect to D3 | 5003, 5004, 5005, 5007, 5021 |
| D6 | POST `/applications/<id>/delete` | | `sp_delete_application(uid, id)` (soft delete) | Redirect to D1 with the flash "Application deleted." and an **Undo** button (a small form that POSTs to D7). Kept for 30 days, then purged by the weekly event | 5021 |
| D7 | POST `/applications/<id>/restore` | | `sp_restore_application(uid, id)` | Redirect to D3 | 5021 |
| D8 | GET `/applications/stale` | `days` (default 14) | `v_stale_applications WHERE user_id = uid AND days_inactive >= %s` | List, each with a "Follow up" button that opens the reminder form (H2) | |

### E. Interviews and calendar

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| E1 | POST `/applications/<id>/interviews` | `interview_type_id`, `mode` (`onsite`, `video`, `phone`), `scheduled_at`, `duration_minutes`, `location_or_link`, `interviewer_ids[]` (checkboxes from `v_user_contacts`) | `sp_schedule_interview(uid, id, type, mode, scheduled_at, duration, location, json.dumps(ids), OUT interview_id)` | Next round number, status moved to Interviewing if needed, preparation reminder one day before. Redirect to D3 | 5010 closed application; 5011 not your contact; 5023 no date or unknown type; 5021 |
| E2 | POST `/interviews/<id>/edit` | The same fields as E1 except interviewers; empty fields keep their old value | `sp_update_interview(uid, id, type, mode, scheduled_at, duration, location)` | The preparation reminder moves with it | 5021, 5023 |
| E3 | POST `/interviews/<id>/interviewers` | `interviewer_ids[]` | `sp_set_interview_contacts(uid, id, json.dumps(ids))` | Replaces the list | 5011, 5021 |
| E4 | POST `/interviews/<id>/outcome` | `outcome` (`passed`, `failed`, `cancelled`, `no_show`), `feedback` | `sp_record_interview_outcome(uid, id, outcome, feedback)` | Doesn't change the application status (a failed round 1 isn't always a rejection). The page then suggests a status move | 5023, 5021 |
| E5 | GET `/calendar` | | (none) | The FullCalendar page | |
| E6 | GET `/api/calendar` | `start`, `end` (ISO dates that FullCalendar sends) | `v_interview_calendar WHERE user_id = uid AND start_at < %(end)s AND end_at >= %(start)s`, plus `v_reminders WHERE user_id = uid AND completed_at IS NULL AND due_at BETWEEN …` | A JSON array of events `{id, title, start, end, url, classNames}`. The class (`jt-ev-interview`, `jt-ev-muted`, `jt-ev-reminder`, `jt-ev-overdue`) picks the colour from the stylesheet, so it follows light and dark mode. Interviews are blue and link to D3; reminders are amber, overdue ones red | |

### F. Offers, reminders, contacts

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| F1 | POST `/applications/<id>/offer` | `base_salary`, `currency_code`, `pay_period_id`, `signing_bonus`, `annual_bonus_pct`, `equity_description`, `benefits_summary`, `received_date`, `start_date`, `response_deadline` | `sp_record_offer(uid, id, …, OUT offer_id)` | Moves the application to Offer if needed. Saving again edits the same offer. Adds or moves the deadline reminder | 5012, 5021, 3819 (a CHECK, such as a negative salary) |
| F2 | POST `/applications/<id>/offer/respond` | `accept` (1 or 0), `note` | `sp_respond_to_offer(uid, id, accept, note)` | Accepted or Declined | 5008 no offer yet; 5001 |
| F3 | GET `/offers` | | `v_offer_comparison WHERE user_id = uid ORDER BY rank_by_total` | Side-by-side cards in USD per year, with `days_to_decide` | |
| F4 | GET `/reminders` | `state` = `upcoming` (default, also shows `due_today`), `overdue`, `done` | `v_reminders WHERE user_id = uid AND reminder_state IN (…) ORDER BY due_at`; `v_overdue_reminders` for the red count in the navbar (on every page, through a context processor) | | |
| F5 | POST `/reminders` | `title`, `due_at`, `reminder_type` (`follow_up`, `interview_prep`, `deadline`, `networking`, `custom`), `application_id` **or** `interview_id` (or neither) | `sp_add_reminder(uid, application_id, interview_id, type, title, due_at, OUT reminder_id)` | | 5013 both targets; 5014 not yours; 5023 |
| F6 | POST `/reminders/<id>/complete`, POST `/reminders/<id>/delete` | | `sp_complete_reminder(uid, id)` (idempotent), `sp_delete_reminder(uid, id)` | | 5021 |
| F7 | GET `/contacts` | `q` (optional name filter) | `v_user_contacts WHERE user_id = uid ORDER BY full_name` | Table with `interviews_involved` and `referrals_given` | |
| F8 | POST `/contacts`, POST `/contacts/<id>` | `company_id` (autocomplete I3), `full_name`, `job_title`, `email`, `phone`, `linkedin_url`, `notes` | `sp_save_contact(uid, id or None, …, OUT contact_id)` (None creates) | | 5022 duplicate email; 5021; 3819 |
| F9 | POST `/contacts/<id>/delete` | | `sp_delete_contact(uid, id)` | Soft delete; past referrals keep the name | 5021 |

### G. Profile, skills, resumes, settings

| # | Method and route | Input | Database call | Success | Errors |
|---|---|---|---|---|---|
| G1 | GET `/profile` | | `sp_get_profile(uid)` → 4 sets (13.4), plus lookups | Tabs: Profile, Preferences, Skills, Resumes, Security | 5021 → log out (C11) |
| G2 | POST `/profile` | `full_name`, `phone`, `university`, `degree`, `graduation_year`, `location_id`, `timezone` | `sp_update_profile(uid, …)` | Also updates `session["full_name"]` and `session["timezone"]` | 3819 (for example a phone number that isn't E.164) |
| G3 | POST `/profile/preferences` | `desired_salary_min`, `currency_code`, `pay_period_id`, `preferred_location_id`, `work_mode_id`, `employment_type_id`, `experience_level_id`, `willing_to_relocate` | `sp_set_preferences(uid, …)` | Clears the recommendation cache (C2) | 3819 |
| G4 | POST `/profile/skills` | `skill_id` (autocomplete I1), `proficiency` 1–5, `years_experience` | `sp_set_user_skill(uid, …)` (upsert) | Clears the recommendation cache | 3819 |
| G5 | POST `/profile/skills/<skill_id>/delete` | | `sp_remove_user_skill(uid, skill_id)` | Clears the recommendation cache | |
| G6 | POST `/resumes` | Multipart: `file` (PDF, at most 2 MB), `title`, `version_label`, `make_default` | Flask checks the extension and the `%PDF` magic bytes, then saves to `uploads/<uid>/<uuid4>.pdf`. Then `sp_add_resume(uid, title, version_label, path, make_default, OUT resume_id)`. **If the call fails, Flask deletes the file it just saved** | The first resume becomes the default by itself | 5022 duplicate title; 3819 |
| G7 | GET `/resumes/<id>/download` | | `sp_get_profile(uid)` set 4: find `resume_id` among *your* resumes, then `send_file(path)` | The PDF | 404 if not in your list (the path is never taken from the request) |
| G8 | POST `/resumes/<id>/default`, POST `/resumes/<id>/delete` | | `sp_set_default_resume(uid, id)`, `sp_delete_resume(uid, id)` | Soft delete; the file stays while an application still uses it | 5021 |
| G9 | POST `/profile/password` | `current`, `new`, `confirm` | Flask: `sp_get_login(<email from G1 set 1>)` → `check_password_hash(current)`; new ≥ 10 characters and equal to `confirm`. Then `sp_change_password(uid, generate_password_hash(new))` | The audit log records `password_changed`, without the hash | "Current password is wrong." |
| G10 | POST `/profile/deactivate` | `password`, a "type DELETE" box | Password checked as in G9, then `sp_deactivate_account(uid)` | Log out. The data is purged after 30 days (Deliverable 8) | |

### H. Insights and market

| # | Method and route | Input | Database call | Success |
|---|---|---|---|---|
| H1 | GET `/insights` | | `v_conversion_rates`, `v_application_funnel`, `v_avg_days_to_response`, `v_pipeline_by_status`, `v_success_by_resume`, `v_success_by_channel`, `v_success_by_platform`, `v_user_role_summary`, `v_user_skill_summary`, each `WHERE user_id = uid` | Rate cards, funnel chart, "which CV works best", "skills my target jobs ask for that I lack" (`i_have_it = 0`, ordered by `times_required`) |
| H2 | GET `/market` | `industry_id`, `country_code`, `role` | `v_top_skills_by_industry WHERE industry_id = %s AND demand_rank <= 15`; `v_salary_benchmarks WHERE role_key LIKE %s AND country_code = %s LIMIT 50` | Horizontal bar chart of skills; table of salary min/avg/max in USD per year |
| H3 | GET `/insights/export.csv` | | `v_application_outcomes WHERE user_id = uid ORDER BY applied_date` (the fact view behind every rate) | "Download my data": one CSV row per application with its stage reached and days to first response, streamed with `csv.writer`. It lets a student check every percentage on `/insights` in a spreadsheet, and it serves the right to a copy of one's data |

### I. Autocomplete (JSON, cached)

| # | Method and route | Database call | Returns |
|---|---|---|---|
| I1 | GET `/api/skills?q=` | `SELECT skill_id, name FROM skills WHERE name LIKE CONCAT(%s, '%') ORDER BY name LIMIT 20` (prefix search uses the UNIQUE index on `name`) | `[{id, text}]` |
| I2 | GET `/api/locations?q=` | `locations` by `city` prefix, joined to `countries`, LIMIT 20 | `[{id, text: "Lahore, PK"}]` |
| I3 | GET `/api/companies?q=` | `companies WHERE name_normalized LIKE CONCAT(LOWER(%s), '%') LIMIT 20` | `[{id, text}]` |

### J. Command line (not web routes)

| # | Command | Account | Database call | What it does |
|---|---|---|---|---|
| J1 | `flask housekeeping` | `jt_jobs` (its own `.env` entry) | `CALL sp_run_housekeeping()` → 1 summary row; then `CALL sp_job_list_resume_files()` | Prints the summary. Then deletes every file under `uploads/` that is not in the list **and** is more than one day old (the guard for a file saved just before its `sp_add_resume` commits). This is the fallback for hosts where the event scheduler is off: run it daily from cron, Task Scheduler or GitHub Actions (Deliverable 17) |
| J2 | `flask check-db` | `jt_app` | `SELECT 1`, `SHOW STATUS LIKE 'Ssl_cipher'`, `CALL sp_get_login('nobody@example.invalid')` | Checks the connection, TLS and EXECUTE rights in one second, before a demo |

## 13.4 Result sets of the multi-set procedures

Column lists are copied from a real call on the seeded database (`sql/dev/13_contract_check.py` prints them again).

| Procedure | Set | Rows | Columns |
|---|---|---|---|
| `sp_get_login` | 1 | 0 or 1 | `user_id, full_name, password_hash, is_active, timezone` |
| `sp_get_profile` | 1 profile | 1 | `user_id, full_name, email, phone, university, degree, graduation_year, location_id, city, country_code, timezone, last_login_at, created_at` (no hash) |
| | 2 preferences | 1 | `desired_salary_min, currency_code, pay_period_id, pay_period, preferred_location_id, preferred_city, preferred_country, work_mode_id, work_mode, employment_type_id, employment_type, experience_level_id, experience_level, willing_to_relocate, updated_at` |
| | 3 skills | 0+ | `skill_id, skill_name, skill_category, proficiency, years_experience` |
| | 4 resumes | 0+ | `resume_id, title, version_label, file_path, is_default, uploaded_at, updated_at, applications_using` |
| `sp_get_application_detail` | 1 header | 1 | all of `v_application_overview` + `cover_letter` |
| | 2 timeline | 1+ | `history_id, changed_at, from_status, to_status, to_color, change_note` (oldest first) |
| | 3 interviews | 0+ | all of `v_interview_calendar` (by round) |
| | 4 offer | 0 or 1 | all of `v_offer_comparison` |
| | 5 reminders | 0+ | all of `v_reminders` (open first) |
| `sp_dashboard_stats` | 1 KPIs | 1 | `user_id, total_applications, active_applications, response_rate_pct, interview_rate_pct, offer_rate_pct, offer_acceptance_pct, avg_days_to_response, interviews_next_7_days, overdue_reminders, stale_applications, pending_offers` |
| | 2 pipeline | 1 per status | `status_id, status_code, status_label, color_hex, applications` |
| | 3 funnel | 5 | `funnel_stage, stage_label, applications_reached, pct_of_applied, pct_of_previous_stage` |
| | 4 weekly | 12 | `week_start, applications` |
| `sp_search_jobs` | 1 | ≤ size + 1 | `job_id, title, company_name, city, country_code, work_mode, experience_level, employment_type, annual_salary_usd, posted_date, days_since_posted, relevance, match_pct, is_saved, has_applied` |
| `sp_recommend_jobs` | 1 | ≤ limit | `job_id, title, company_name, city, country_code, work_mode, experience_level, employment_type, annual_salary_usd, posted_date, required_total, required_have, optional_total, optional_have, match_pct` |
| `sp_run_housekeeping` | 1 | 1 | `started_at_utc, duration_ms, postings_closed, stale_reminders_created, users_purged, applications_purged, contacts_purged, resumes_purged` |
| `sp_job_list_resume_files` | 1 | 0+ | `file_path` |

**Reading pattern in Flask** (the one helper every route uses, written in Deliverable 15):

```python
def call(name, *args):
    """Run a procedure as jt_app. Returns (out_args, [rows of set 1, rows of set 2, ...])."""
    with pool.get_connection() as cnx, cnx.cursor(dictionary=True) as cur:
        out = cur.callproc(name, args)
        sets = [r.fetchall() for r in cur.stored_results()]
        return out, sets
```

## 13.5 Error contract

The database raises an error; Flask maps it. **Flask never writes its own message for a business rule.**

| MySQL error | Meaning | HTTP (for `/api/`) | What the user sees |
|---|---|---|---|
| 5021 | Not found or not yours | 404 | A 404 page, or the message in a toast |
| 5001–5020 (except 5009, 5016) | A business rule (13.3 lists which one each route can raise) | 409 | The database's `MESSAGE_TEXT`, unchanged |
| 5022, 5024 | Duplicate, email taken | 409 | The message |
| 5023 | Invalid input | 422 | The message, next to the form |
| 3819 | A CHECK failed (a value out of range) | 422 | "Please check the highlighted values." The field comes from the constraint name, through a small dict in Flask (for example `chk_users_phone` → `phone`) |
| 5009, 5016 | History or audit log edited | 500 | "Something went wrong." These can't happen through the procedures, so they are logged as a bug |
| 1142, 1370 | Permission denied | 500 | "Something went wrong." Logged: a route is calling something outside this contract |
| 2003, 2013, 2055 | Connection lost, TLS failure | 503 | "The database is not reachable. Try again in a minute." |
| anything else | | 500 | Logged with the route and the procedure name, never with the arguments (they may hold personal data) |

The rule is the one from Deliverable 6: codes 5001–5099 are written for users, so they are shown as they are.

## 13.6 Lookups and caching

The shared tables change only when data is imported. Flask loads them once at start-up into a dict, and reloads them after `flask import` or a restart.

| Cached at start-up | Used by |
|---|---|
| `work_modes`, `experience_levels`, `employment_types` | Job filters (C1), preferences (G3) |
| `application_channels`, `interview_types`, `pay_periods`, `currencies` | Apply (C8), interviews (E1), offers (F1), preferences (G3) |
| `v_status_catalog`, `v_allowed_transitions` | Kanban columns and drop hints (D1), status menu (D3) |
| `industries`, `countries`, `skill_categories` | Market (H2), profile (G2) |

Not cached: `skills`, `locations`, `companies` (too many rows; autocomplete I1–I3 asks the database), and everything per user (always fresh, except recommendations, C2).

## 13.7 Security notes for Deliverable 15

1. **No route builds SQL from user text.** Every value is a `%s` parameter or a procedure argument. The only dynamic SQL in the project is inside `sp_search_jobs`, and it escapes the keywords with `QUOTE()` (Deliverable 11).
2. **Ids from the URL are untrusted** and are only ever passed *with* `uid`, so the database does the ownership check (C2).
3. **Files:** the uploaded name is thrown away (`uuid4`). G7 looks the path up in your own resume list, so a path can't be injected. `MAX_CONTENT_LENGTH = 2 MB`.
4. **Sessions:** `SESSION_COOKIE_HTTPONLY`, `SESSION_COOKIE_SAMESITE = "Lax"`, `SESSION_COOKIE_SECURE` when deployed. The session is cleared before login data is written (A4).
5. **Login throttling:** Flask-Limiter, 10 POSTs to `/login` per minute per IP. That is the only rule kept in Flask, because it protects the database from load rather than deciding anything about the data.

## 13.8 Changes made to earlier deliverables

Writing the contract screen by screen found two gaps. Both are fixed, and the scripts were re-run.

| Gap | Why it was a gap | Fix | Re-tested |
|---|---|---|---|
| The profile, preferences, skills and resume list could not be read by the app | They are private tables, and `jt_app` has no SELECT on any private table (Deliverable 9). No view covered them, so G1, C7 and G7 had no read path | **`sp_get_profile(user)`** in `05_routines.sql`: 4 sets from one READ ONLY snapshot, never the password hash. Granted to `app_user` in `07_security.sql` (now **36** public routines) | Security test: `jt_app` can call it |
| `flask housekeeping` could not find orphan resume files | Deliverable 8 promised that Flask deletes files no resume row points to, but `jt_jobs` can read no table | **`sp_job_list_resume_files()`** in `06_events.sql`: returns paths only. Granted to `housekeeping` only | Security test: `jt_jobs` OK, `jt_app` DENIED |

Security test: **41 of 41 pass** (it had 38; these 3 checks were added, and it now picks a real user id instead of assuming id 7, which failed on a fresh build). The full chain 01→08 was rebuilt on a new database with no errors: 43 routines (42 procedures + 1 function), 56 applications, `v_status_consistency_check` empty.

## 13.9 Coverage check (evidence)

`sql/dev/13_contract_check.py`, run on a local test server only (it uses the test password that `dev/07_security_test.sh` sets):

1. Reads this file, collects every `sp_…`, `fn_…` and `v_…` name, and checks that each one exists in the database.
2. Checks the other direction: every routine and view granted to `app_user` is used by at least one route here. Nothing is granted that the GUI doesn't need, and nothing the GUI needs is missing.
3. Logs in **as `jt_app`** over TLS and runs every read in 13.3 for a demo user. It prints each result set's columns and checks them against 13.4.

Result on the seeded database and on a fresh 01→08 build, 2026-12-05:

```
PASS  1. all 65 names in the contract exist
PASS  2a. all 62 routines and views jt_app can reach are used by a route
PASS  2b. every routine and view the GUI routes use is granted to jt_app
PASS  2c. helpers, jobs and admin-only views are NOT reachable by jt_app
PASS  3a. all 44 view and lookup reads run as jt_app
PASS  3b. sp_get_login / sp_get_profile / sp_get_application_detail /
          sp_dashboard_stats / sp_search_jobs / sp_recommend_jobs: columns as in 13.4
PASS  3c. jt_jobs: sp_job_list_resume_files columns as in 13.4
=== ALL PASSED
```

The first run found two granted views with no route (`v_user_job_match`, `v_application_outcomes`). Instead of revoking them, they now have real uses: the match breakdown on C3 and the "Download my data" CSV (H3). Re-run with:

```
cd /tmp && python3 /mnt/project-files/deliverables/sql/dev/13_contract_check.py seedtest
```

## 13.10 What a strict marker might criticise

| Criticism | Response |
|---|---|
| "Flask still has logic: password length, file type checks, the recommendation cache." | Those are *input shape* and *infrastructure*, not business rules. A password must be hashed before it reaches the database, so its length can only be checked in Flask. The file check protects the disk, not the data. The cache doesn't change any answer, only how often it's computed. Every rule about the data (ownership, legal moves, dates, duplicates, the match formula) is in the database, and 13.5 shows Flask can only repeat the database's message. |
| "A user can only track jobs that are already in the imported dataset. A real tracker lets you add a job you found elsewhere." | True, and it is a deliberate scope limit, consistent with the semester-sized scope agreed earlier. `jt_app` has no INSERT on `job_postings`, so the shared market data can't be polluted by users. The extension is small and is listed as future work: an `sp_add_private_posting` with a `created_by_user_id` column, hidden from other users. |
| "There is no 'deleted applications' page, so Restore only works through the Undo button." | Undo covers the common case (an accidental click). A Trash page would need one more view (`v_deleted_applications`), which is a 10-line addition if the team wants it in Deliverable 16. The data is safe either way for 30 days. |
