-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 5 · views.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run after 01_schema.sql and 02_indexes.sql:
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 03_views.sql
--
--  DESIGN RULES (each one fixes a problem from the earlier draft)
--    1. PER-USER PRIVACY. Every view over private data exposes user_id as its first
--       column. A view cannot take parameters, so the GUI always adds the filter:
--           SELECT ... FROM v_upcoming_interviews WHERE user_id = %s
--       %s is bound by mysql-connector (never string-built). Deliverable 9 grants
--       the app role SELECT on these views only, never on the base tables.
--    2. CORRECT GROUP BY. Every aggregate groups by a KEY (user_id, skill_id,
--       status_id, application_id...), never by a display name. Names are selected
--       only when they are functionally dependent on the grouped key, so the views
--       run under ONLY_FULL_GROUP_BY (the MySQL 8 default) without ANY_VALUE().
--    3. TIME-AWARE. "Stale", "overdue" and "upcoming" compare against NOW(), and
--       "stale" uses the real last-activity time, not just "has no follow-up".
--    4. SOFT DELETE. Rows with deleted_at set are excluded everywhere.
--    5. FAST WITH A FILTER. Views are written so MySQL can either MERGE them into
--       the caller's query or PUSH the user_id filter down into the grouped part
--       (derived-condition pushdown, MySQL 8.0.22+). Verified with EXPLAIN; see
--       05_views_notes.md.
--    6. ONE SOURCE OF TRUTH FOR METRICS. All success/conversion/response figures
--       are aggregates of ONE fact view, v_application_outcomes, so two screens
--       can never disagree about what "response rate" means.
--
--  MANAGED HOSTS: no DEFINER clause is written. MySQL sets DEFINER = the user
--  running this script, which needs no SUPER / SET_USER_ID. SQL SECURITY DEFINER
--  (the default) is intentional: the app role reads through the view with the
--  definer's rights and has no rights on the tables underneath (Deliverable 9).
--
--  TIME: Flask sets time_zone = '+00:00' per connection, so NOW() is UTC, which
--  matches how every DATETIME column is stored.
-- =============================================================================

SET NAMES utf8mb4;

-- Re-runnable: dropping a view never fails because another view uses it.
DROP VIEW IF EXISTS v_status_consistency_check;
DROP VIEW IF EXISTS v_salary_benchmarks;
DROP VIEW IF EXISTS v_top_skills_by_industry;
DROP VIEW IF EXISTS v_user_job_match;
DROP VIEW IF EXISTS v_user_job_skill_gap;
DROP VIEW IF EXISTS v_offer_comparison;
DROP VIEW IF EXISTS v_success_by_platform;
DROP VIEW IF EXISTS v_success_by_channel;
DROP VIEW IF EXISTS v_success_by_resume;
DROP VIEW IF EXISTS v_avg_days_to_response;
DROP VIEW IF EXISTS v_conversion_rates;
DROP VIEW IF EXISTS v_application_funnel;
DROP VIEW IF EXISTS v_application_outcomes;
DROP VIEW IF EXISTS v_pipeline_by_status;
DROP VIEW IF EXISTS v_user_skill_summary;
DROP VIEW IF EXISTS v_user_role_summary;
DROP VIEW IF EXISTS v_stale_applications;
DROP VIEW IF EXISTS v_overdue_reminders;
DROP VIEW IF EXISTS v_reminders;
DROP VIEW IF EXISTS v_upcoming_interviews;
DROP VIEW IF EXISTS v_interview_calendar;
DROP VIEW IF EXISTS v_user_contacts;
DROP VIEW IF EXISTS v_saved_jobs;
DROP VIEW IF EXISTS v_application_overview;
DROP VIEW IF EXISTS v_job_search;
DROP VIEW IF EXISTS v_allowed_transitions;
DROP VIEW IF EXISTS v_status_catalog;

-- =============================================================================
-- A. REFERENCE VIEWS (shared, tiny)
-- =============================================================================

-- Kanban columns. is_terminal is DERIVED (no outgoing transition), never stored.
CREATE VIEW v_status_catalog AS
SELECT s.status_id,
       s.code,
       s.label,
       s.sort_order,
       s.funnel_stage,
       s.outcome,
       s.color_hex,
       NOT EXISTS (SELECT 1 FROM status_transitions t
                    WHERE t.from_status_id = s.status_id) AS is_terminal
  FROM application_statuses s;

