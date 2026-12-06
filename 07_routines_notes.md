# Deliverable 7: routines.sql, notes and evidence

**Script:** `sql/05_routines.sql` (run after `01_schema.sql` to `04_triggers.sql`)
**Creates:** 35 public routines (34 procedures and the function `fn_match_score`) and 2 internal helpers. Running it twice as the restricted managed-host user gives no errors and no warnings.
**Updated in Deliverable 13:** `sp_get_profile(user)` was added (4 result sets: profile without the hash, preferences, skills, resumes), because the app has no SELECT on those private tables and the profile page had no read path. There are now 36 public routines. See `13_api_contract.md` 13.8.
**Tests:** `sql/dev/05_routines_test.sql`, with 39 labelled cases and 44 result checks. All of them pass, on two runs in a row (7.4).

## 7.1 The rules every procedure follows

1. **`p_user_id` is always the first parameter, and it comes from the Flask login session**, never from the request. Every other id that a procedure receives (an application, interview, contact, resume or reminder) is checked against that user. "Not yours" and "doesn't exist" give the same error (5021), so nobody can probe which ids exist.
2. **One transaction per write, with an `EXIT HANDLER`.** The handler rolls back, clears the session variables and uses `RESIGNAL`, so the caller sees the *original* error (a trigger's 5001, a CHECK's 3819). Test E3 shows a trigger's 5004 passing through unchanged. Duplicate keys (1062) have their own handler with a readable message.
3. **Atomic workflows.** Test F1 schedules an interview with one valid and one foreign interviewer. The status change, the interview row and the first interviewer were all rolled back, and nothing was left half-done.
4. **Locking.** A row that is read and then changed is locked with `SELECT … FOR UPDATE OF <table>`, so two browser tabs can't both create "round 2". Only the user's own row is locked, never a shared lookup row.
5. **Invariants stay in the triggers (Deliverable 6), and workflow is in the procedures.** For example, "record an offer" also moves the application to Offer, "schedule an interview" moves it to Interviewing, and both add a reminder.
6. **The session variables are cleaned up.** `@app_user_id` is set for the audit log and cleared afterwards, on success and on failure (tests E1, E3 and the final check).

## 7.2 Procedure catalogue (the contract for the GUI)

`OUT` means the procedure returns a new id through an output parameter. "Sets" means the procedure returns rows to Flask. Flask reads them with `cursor.callproc()` and `cursor.stored_results()`.

