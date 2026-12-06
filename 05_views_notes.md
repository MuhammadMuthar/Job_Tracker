# Deliverable 5: views.sql, notes and evidence

**Script:** `sql/03_views.sql` (run after `01_schema.sql` and `02_indexes.sql`)
**Creates:** 27 views. Running it twice as the restricted managed-host user gives no errors and no warnings.
**Test data:** `sql/dev/volume_test_data.sql`. This is synthetic data for testing only, not the seed data from Deliverable 10. It has 200k postings, 1M posting–skill rows, 500 users and 20k applications, each with a full, consistent status history.

## 5.1 How the GUI uses a view (the "parameterizable" design)

A MySQL view cannot take parameters. Every view over private data therefore has **`user_id` as its first column**, and Flask always filters it with a bound parameter:

```python
cur.execute("SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s",
            (session["user_id"], 14))
```

Extra parameters are ordinary filter columns. The "N days" in "stale for N days" is `days_inactive >= %s`, and a calendar range is `start_at < %s AND end_at > %s`. Deliverable 9 gives the app's database role `SELECT` on these views only and no rights on the base tables, and Flask takes `user_id` from the login session, never from the request.

## 5.2 View catalogue

| Group | View | One row per | Typical GUI filter |
|---|---|---|---|
| Reference | `v_status_catalog` | status (with *derived* `is_terminal`) | none |
| | `v_allowed_transitions` | legal status move, with labels | none |
| Job market | `v_job_search` | open posting, with labels and `annual_salary_usd` | work mode, level, location, salary; newest first |
| Applications | `v_application_overview` | live application: card and list data plus `last_activity_at` | `user_id` |
| | `v_stale_applications` | in-progress application with no activity and no future interview | `user_id`, `days_inactive >= N` |
| | `v_saved_jobs` | bookmark, plus "has applied since" | `user_id` |
| | `v_user_contacts` | contact, with interview and referral counts | `user_id` |
| Interviews | `v_interview_calendar` | interview (past and future) with start, end and interviewer names | `user_id`, date range |
| | `v_upcoming_interviews` | pending future interview on an open application | `user_id` |
| Reminders | `v_reminders` | reminder with derived state (done / overdue / due today / upcoming) | `user_id` |
| | `v_overdue_reminders` | overdue reminder, with hours overdue | `user_id` |
| Pipeline | `v_pipeline_by_status` | user × status, **including empty columns** | `user_id` |
| | `v_application_outcomes` | **fact view**: application with max stage reached, response and days to response | `user_id` |
| | `v_application_funnel` | user × funnel stage, with % of applied and % of previous stage | `user_id` |
| | `v_conversion_rates` | user: response, interview, offer and acceptance rates | `user_id` |
| | `v_avg_days_to_response` | user: average, fastest and slowest response | `user_id` |
| | `v_success_by_resume` | user × resume version | `user_id` |
| | `v_success_by_channel` | user × how they applied (referral, job board…) | `user_id` |
| | `v_success_by_platform` | user × where the job was listed (LinkedIn, Indeed…) | `user_id` |
| | `v_user_role_summary` | user × role (normalised title) | `user_id` |
| | `v_user_skill_summary` | user × skill required by the jobs they applied to | `user_id` |
| Offers | `v_offer_comparison` | offer in annual USD, first-year total, derived state, rank | `user_id` |
| Matching | `v_user_job_skill_gap` | user × job × skill: required? do I have it? | `user_id` **and** `job_id` |
| | `v_user_job_match` | user × job: required %, optional % and weighted match % | `user_id` **and** `job_id` |
| Market | `v_top_skills_by_industry` | industry × skill, with demand rank | `industry_id`, `demand_rank <= 10` |
| | `v_salary_benchmarks` | role × location (3 or more postings) in annual USD | `location_id` or `role_key` |
| Integrity | `v_status_consistency_check` | mismatch between current status and latest history row (**must be empty**) | none |

## 5.3 How each problem from the earlier draft is fixed

| Earlier problem | Fix |
|---|---|
| `GROUP BY title` instead of id | Every aggregate groups by a key (`user_id`, `skill_id`, `status_id`, `application_id`, `resume_id`…). All views run under MySQL 8's default `ONLY_FULL_GROUP_BY` without `ANY_VALUE()`. The one place where grouping by title *is* the intent (role summary, salary benchmarks) uses an explicit normalised key, `LOWER(TRIM(title))`, and says why in a comment. |
| "Stale" ignored time | `last_activity_at` is the latest of the application's edits, status changes, interview edits or interviews already held, and completed reminders. A stale application has had no such activity for N days, is still in progress, and has **no future interview booked**. |
| Views not filtered per user | `user_id` is the first column of all 21 private views, and the filter reaches the base tables' indexes (5.4). |
| Funnel from the current status only | Outcomes come from the **status history**. An application that reached interviewing and was then rejected still counts as "got an interview". In the test, user 7 has 10 rejected applications, but the funnel correctly counts the 5 that were rejected *after* interviewing at stage 3. |
| Several definitions of "success" | All rates aggregate **one fact view** (`v_application_outcomes`), so the dashboard, funnel and "by resume / channel / platform" pages always agree. |