-- Legal moves with labels. The kanban board loads this once and greys out the
-- columns a card may not be dropped on (the trigger still has the final word).
CREATE VIEW v_allowed_transitions AS
SELECT t.from_status_id,
       f.code  AS from_code,
       f.label AS from_label,
       t.to_status_id,
       x.code  AS to_code,
       x.label AS to_label
  FROM status_transitions t
  JOIN application_statuses f ON f.status_id = t.from_status_id
  JOIN application_statuses x ON x.status_id = t.to_status_id;

-- =============================================================================
-- B. JOB MARKET (shared)
-- =============================================================================

-- Job search grid. Open postings only, all lookups resolved to labels, and the
-- salary converted to a comparable "annual USD midpoint":
--     midpoint      = (min + max) / 2, or whichever one is present
--     annual_usd    = midpoint x pay_periods.annual_multiplier x currencies.usd_rate
-- Mergeable (no aggregate), so the GUI's WHERE / ORDER BY / LIMIT go straight to
-- the indexes of 02_indexes.sql (Q3-Q6). Keyword search uses MATCH() on the base
-- table inside sp_search_jobs (Deliverable 7), because a FULLTEXT MATCH must name
-- the indexed columns of the table itself.
CREATE VIEW v_job_search AS
SELECT jp.job_id,
       jp.title,
       jp.company_id,
       c.name                 AS company_name,
       c.industry_id,
       ind.name               AS industry_name,
       jp.location_id,
       l.city,
       l.state_region,
       l.country_code,
       jp.platform_id,
       p.name                 AS platform_name,
       jp.employment_type_id,
       et.label               AS employment_type,
       jp.work_mode_id,
       wm.label               AS work_mode,
       jp.experience_level_id,
       el.label               AS experience_level,
       el.seniority_rank,
       jp.salary_min,
       jp.salary_max,
       jp.currency_code,
       pp.code                AS pay_period,
       ROUND((COALESCE(jp.salary_min, jp.salary_max) + COALESCE(jp.salary_max, jp.salary_min)) / 2
             * pp.annual_multiplier * cur.usd_rate, 0) AS annual_salary_usd,
       jp.posted_date,
       jp.expiry_date,
       DATEDIFF(CURRENT_DATE, jp.posted_date) AS days_since_posted,
       jp.source_url
  FROM job_postings jp
  JOIN companies              c   ON c.company_id           = jp.company_id
  LEFT JOIN industries        ind ON ind.industry_id        = c.industry_id
  LEFT JOIN locations         l   ON l.location_id          = jp.location_id
  LEFT JOIN platforms         p   ON p.platform_id          = jp.platform_id
  LEFT JOIN employment_types  et  ON et.employment_type_id  = jp.employment_type_id
  LEFT JOIN work_modes        wm  ON wm.work_mode_id        = jp.work_mode_id
  LEFT JOIN experience_levels el  ON el.experience_level_id = jp.experience_level_id
  LEFT JOIN pay_periods       pp  ON pp.pay_period_id       = jp.pay_period_id
  LEFT JOIN currencies        cur ON cur.currency_code      = jp.currency_code
 WHERE jp.closed_at IS NULL;

-- =============================================================================
-- C. APPLICATION TRACKING (per user)
-- =============================================================================

-- The workhorse: one row per live application with everything the kanban card,
-- list and detail header need. last_activity_at is the latest of:
--   * applications.updated_at  (any edit: status, notes, cover letter, priority)
--   * the latest status change (history)
--   * the latest interview edit, or an interview that has already taken place
--   * the latest reminder the user ticked off for this application
-- Correlated subqueries (not GROUP BY) keep the view MERGEABLE: with
-- WHERE user_id = ? they run only for that user's rows, each one an index lookup
-- (Q11, uq_interviews_application_round, fk_reminders_application).
CREATE VIEW v_application_overview AS
SELECT a.user_id,
       a.application_id,
       a.job_id,
       jp.title,
       c.company_id,
       c.name                    AS company_name,
       l.city,
       l.country_code,
       wm.label                  AS work_mode,
       a.status_id,
       s.code                    AS status_code,
       s.label                   AS status_label,
       s.sort_order              AS status_sort_order,
       s.outcome                 AS status_outcome,
       s.color_hex               AS status_color,
       a.priority,
       a.applied_date,
       DATEDIFF(CURRENT_DATE, a.applied_date) AS days_since_applied,
       a.resume_id,
       r.title                   AS resume_title,
       r.version_label           AS resume_version,
       a.channel_id,
       ch.label                  AS channel,
       a.referral_contact_id,
       rc.full_name              AS referral_contact_name,
       (a.cover_letter IS NOT NULL) AS has_cover_letter,
       a.notes,
       a.created_at,
       a.updated_at,
       GREATEST(
           a.updated_at,
           COALESCE((SELECT MAX(h.changed_at)
                       FROM application_status_history h
                      WHERE h.application_id = a.application_id), a.created_at),
           COALESCE((SELECT MAX(GREATEST(i.updated_at, LEAST(i.scheduled_at, NOW())))
                       FROM interviews i
                      WHERE i.application_id = a.application_id), a.created_at),
           COALESCE((SELECT MAX(rm.completed_at)
                       FROM reminders rm
                      WHERE rm.application_id = a.application_id), a.created_at)
       )                         AS last_activity_at
  FROM applications a
  JOIN job_postings          jp ON jp.job_id        = a.job_id
  JOIN companies             c  ON c.company_id     = jp.company_id
  JOIN application_statuses  s  ON s.status_id      = a.status_id
  LEFT JOIN locations        l  ON l.location_id    = jp.location_id
  LEFT JOIN work_modes       wm ON wm.work_mode_id  = jp.work_mode_id
  LEFT JOIN resumes          r  ON r.resume_id      = a.resume_id
  LEFT JOIN application_channels ch ON ch.channel_id = a.channel_id
  LEFT JOIN contacts         rc ON rc.contact_id    = a.referral_contact_id
 WHERE a.deleted_at IS NULL;