| Group | Routine | What it does | Returns |
|---|---|---|---|
| Account | `sp_register_user(name, email, hash, OUT id)` | Trims and lower-cases the email, and creates the preferences row | OUT user_id; 5024 if the email is taken |
| | `sp_get_login(email)` | Login lookup. Flask checks the hash. | 0 or 1 row |
| | `sp_record_login(user)` | Sets `last_login_at` | |
| | `sp_update_profile(user, …)` | Saves the profile. Empty fields are stored as NULL. | |
| | `sp_change_password(user, hash)` | Audited as `password_changed`, without the hash | |
| | `sp_set_preferences(user, …)` | Upsert | |
| | `sp_deactivate_account(user)` | Soft delete. The purge event (Deliverable 8) erases the data later. | |
| Skills, resumes | `sp_set_user_skill` / `sp_remove_user_skill` | Upsert / delete | |
| | `sp_add_resume(…, make_default, OUT id)` | The first resume becomes the default automatically | OUT resume_id |
| | `sp_set_default_resume`, `sp_delete_resume` | Moves the single default safely; soft delete | |
| Contacts | `sp_save_contact(user, id or NULL, …, OUT id)` | NULL id creates a contact; otherwise updates it | OUT contact_id |
| | `sp_delete_contact` | Soft delete. Past referrals still show the name. | |
| Jobs | `sp_search_jobs(user, keywords, mode, level, type, location, min USD, page, size)` | Job board. All filters are optional. | Up to size+1 rows (the extra row means there is a "Next" page) |
| | `sp_recommend_jobs(user, limit)` | "Jobs for you" | Up to `limit` rows, with match % |
| | `sp_save_job`, `sp_unsave_job` | Bookmarks. Saving twice updates the note. | |
| | `fn_match_score(user, job)` | Same formula as `v_user_job_match` | 0–100, or NULL if the job lists no skills |
| Applications | `sp_apply_to_job(…, OUT id)` | Uses the default resume, sets the Referral channel when a referral is given, and adds a follow-up reminder for one week later | OUT application_id |
| | `sp_update_application` | Edits everything except the status | |
| | `sp_change_application_status(user, app, status, note, changed_at)` | Kanban drag. Dropping on the same column does nothing. `changed_at` can be back-dated. | |
| | `sp_delete_application`, `sp_restore_application` | Soft delete and undo | |
| | `sp_get_application_detail(user, app)` | The whole detail page from **one snapshot** | 5 sets: header, timeline, interviews, offer, reminders |
| Interviews | `sp_schedule_interview(…, interviewer_ids JSON, OUT id)` | Gives the next round number, moves the application to Interviewing, adds the interviewers (JSON_TABLE) and a preparation reminder | OUT interview_id |
| | `sp_update_interview` | Reschedule. The preparation reminder moves with it. | |
| | `sp_set_interview_contacts(user, interview, JSON)` | Replaces the interviewer list | |
| | `sp_record_interview_outcome` | Records passed, failed, cancelled or no-show. Doesn't change the application status on purpose (a failed round 1 isn't always a rejection). | |
| Offers | `sp_record_offer(…, OUT id)` | Moves the application to Offer if needed. Saving again edits the same offer. Adds or moves the deadline reminder. | OUT offer_id |
| | `sp_respond_to_offer(user, app, accept, note)` | Accepted or Declined | |
| Reminders | `sp_add_reminder`, `sp_complete_reminder`, `sp_delete_reminder` | Completing is idempotent | OUT reminder_id |
| Dashboard | `sp_dashboard_stats(user, stale_days)` | Everything for the dashboard from **one snapshot** | 4 sets: KPIs, Kanban counts, funnel, 12 weeks of applications |

The housekeeping procedures (stale-application reminders, expiring postings, purging soft-deleted rows) belong with the scheduled jobs in Deliverable 8. They will also work as the fallback when a host has the event scheduler turned off.

### New error codes (continuing from the triggers' 5001–5020)

| Code | Meaning | Example message |
|---|---|---|
| 5021 | Not found, or not yours | Application not found. |
| 5022 | Duplicate | You have already applied to this job. If you deleted it, restore it instead. |
| 5023 | Invalid input | Page size must be between 1 and 50. |
| 5024 | Email already registered | An account with this email already exists. |

The Flask rule from Deliverable 6 still applies: show the message for any code from 5001 to 5099, and log anything else as a bug.

## 7.3 Techniques worth pointing out in the report

| Technique | Where | Why |
|---|---|---|
| `DECLARE EXIT HANDLER FOR SQLEXCEPTION` + `ROLLBACK` + `RESIGNAL` | Every write | All-or-nothing writes, with the original error code kept |
| `DECLARE EXIT HANDLER FOR 1062` | Register, apply, resumes, contacts | Turns a raw "Duplicate entry" into a sentence a user understands |
| `DECLARE CONTINUE HANDLER FOR NOT FOUND` | `sp_lock_application`, dashboard | A missing row is a normal case, not an error and not a warning |
| `SELECT … FOR UPDATE OF a` | Every read-then-write | Prevents race conditions without locking shared lookup rows |
| `START TRANSACTION READ ONLY` | Detail page, dashboard | Several result sets from one consistent snapshot |
| Prepared statement with `EXECUTE … USING` | `sp_search_jobs` | Lets each filter use its index. Values are always bound with `?` (injection test D4 passes). |
| `JSON_TABLE` | Interviewer lists | Inserts a whole list in one statement |
| `JOIN LATERAL` | `sp_recommend_jobs` | Reads each candidate job's skill totals by primary key |
| `INSERT … AS new_row ON DUPLICATE KEY UPDATE` | Preferences, skills, offers, saved jobs | Upsert with the MySQL 8.0.19+ syntax; the old `VALUES()` form is deprecated |
| Recursive CTE | Dashboard weekly chart | Weeks with no applications show as 0, not as a missing bar |