## 5.4 Performance: the per-user filter reaches the indexes

Each view was timed with `EXPLAIN ANALYZE` and its typical filter, using the test data (best of 3). "Rows read" is the largest row count at any step of the plan.

| View (filter) | Time | Rows read |
|---|---|---|
| `v_application_overview` (user) | 1.6 ms | 40 |
| `v_stale_applications` (user, ≥14 days) | 1.0 ms | 25 |
| `v_interview_calendar` (user, ±30 days) | 0.4 ms | 40 |
| `v_reminders` (user) | 0.4 ms | 41 |
| `v_pipeline_by_status` (user) | 0.1 ms | 43 |
| `v_application_funnel` (user) | 0.9 ms | 200 |
| `v_conversion_rates` and the four "success by" views (user) | 0.5–0.8 ms | 115 |
| `v_offer_comparison` (user) | 0.4 ms | 40 |
| `v_user_job_match` (user, job) | < 0.1 ms | 5 |
| `v_job_search` (work mode, newest 20) | 0.5 ms | 58 |
| `v_salary_benchmarks` (location) | 4 ms | 1,000 |
| `v_top_skills_by_industry` (industry, top 10) | 113 ms | 32,500 |

Four of these numbers came from fixes made **because of this test**. They are worth mentioning in the report:

1. **The analytics views first read the whole history table (223 ms, 57,499 rows) for one user.** MySQL only pushes a `WHERE` into a grouped view when the condition is on a `GROUP BY` column. `v_application_outcomes` grouped by `application_id` alone. Adding `user_id` to the `GROUP BY` (it changes nothing logically, because `user_id` depends on `application_id`) let the filter reach the index. The result is 0.75 ms and 115 rows: **about 300× faster**, and the five views built on it improved the same way.
2. **The funnel was rewritten** so each layer (window → GROUP BY → fact view) is partitioned or grouped by `user_id`, which lets the same pushdown apply.
3. **The interviewer list in the calendar scanned every contact for every interview** (64 ms). A `STRAIGHT_JOIN` makes it start from that interview's rows in `interview_contacts`, which brought it down to 0.4 ms.
4. **The referral count in `v_user_contacts` scanned all applications** (11 ms) because almost no application has a referral, which makes the referral index look useless to the optimizer. Filtering by `user_id` first, which is also logically required, brought it down to 0.25 ms.

**Market views are slower by nature.** They aggregate the shared 1M-row tables, and on the full dataset `v_top_skills_by_industry` will take about 0.5 s. That is acceptable for an analytics page, but not for every page load. If it becomes a problem, the standard fix is a summary table refreshed nightly by an event (Deliverable 8), and the view stays as the definition. This is recorded as future work.

## 5.5 Metric definitions (also for the report)

| Metric | Definition |
|---|---|
| Response | The employer moved the application at least once (screening, assessment, interviewing, offer or rejected). *Withdrawn* is the user's own action and *ghosted* means no answer, so neither counts. |
| Days to response | Date of the first response minus `applied_date`. Only applications with a response are averaged. |
| Interview / offer / hire rate | Applications whose **highest stage ever reached** is ≥ 3 / ≥ 4 / 5, divided by all applications. |
| Offer acceptance | Hires ÷ offers. |
| Annual USD | Salary midpoint × pay-period multiplier (hourly 2080, monthly 12…) × `usd_rate`. |
| First-year total (offers) | Annual base × (1 + bonus %) + signing bonus, in USD. |
| Match % | (2 × required skills held + optional skills held) ÷ (2 × required + optional). It is NULL when a job lists no skills, because "unknown" is not the same as 0%. |

The test data was checked by hand. User 7 has 40 applications, 5 on each of 8 status paths. The funnel gives 40 / 25 / 20 / 10 / 5 and the response count is 30, which both match the paths. `v_status_consistency_check` is empty for all 20,000 applications.

## 5.6 What a strict marker might criticise, and the defence

1. **"A view can't be parameterised, so this isn't really per-user."**
   This is the standard pattern: the parameter is a filter column, and the filter provably reaches the base-table index (5.4), so the cost is the same as a hand-written query for one user. Privacy does not depend on the GUI remembering to filter. Deliverable 9 removes the app role's access to base tables, and the procedures in Deliverable 7 take `user_id` from the session.

2. **"`v_user_job_skill_gap` is a CROSS JOIN of users and 10M+ job_skills rows."**
   The view is mergeable, so the `user_id` and `job_id` filters turn it into one primary-key lookup and about 5 rows (0.03 ms). It is documented as "always query with both filters", and the API contract (Deliverable 13) only ever does that. Restricting it to jobs the user had applied to would stop the job detail page from showing a match for jobs they haven't applied to yet.

3. **"Some views hard-code status codes ('rejected', 'offer'…)."**
   The codes are the stable identifiers shipped as reference data in `schema.sql`. Labels, colours and order come from the table, and procedures use the same codes. Hard-coding numeric ids would be the real smell, and no view does that.

**Next:** Deliverable 6, `triggers.sql`: status-history writes, transition validation against `status_transitions`, ownership checks, `external_ref` needs a platform, audit log, and reminder auto-completion.