-- TRULY stale applications (fixes "stale view ignoring time").
-- Still in progress, no activity of any kind for days_inactive days, and no
-- interview booked in the future. N is a parameter of the CALLER:
--     SELECT * FROM v_stale_applications WHERE user_id = %s AND days_inactive >= %s
-- (default N = 14 in the GUI; the stale-reminder event in Deliverable 8 uses the
-- same view, so the screen and the automation agree.)
CREATE VIEW v_stale_applications AS
SELECT o.user_id,
       o.application_id,
       o.title,
       o.company_name,
       o.status_code,
       o.status_label,
       o.applied_date,
       o.last_activity_at,
       DATEDIFF(NOW(), o.last_activity_at) AS days_inactive
  FROM v_application_overview o
 WHERE o.status_outcome = 'in_progress'
   AND NOT EXISTS (SELECT 1 FROM interviews i
                    WHERE i.application_id = o.application_id
                      AND i.outcome = 'pending'
                      AND i.scheduled_at >= NOW());

-- Saved (bookmarked) jobs with whether the user has applied since.
CREATE VIEW v_saved_jobs AS
SELECT sj.user_id,
       sj.job_id,
       jp.title,
       c.name           AS company_name,
       l.city,
       l.country_code,
       sj.saved_at,
       sj.note,
       (jp.closed_at IS NULL) AS is_open,
       EXISTS (SELECT 1 FROM applications a
                WHERE a.user_id = sj.user_id
                  AND a.job_id  = sj.job_id
                  AND a.deleted_at IS NULL) AS has_applied
  FROM saved_jobs sj
  JOIN job_postings   jp ON jp.job_id     = sj.job_id
  JOIN companies      c  ON c.company_id  = jp.company_id
  LEFT JOIN locations l  ON l.location_id = jp.location_id;

-- Contacts screen: address book with company and how often each person was involved.
CREATE VIEW v_user_contacts AS
SELECT ct.user_id,
       ct.contact_id,
       ct.full_name,
       ct.job_title,
       ct.company_id,
       c.name       AS company_name,
       ct.email,
       ct.phone,
       ct.linkedin_url,
       ct.notes,
       (SELECT COUNT(*) FROM interview_contacts ic
         WHERE ic.contact_id = ct.contact_id)          AS interviews_involved,
       (SELECT COUNT(*) FROM applications a          -- user_id first: uses the user's
         WHERE a.user_id             = ct.user_id      -- index even when almost no
           AND a.referral_contact_id = ct.contact_id   -- application has a referral
           AND a.deleted_at IS NULL)                   AS referrals_given,
       ct.created_at
  FROM contacts ct
  LEFT JOIN companies c ON c.company_id = ct.company_id
 WHERE ct.deleted_at IS NULL;

-- =============================================================================
-- D. INTERVIEWS AND REMINDERS (per user)
-- =============================================================================