## 7.4 Evidence

Tested on MySQL 8.0.46 with the restricted user, on the 200,000-posting test data, with the triggers installed.

- **All 39 labelled cases and all 44 result checks pass, on two runs in a row.** The test cleans up after itself.
- **Highlights:**
  - **Ownership:** user B can't read, change, complete or default anything of user A's. The error is 5021 every time.
  - **Atomic rollback:** F1 left no partial interview.
  - **Workflow:** Applied, Screening, Interviewing, Offer, Accepted, with the right history notes ("Interview scheduled: Technical", "Offer received", "Signed"). Accepting cancelled the future round 2 and closed all 4 reminders.
  - **Matching:** `fn_match_score` = 71.4 = `v_user_job_match.match_pct` for the same user and job. With a desired salary of USD 60k a year, the chosen job (USD 2,585 a year) correctly dropped out of the recommendations.
  - **Injection:** `') OR 1=1; DROP TABLE users; --` is searched for as plain text.
  - **New user:** the dashboard returns 0 and NULL rates with no warning.
- **Timings** (best of 2–3 runs):

| Call | Time |
|---|---|
| `sp_get_application_detail` | 2 ms |
| `sp_dashboard_stats` (40 applications) | 7 ms |
| `sp_search_jobs`, filters only / newest 20 / minimum salary | 2–4 ms |
| `sp_recommend_jobs`, user with 10 skills | 24 ms |
| `fn_match_score` | 0.4 ms |
| `sp_recommend_jobs`, user with 200 skills | 440 ms |
| `sp_search_jobs` with keywords that match 120,000 of 200,000 postings | 730 ms |

> **Updated in Deliverable 11.** Keyword search now requires every word (BOOLEAN MODE, `+data +engineer`) and passes the terms as a quoted literal. On 1M postings a broad search takes about 0.6 s (was 6.4 s) and a specific one about 50 ms. See `11_queries_notes.md`, section 11.4.


**A fix made because of the test:** the first version of the search joined the label view inside the paged query. That made "newest 20 jobs" take 227 ms. Finding the page of ids on `job_postings` alone, then joining labels for those 21 rows, brought it down to **3 ms**.

**Two known limits, stated honestly:**
- **Keyword search on the test data is slow because the data is unrealistic.** Its 20 job titles use about 10 distinct words, so "database engineer" matches 60% of all postings, and MySQL has to score and sort all of them. Real postings have varied titles, so a keyword matches far fewer rows. This will be measured on the real Kaggle data in Deliverable 11. If it is still slow, the fix is to search only postings from the last 90 days.
- **Recommendation time grows with the number of skills a user has.** Typical users list 10–30 skills (24 ms for 10). The 200-skill test users are an extreme case.

## 7.5 What a strict marker might criticise, and the defence

1. **"Dynamic SQL in `sp_search_jobs` is an injection risk."**
   The SQL text is built only from fixed fragments chosen by `IF()`. Every value the user types goes through a `?` placeholder in `EXECUTE … USING`, so it can never become SQL. Test D4 proves it. The alternative, one static query with `(p IS NULL OR col = p)` for every filter, would stop MySQL from using the right index. That's the standard reason to use parameterised dynamic SQL.

2. **"Procedures that take `p_user_id` can be called with someone else's id."**
   Only Flask calls them, through the app's database account, and Flask takes the id from the signed login session. Even if the app had a bug, every procedure checks that the ids it receives belong to that user. Deliverable 9 gives the app account `EXECUTE` on the 35 public routines only, with no table rights at all. So there is no way around the checks.

3. **"Why not put all of this logic in Flask?"**
   The project brief asks for the logic to live in the database. There are also practical benefits:
   - Every client gets the same rules: the GUI, the import script and a teammate's console.
   - Each workflow is one round trip in one transaction.
   - The team can test each workflow in SQL alone (`dev/05_routines_test.sql`), without running the web app.

**Next:** Deliverable 8, `events.sql`: stale-application reminders (using `v_stale_applications`), expiring old postings, and purging soft-deleted rows. Each job will be a procedure that an event calls, with a fallback for hosts where the event scheduler is off.