-- FullCalendar feed: every interview (past and future). The calendar asks for a
-- visible range:  WHERE user_id = %s AND start_at < %s AND end_at > %s
-- Interviewer names come from contacts (fixes "interviewer stored as free text").
CREATE VIEW v_interview_calendar AS
SELECT a.user_id,
       i.interview_id,
       i.application_id,
       CONCAT(it.label, ' - ', c.name)           AS event_title,
       jp.title                                  AS job_title,
       c.name                                    AS company_name,
       i.round_no,
       it.code                                   AS interview_type_code,
       it.label                                  AS interview_type,
       i.mode,
       i.scheduled_at                            AS start_at,
       DATE_ADD(i.scheduled_at, INTERVAL i.duration_minutes MINUTE) AS end_at,
       i.duration_minutes,
       i.location_or_link,
       i.outcome,
       s.outcome                                 AS application_outcome,
       (SELECT GROUP_CONCAT(ct.full_name ORDER BY ct.full_name SEPARATOR ', ')
          FROM interview_contacts ic
          STRAIGHT_JOIN contacts ct ON ct.contact_id = ic.contact_id
         WHERE ic.interview_id = i.interview_id)  AS interviewers   -- STRAIGHT_JOIN: start from this
                                                     -- interview's rows (PK prefix), see notes 5.4
  FROM interviews i
  JOIN applications    a  ON a.application_id     = i.application_id
  JOIN job_postings    jp ON jp.job_id            = a.job_id
  JOIN companies       c  ON c.company_id         = jp.company_id
  JOIN interview_types it ON it.interview_type_id = i.interview_type_id
  JOIN application_statuses s ON s.status_id      = a.status_id
 WHERE a.deleted_at IS NULL;

-- Dashboard "next up" list: future, still-pending interviews of applications
-- that are still open (an interview left on a rejected/withdrawn application
-- is not "upcoming").
CREATE VIEW v_upcoming_interviews AS
SELECT cal.user_id,
       cal.interview_id,
       cal.application_id,
       cal.job_title,
       cal.company_name,
       cal.round_no,
       cal.interview_type,
       cal.mode,
       cal.start_at,
       cal.end_at,
       cal.location_or_link,
       cal.interviewers,
       TIMESTAMPDIFF(HOUR, NOW(), cal.start_at) AS hours_until
  FROM v_interview_calendar cal
 WHERE cal.outcome  = 'pending'
   AND cal.start_at >= NOW()
   AND cal.application_outcome <> 'closed';

-- Reminders screen. "Done" and "overdue" are DERIVED from completed_at / due_at.
-- A reminder about an interview is linked to its application through the interview.
CREATE VIEW v_reminders AS
SELECT rm.user_id,
       rm.reminder_id,
       rm.title,
       rm.reminder_type,
       rm.created_by,
       rm.due_at,
       rm.completed_at,
       CASE
           WHEN rm.completed_at IS NOT NULL       THEN 'done'
           WHEN rm.due_at <  NOW()                THEN 'overdue'
           WHEN DATE(rm.due_at) = CURRENT_DATE    THEN 'due_today'
           ELSE                                        'upcoming'
       END                                        AS reminder_state,
       COALESCE(rm.application_id, i.application_id) AS application_id,
       rm.interview_id,
       jp.title                                   AS job_title,
       c.name                                     AS company_name
  FROM reminders rm
  LEFT JOIN interviews   i  ON i.interview_id    = rm.interview_id
  LEFT JOIN applications a  ON a.application_id  = COALESCE(rm.application_id, i.application_id)
  LEFT JOIN job_postings jp ON jp.job_id         = a.job_id
  LEFT JOIN companies    c  ON c.company_id      = jp.company_id
 WHERE a.application_id IS NULL OR a.deleted_at IS NULL;

-- Overdue = not done and the due time has passed (time-aware, per user).
CREATE VIEW v_overdue_reminders AS
SELECT r.user_id,
       r.reminder_id,
       r.title,
       r.reminder_type,
       r.created_by,
       r.due_at,
       TIMESTAMPDIFF(HOUR, r.due_at, NOW()) AS hours_overdue,
       r.application_id,
       r.interview_id,
       r.job_title,
       r.company_name
  FROM v_reminders r
 WHERE r.reminder_state = 'overdue';

-- =============================================================================
-- E. PIPELINE AND OUTCOME ANALYTICS (per user)
-- =============================================================================

-- Kanban column counts, INCLUDING empty columns (a status with 0 cards still
-- appears), so the board and the bar chart always show every status in order.
-- Grouped by keys (u.user_id, s.status_id); labels depend on status_id.
CREATE VIEW v_pipeline_by_status AS
SELECT u.user_id,
       s.status_id,
       s.code       AS status_code,
       s.label      AS status_label,
       s.sort_order,
       s.color_hex,
       COUNT(a.application_id) AS applications
  FROM users u
  CROSS JOIN application_statuses s
  LEFT JOIN applications a
         ON a.user_id    = u.user_id
        AND a.status_id  = s.status_id
        AND a.deleted_at IS NULL
 WHERE u.deleted_at IS NULL
 GROUP BY u.user_id, s.status_id;

-- THE FACT VIEW: one row per live application with every outcome measure,
-- computed from the full status HISTORY, not the current status. That matters:
-- an application that reached "interviewing" and was then rejected still counts
-- as "got an interview".
--   max_stage         highest funnel stage ever reached (1 applied ... 5 hired)
--   got_response      the employer moved it at least once (screening, assessment,
--                     interviewing, offer or rejected). Withdrawn = the user's own
--                     action; ghosted = absence of a response; neither counts.
--   first_response_at time of that first employer move
--   days_to_response  first_response_at - applied_date
-- Grouped by (a.user_id, a.application_id). application_id alone is the key and
-- every other column depends on it (jp.platform_id via the PK join), but user_id
-- is ALSO listed so that MySQL can push "WHERE user_id = ?" from any outer query
-- down into this view's WHERE (only conditions on GROUP BY columns are pushed).
-- Without it every per-user analytics query read the whole history table.
CREATE VIEW v_application_outcomes AS
SELECT a.user_id,
       a.application_id,
       a.resume_id,
       a.channel_id,
       jp.platform_id,
       a.status_id,
       a.applied_date,
       MAX(s.funnel_stage)                                   AS max_stage,
       MIN(CASE WHEN s.code IN ('screening','assessment','interviewing','offer','rejected')
                THEN h.changed_at END)                       AS first_response_at,
       (MIN(CASE WHEN s.code IN ('screening','assessment','interviewing','offer','rejected')
                 THEN h.changed_at END) IS NOT NULL)         AS got_response,
       DATEDIFF(MIN(CASE WHEN s.code IN ('screening','assessment','interviewing','offer','rejected')
                         THEN h.changed_at END),
                a.applied_date)                              AS days_to_response
  FROM applications a
  JOIN job_postings jp               ON jp.job_id        = a.job_id
  JOIN application_status_history h  ON h.application_id = a.application_id
  JOIN application_statuses s        ON s.status_id      = h.to_status_id
 WHERE a.deleted_at IS NULL
 GROUP BY a.user_id, a.application_id;

-- Funnel chart: how many applications REACHED each stage, plus conversion from
-- the previous stage (LAG) and from the top of the funnel (FIRST_VALUE).
-- Stage names come from the data: the first status (by sort_order) of each stage.
-- Every layer is grouped or partitioned by user_id, so "WHERE user_id = ?" is
-- pushed through the window, the GROUP BY and into v_application_outcomes.
-- A user with no applications gets no rows (the GUI shows an empty funnel).
CREATE VIEW v_application_funnel AS
SELECT f.user_id,
       f.funnel_stage,
       f.stage_label,
       f.applications_reached,
       ROUND(100 * f.applications_reached
             / NULLIF(FIRST_VALUE(f.applications_reached)
                      OVER (PARTITION BY f.user_id ORDER BY f.funnel_stage), 0), 1) AS pct_of_applied,
       ROUND(100 * f.applications_reached
             / NULLIF(LAG(f.applications_reached)
                      OVER (PARTITION BY f.user_id ORDER BY f.funnel_stage), 0), 1) AS pct_of_previous_stage
  FROM (SELECT o.user_id,
               st.funnel_stage,
               st.stage_label,
               SUM(o.max_stage >= st.funnel_stage) AS applications_reached
          FROM v_application_outcomes o
          CROSS JOIN (SELECT s.funnel_stage,
                             (SELECT s2.label FROM application_statuses s2
                               WHERE s2.funnel_stage = s.funnel_stage
                               ORDER BY s2.sort_order LIMIT 1) AS stage_label
                        FROM application_statuses s
                       WHERE s.funnel_stage IS NOT NULL
                       GROUP BY s.funnel_stage) st
         GROUP BY o.user_id, st.funnel_stage, st.stage_label) f;

-- One row per user: headline conversion rates for the dashboard cards.
CREATE VIEW v_conversion_rates AS
SELECT o.user_id,
       COUNT(*)                                            AS applications,
       SUM(o.got_response)                                 AS responses,
       SUM(o.max_stage >= 3)                               AS interviews,
       SUM(o.max_stage >= 4)                               AS offers,
       SUM(o.max_stage >= 5)                               AS hires,
       ROUND(100 * SUM(o.got_response)   / COUNT(*), 1)    AS response_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 3) / COUNT(*), 1)    AS interview_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 4) / COUNT(*), 1)    AS offer_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 5)
             / NULLIF(SUM(o.max_stage >= 4), 0), 1)        AS offer_acceptance_pct
  FROM v_application_outcomes o
 GROUP BY o.user_id;

-- Average days from applying to the employer's first move, per user.
-- Only applications that got a response are averaged (a non-response has no time).
CREATE VIEW v_avg_days_to_response AS
SELECT o.user_id,
       COUNT(*)                          AS responses,
       ROUND(AVG(o.days_to_response), 1) AS avg_days_to_response,
       MIN(o.days_to_response)           AS fastest_days,
       MAX(o.days_to_response)           AS slowest_days
  FROM v_application_outcomes o
 WHERE o.got_response = 1
 GROUP BY o.user_id;

-- Which RESUME VERSION works best? (NULL resume = applied without one.)
CREATE VIEW v_success_by_resume AS
SELECT o.user_id,
       o.resume_id,
       COALESCE(MIN(r.title), '(no resume)')            AS resume_title,
       MIN(r.version_label)                             AS resume_version,
       COUNT(*)                                         AS applications,
       ROUND(100 * SUM(o.got_response)   / COUNT(*), 1) AS response_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 3) / COUNT(*), 1) AS interview_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 4) / COUNT(*), 1) AS offer_rate_pct
  FROM v_application_outcomes o
  LEFT JOIN resumes r ON r.resume_id = o.resume_id
 GROUP BY o.user_id, o.resume_id;

-- Which CHANNEL works best (referral vs job board vs ...)? "How I applied."
CREATE VIEW v_success_by_channel AS
SELECT o.user_id,
       o.channel_id,
       COALESCE(MIN(ch.label), '(not recorded)')        AS channel,
       COUNT(*)                                         AS applications,
       ROUND(100 * SUM(o.got_response)   / COUNT(*), 1) AS response_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 3) / COUNT(*), 1) AS interview_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 4) / COUNT(*), 1) AS offer_rate_pct
  FROM v_application_outcomes o
  LEFT JOIN application_channels ch ON ch.channel_id = o.channel_id
 GROUP BY o.user_id, o.channel_id;

-- Which PLATFORM's postings work best (LinkedIn vs Indeed ...)? "Where it was listed."
CREATE VIEW v_success_by_platform AS
SELECT o.user_id,
       o.platform_id,
       COALESCE(MIN(p.name), '(unknown)')               AS platform,
       COUNT(*)                                         AS applications,
       ROUND(100 * SUM(o.got_response)   / COUNT(*), 1) AS response_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 3) / COUNT(*), 1) AS interview_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 4) / COUNT(*), 1) AS offer_rate_pct
  FROM v_application_outcomes o
  LEFT JOIN platforms p ON p.platform_id = o.platform_id
 GROUP BY o.user_id, o.platform_id;

-- Role summary, grouped by a KEY: (user_id, role_key) where role_key is the
-- normalised job title. Grouping by title IS the intent here (several postings
-- for "Data Analyst" are one role), so it is made explicit and normalised,
-- instead of grouping by raw title text by accident. Counts use application_id.
CREATE VIEW v_user_role_summary AS
SELECT o.user_id,
       LOWER(TRIM(jp.title))                AS role_key,
       MIN(jp.title)                        AS example_title,
       COUNT(*)                             AS applications,
       COUNT(DISTINCT jp.company_id)        AS companies,
       SUM(o.got_response)                  AS responses,
       SUM(o.max_stage >= 3)                AS interviews,
       SUM(o.max_stage >= 4)                AS offers
  FROM v_application_outcomes o
  JOIN applications a  ON a.application_id = o.application_id
  JOIN job_postings jp ON jp.job_id        = a.job_id
 GROUP BY o.user_id, LOWER(TRIM(jp.title));

-- Skill summary across the jobs the user applied to: which skills do my target
-- jobs ask for, how often, and do I have them? Grouped by (user_id, skill_id);
-- s.name and the user's proficiency depend on that key.
CREATE VIEW v_user_skill_summary AS
SELECT a.user_id,
       s.skill_id,
       s.name                                   AS skill_name,
       sc.name                                  AS skill_category,
       COUNT(*)                                 AS applications_requiring,
       SUM(js.is_required)                      AS times_required,
       MAX(us.proficiency)                      AS my_proficiency,
       (MAX(us.skill_id) IS NOT NULL)           AS i_have_it
  FROM applications a
  JOIN job_skills js            ON js.job_id   = a.job_id
  JOIN skills s                 ON s.skill_id  = js.skill_id
  LEFT JOIN skill_categories sc ON sc.skill_category_id = s.skill_category_id
  LEFT JOIN user_skills us      ON us.user_id  = a.user_id
                               AND us.skill_id = js.skill_id
 WHERE a.deleted_at IS NULL
 GROUP BY a.user_id, s.skill_id;

-- =============================================================================
-- F. OFFERS (per user)
-- =============================================================================

-- Side-by-side offer comparison on one scale (annual USD), ranked per user.
--   first_year_total_usd = base x multiplier x (1 + bonus%) + signing bonus, in USD
--   offer_state is DERIVED from the application status (offers has no status).
CREATE VIEW v_offer_comparison AS
SELECT x.*,
       RANK() OVER (PARTITION BY x.user_id
                    ORDER BY x.first_year_total_usd DESC) AS rank_by_total
  FROM (SELECT a.user_id,
               ofr.offer_id,
               ofr.application_id,
               jp.title,
               c.name                                       AS company_name,
               ofr.base_salary,
               ofr.currency_code,
               pp.code                                      AS pay_period,
               ROUND(ofr.base_salary * pp.annual_multiplier, 2)               AS annual_base,
               ROUND(ofr.base_salary * pp.annual_multiplier * cur.usd_rate, 0) AS annual_base_usd,
               ofr.signing_bonus,
               ofr.annual_bonus_pct,
               ROUND(( ofr.base_salary * pp.annual_multiplier
                       * (1 + COALESCE(ofr.annual_bonus_pct, 0) / 100)
                     + COALESCE(ofr.signing_bonus, 0)) * cur.usd_rate, 0)    AS first_year_total_usd,
               ofr.equity_description,
               ofr.benefits_summary,
               ofr.received_date,
               ofr.start_date,
               ofr.response_deadline,
               DATEDIFF(ofr.response_deadline, CURRENT_DATE) AS days_to_decide,
               CASE s.code
                   WHEN 'offer'     THEN 'pending'
                   WHEN 'accepted'  THEN 'accepted'
                   WHEN 'declined'  THEN 'declined'
                   WHEN 'rejected'  THEN 'rescinded'
                   WHEN 'withdrawn' THEN 'withdrawn'
                   ELSE s.code
               END                                          AS offer_state
          FROM offers ofr
          JOIN applications a          ON a.application_id = ofr.application_id
          JOIN application_statuses s  ON s.status_id      = a.status_id
          JOIN job_postings jp         ON jp.job_id        = a.job_id
          JOIN companies c             ON c.company_id     = jp.company_id
          JOIN pay_periods pp          ON pp.pay_period_id = ofr.pay_period_id
          JOIN currencies cur          ON cur.currency_code = ofr.currency_code
         WHERE a.deleted_at IS NULL) x;

-- =============================================================================
-- G. SKILL MATCHING (per user x job)
-- =============================================================================

-- Skill gap for ANY job, not just ones applied to (job detail page):
--     SELECT * FROM v_user_job_skill_gap WHERE user_id = %s AND job_id = %s
-- The CROSS JOIN looks large, but the view is MERGEABLE: with both filters MySQL
-- reads one users row by PK and that job's skills by the job_skills PK prefix,
-- so it touches only ~5-20 rows. It must always be queried with BOTH filters
-- (the API contract in Deliverable 13 does exactly that).
CREATE VIEW v_user_job_skill_gap AS
SELECT u.user_id,
       js.job_id,
       js.skill_id,
       s.name                           AS skill_name,
       js.is_required,
       us.proficiency                   AS my_proficiency,
       (us.skill_id IS NOT NULL)        AS i_have_it
  FROM users u
  CROSS JOIN job_skills js
  JOIN skills s            ON s.skill_id  = js.skill_id
  LEFT JOIN user_skills us ON us.user_id  = u.user_id
                          AND us.skill_id = js.skill_id;

-- Match score per (user, job): % of required and of optional skills the user has.
--   match_pct = weighted, required skills count double:
--               (2 x required_have + optional_have) / (2 x required_total + optional_total)
-- fn_match_score() in Deliverable 7 implements the SAME formula for ranking.
-- A job with no listed skills has match_pct NULL ("unknown"), not 0 or 100.
CREATE VIEW v_user_job_match AS
SELECT g.user_id,
       g.job_id,
       SUM(g.is_required)                                AS required_total,
       SUM(g.is_required AND g.i_have_it)                AS required_have,
       SUM(NOT g.is_required)                            AS optional_total,
       SUM(NOT g.is_required AND g.i_have_it)            AS optional_have,
       ROUND(100 * SUM(g.is_required AND g.i_have_it)
             / NULLIF(SUM(g.is_required), 0), 1)         AS required_match_pct,
       ROUND(100 * SUM(NOT g.is_required AND g.i_have_it)
             / NULLIF(SUM(NOT g.is_required), 0), 1)     AS optional_match_pct,
       ROUND(100 * (2 * SUM(g.is_required AND g.i_have_it) + SUM(NOT g.is_required AND g.i_have_it))
             / NULLIF(2 * SUM(g.is_required) + SUM(NOT g.is_required), 0), 1) AS match_pct
  FROM v_user_job_skill_gap g
 GROUP BY g.user_id, g.job_id;

-- =============================================================================
-- H. MARKET ANALYTICS (shared, read by everyone and by analyst_readonly)
--    These aggregate the 1M-row tables. They are meant for an analytics page
--    filtered by industry / location, not for every page load; see the notes for
--    the summary-table option if they become slow on the full dataset.
-- =============================================================================

-- Top skills in demand per industry, over OPEN postings, with a dense rank:
--     SELECT * FROM v_top_skills_by_industry WHERE industry_id = %s AND demand_rank <= 10
-- Inner GROUP BY on keys (industry_id, skill_id); names joined afterwards.
CREATE VIEW v_top_skills_by_industry AS
SELECT d.industry_id,
       ind.name           AS industry_name,
       d.skill_id,
       s.name             AS skill_name,
       sc.name            AS skill_category,
       d.open_postings,
       d.required_in,
       DENSE_RANK() OVER (PARTITION BY d.industry_id ORDER BY d.open_postings DESC) AS demand_rank
  FROM (SELECT c.industry_id,
               js.skill_id,
               COUNT(*)            AS open_postings,
               SUM(js.is_required) AS required_in
          FROM job_skills js
          JOIN job_postings jp ON jp.job_id     = js.job_id
          JOIN companies c     ON c.company_id  = jp.company_id
         WHERE jp.closed_at IS NULL
           AND c.industry_id IS NOT NULL
         GROUP BY c.industry_id, js.skill_id) d
  JOIN industries ind           ON ind.industry_id = d.industry_id
  JOIN skills s                 ON s.skill_id      = d.skill_id
  LEFT JOIN skill_categories sc ON sc.skill_category_id = s.skill_category_id;

-- Salary benchmarks by role and location, in annual USD so hourly, monthly and
-- yearly postings in different currencies are comparable. Groups with fewer than
-- 3 postings are hidden: an "average" of one posting is not a benchmark.
--     SELECT * FROM v_salary_benchmarks WHERE location_id = %s ORDER BY postings DESC
-- location_id NULL = remote / not stated.
CREATE VIEW v_salary_benchmarks AS
SELECT b.role_key,
       b.example_title,
       b.location_id,
       COALESCE(l.city, '(remote / not stated)') AS city,
       l.country_code,
       b.postings,
       b.min_annual_usd,
       b.avg_annual_usd,
       b.max_annual_usd
  FROM (SELECT LOWER(TRIM(jp.title)) AS role_key,
               MIN(jp.title)         AS example_title,
               jp.location_id,
               COUNT(*)              AS postings,
               ROUND(MIN((COALESCE(jp.salary_min, jp.salary_max) + COALESCE(jp.salary_max, jp.salary_min)) / 2
                         * pp.annual_multiplier * cur.usd_rate), 0) AS min_annual_usd,
               ROUND(AVG((COALESCE(jp.salary_min, jp.salary_max) + COALESCE(jp.salary_max, jp.salary_min)) / 2
                         * pp.annual_multiplier * cur.usd_rate), 0) AS avg_annual_usd,
               ROUND(MAX((COALESCE(jp.salary_min, jp.salary_max) + COALESCE(jp.salary_max, jp.salary_min)) / 2
                         * pp.annual_multiplier * cur.usd_rate), 0) AS max_annual_usd
          FROM job_postings jp
          JOIN pay_periods pp ON pp.pay_period_id = jp.pay_period_id
          JOIN currencies cur ON cur.currency_code = jp.currency_code
         WHERE jp.closed_at IS NULL
           AND cur.usd_rate IS NOT NULL
           AND (jp.salary_min IS NOT NULL OR jp.salary_max IS NOT NULL)
         GROUP BY LOWER(TRIM(jp.title)), jp.location_id
        HAVING COUNT(*) >= 3) b
  LEFT JOIN locations l ON l.location_id = b.location_id;

-- =============================================================================
-- I. INTEGRITY CHECK (admin / test script)
-- =============================================================================

-- Proof for denormalization D1: applications.status_id must equal the to_status
-- of the latest history row. This view must ALWAYS be empty (Deliverable 14).
CREATE VIEW v_status_consistency_check AS
SELECT a.application_id,
       a.status_id AS current_status_id,
       (SELECT h.to_status_id
          FROM application_status_history h
         WHERE h.application_id = a.application_id
         ORDER BY h.changed_at DESC, h.history_id DESC
         LIMIT 1)  AS latest_history_status_id
  FROM applications a
HAVING latest_history_status_id IS NULL
    OR latest_history_status_id <> current_status_id;
