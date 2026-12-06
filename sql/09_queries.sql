-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 11 · queries.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  18 showcase queries. READ-ONLY: safe to run on the shared database at any
--  time, by the owner, a teammate (jt_dev2/3) or the analyst account for the
--  market queries (section B).
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED --table <db> < 09_queries.sql
--
--  Needs 01 ... 08 (the demo users of 08_seed supply section A). Section B is
--  meant for the imported job market (1M postings) but also runs on the 200
--  seeded postings.
--
--  The before/after-indexing EXPLAIN comparisons are in
--  dev/09_explain_before_after.sql: they switch indexes INVISIBLE for a moment,
--  so they belong on a local copy, never on the shared database.
--
--  Technique index (each query's header names its techniques):
--    JOINs (inner, LEFT, self, anti-join) .... Q1 Q6 Q9 Q11 Q15 Q17 Q18
--    subqueries (scalar, correlated, EXISTS,
--                derived tables) .............. Q5 Q6 Q8 Q9 Q13 Q17
--    rewritten for speed on 1M rows ........... Q10 Q11 Q13 (see 11_queries_notes.md)
--    CTEs (plain, chained, RECURSIVE) ......... Q2 Q3 Q5 Q10 Q12 Q15 Q16 Q17
--    window functions ......................... Q1 LAG · Q2 running SUM · Q3 LAG · Q4 RANK/DENSE_RANK
--                                               Q5 ROW_NUMBER+COUNT (median) · Q10 ROW_NUMBER
--                                               Q11 NTILE/PERCENT_RANK · Q12 moving AVG · Q13 RANK
--    aggregation (conditional, ROLLUP) ........ Q3 Q7 Q8 Q13 Q14
--    FULLTEXT relevance ....................... Q14
--    JSON aggregation for the GUI ............. Q16
-- =============================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';

-- The demo user most queries in section A look at (any user_id works).
SET @user_id = (SELECT user_id FROM users WHERE email = 'ayesha@demo.jobtracker.test');

-- =============================================================================
--  A. ONE USER'S JOB SEARCH
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Q1  Status timeline with the days spent in each step
--     Techniques: JOIN, window LAG() partitioned per application.
--     Question: "How long did each application sit in each status?"
--     LAG() reads the previous history row of the SAME application, so the gap
--     is computed in one pass with no self-join.
-- -----------------------------------------------------------------------------
SELECT a.application_id,
       jp.title,
       h.changed_at,
       s_from.label                                   AS from_status,
       s_to.label                                     AS to_status,
       DATEDIFF(h.changed_at,
                LAG(h.changed_at) OVER w)             AS days_since_previous_step,
       h.change_note
  FROM application_status_history h
  JOIN applications        a      ON a.application_id = h.application_id
  JOIN job_postings        jp     ON jp.job_id        = a.job_id
  JOIN application_statuses s_to  ON s_to.status_id   = h.to_status_id
  LEFT JOIN application_statuses s_from ON s_from.status_id = h.from_status_id
 WHERE a.user_id = @user_id
   AND a.deleted_at IS NULL
WINDOW w AS (PARTITION BY h.application_id ORDER BY h.changed_at, h.history_id)
 ORDER BY a.application_id, h.changed_at, h.history_id;

-- -----------------------------------------------------------------------------
-- Q2  Applications per week with a running total, including EMPTY weeks
--     Techniques: RECURSIVE CTE (calendar), LEFT JOIN, running SUM() OVER.
--     A GROUP BY alone would skip weeks with no applications and the chart
--     would join the dots across them; the recursive CTE produces every week.
-- -----------------------------------------------------------------------------
WITH RECURSIVE
bounds AS (
    SELECT MIN(applied_date) - INTERVAL WEEKDAY(MIN(applied_date)) DAY AS first_monday
      FROM applications
     WHERE user_id = @user_id AND deleted_at IS NULL
),
weeks (week_start) AS (
    SELECT first_monday FROM bounds WHERE first_monday IS NOT NULL
    UNION ALL
    SELECT week_start + INTERVAL 7 DAY FROM weeks
     WHERE week_start + INTERVAL 7 DAY <= CURRENT_DATE
),
per_week AS (
    SELECT applied_date - INTERVAL WEEKDAY(applied_date) DAY AS week_start,
           COUNT(*)                                         AS applications
      FROM applications
     WHERE user_id = @user_id AND deleted_at IS NULL
     GROUP BY week_start
)
SELECT w.week_start,
       COALESCE(p.applications, 0)                                  AS applications,
       SUM(COALESCE(p.applications, 0)) OVER (ORDER BY w.week_start) AS running_total
  FROM weeks w
  LEFT JOIN per_week p ON p.week_start = w.week_start
 ORDER BY w.week_start;

-- -----------------------------------------------------------------------------
-- Q3  Funnel with stage-to-stage conversion
--     Techniques: chained CTEs, conditional aggregation, LAG() over stages.
--     "Reached a stage" uses the HISTORY, not the current status: a rejected
--     application that was interviewed still counts as reaching interviews.
-- -----------------------------------------------------------------------------
WITH reached AS (
    SELECT a.application_id, MAX(s.funnel_stage) AS max_stage
      FROM applications a
      JOIN application_status_history h ON h.application_id = a.application_id
      JOIN application_statuses s       ON s.status_id      = h.to_status_id
     WHERE a.user_id = @user_id AND a.deleted_at IS NULL
     GROUP BY a.application_id
),
stages AS (
    SELECT st.funnel_stage,
           GROUP_CONCAT(st.label ORDER BY st.sort_order SEPARATOR ' / ') AS stage_label,  -- stage 2 = Screening / Assessment
           (SELECT COUNT(*) FROM reached r WHERE r.max_stage >= st.funnel_stage) AS reached
      FROM application_statuses st
     WHERE st.funnel_stage IS NOT NULL
     GROUP BY st.funnel_stage
)
SELECT funnel_stage,
       stage_label,
       reached,
       ROUND(100 * reached / FIRST_VALUE(reached) OVER (ORDER BY funnel_stage), 1)   AS pct_of_applied,
       ROUND(100 * reached / NULLIF(LAG(reached) OVER (ORDER BY funnel_stage), 0), 1) AS pct_of_previous
  FROM stages
 ORDER BY funnel_stage;

-- -----------------------------------------------------------------------------
-- Q4  Every demo user's offers ranked by first-year value in USD
--     Techniques: JOINs, arithmetic across lookups, RANK() and DENSE_RANK().
--     Salaries arrive in different currencies and pay periods (AED monthly,
--     PKR monthly...). Both are normalised through their lookup tables
--     (currencies.usd_rate, pay_periods.annual_multiplier) before ranking.
-- -----------------------------------------------------------------------------
SELECT u.full_name,
       c.name                                                    AS company,
       jp.title,
       CONCAT(o.currency_code, ' ', FORMAT(o.base_salary, 0), ' ', pp.label) AS offered,
       ROUND((o.base_salary * pp.annual_multiplier + COALESCE(o.signing_bonus, 0)) * cur.usd_rate)
                                                                 AS first_year_usd,
       st.label                                                  AS state,
       RANK()       OVER (PARTITION BY u.user_id
                          ORDER BY (o.base_salary * pp.annual_multiplier + COALESCE(o.signing_bonus, 0))
                                   * cur.usd_rate DESC)          AS rank_for_user,
       DENSE_RANK() OVER (ORDER BY ROUND((o.base_salary * pp.annual_multiplier) * cur.usd_rate, -3) DESC)
                                                                 AS overall_band
  FROM offers o
  JOIN applications         a   ON a.application_id = o.application_id
  JOIN users                u   ON u.user_id        = a.user_id
  JOIN job_postings         jp  ON jp.job_id        = a.job_id
  JOIN companies            c   ON c.company_id     = jp.company_id
  JOIN pay_periods          pp  ON pp.pay_period_id = o.pay_period_id
  JOIN currencies           cur ON cur.currency_code = o.currency_code
  JOIN application_statuses st  ON st.status_id     = a.status_id
 WHERE a.deleted_at IS NULL
 ORDER BY u.full_name, rank_for_user;

-- -----------------------------------------------------------------------------
-- Q5  Median days until the FIRST response, per user
--     Techniques: CTE, correlated subquery, ROW_NUMBER() + COUNT() OVER to
--     find the median (MySQL has no MEDIAN() aggregate).
--     The first response is the first history row after 'applied'. The median
--     is used because one ghosted month would drag an average far off.
-- -----------------------------------------------------------------------------
WITH first_response AS (
    SELECT a.user_id,
           a.application_id,
           DATEDIFF((SELECT MIN(h.changed_at)
                       FROM application_status_history h
                      WHERE h.application_id = a.application_id
                        AND h.from_status_id IS NOT NULL),       -- skip the initial 'applied' row
                    a.applied_date) AS days_to_response
      FROM applications a
     WHERE a.deleted_at IS NULL
),
ordered AS (
    SELECT user_id, days_to_response,
           ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY days_to_response) AS rn,
           COUNT(*)     OVER (PARTITION BY user_id)                           AS n
      FROM first_response
     WHERE days_to_response IS NOT NULL
)
SELECT u.full_name,
       MAX(o.n)                                    AS applications_with_a_response,
       AVG(o.days_to_response)                     AS median_days_to_response   -- mean of the 1 or 2 middle rows
  FROM ordered o
  JOIN users u ON u.user_id = o.user_id
 WHERE o.rn IN (FLOOR((o.n + 1) / 2), CEIL((o.n + 1) / 2))
 GROUP BY u.user_id, u.full_name
 ORDER BY median_days_to_response;

-- -----------------------------------------------------------------------------
-- Q6  Applications that never got ANY reply after 14 days
--     Techniques: anti-join with NOT EXISTS, correlated subquery.
--     NOT EXISTS (not NOT IN) so a NULL can never silently empty the result.
-- -----------------------------------------------------------------------------
SELECT a.application_id,
       jp.title,
       c.name                                AS company,
       a.applied_date,
       DATEDIFF(CURRENT_DATE, a.applied_date) AS days_waiting,
       st.label                              AS current_status
  FROM applications a
  JOIN job_postings jp         ON jp.job_id    = a.job_id
  JOIN companies    c          ON c.company_id = jp.company_id
  JOIN application_statuses st ON st.status_id = a.status_id
 WHERE a.user_id = @user_id
   AND a.deleted_at IS NULL
   AND a.applied_date <= CURRENT_DATE - INTERVAL 14 DAY
   AND NOT EXISTS (SELECT 1
                     FROM application_status_history h
                     JOIN application_statuses s ON s.status_id = h.to_status_id
                    WHERE h.application_id = a.application_id
                      AND s.code NOT IN ('applied', 'ghosted'))
 ORDER BY days_waiting DESC;

-- -----------------------------------------------------------------------------
-- Q7  Interview pass rate by interview type, with a total row
--     Techniques: conditional aggregation, GROUP BY ... WITH ROLLUP, GROUPING().
--     Only decided interviews count (pending, cancelled and no-show are left out).
-- -----------------------------------------------------------------------------
SELECT IF(GROUPING(it.label), 'All types', it.label)                    AS interview_type,
       COUNT(*)                                                         AS decided,
       SUM(i.outcome = 'passed')                                        AS passed,
       ROUND(100 * SUM(i.outcome = 'passed') / COUNT(*), 1)             AS pass_rate_pct
  FROM interviews i
  JOIN interview_types it ON it.interview_type_id = i.interview_type_id
  JOIN applications    a  ON a.application_id     = i.application_id
 WHERE a.deleted_at IS NULL
   AND i.outcome IN ('passed', 'failed')
 GROUP BY it.label WITH ROLLUP;

-- -----------------------------------------------------------------------------
-- Q8  Which application channel works best (all demo users)
--     Techniques: LEFT JOIN, conditional aggregation over status outcomes,
--     WITH ROLLUP, HAVING on the grouped rows.
-- -----------------------------------------------------------------------------
SELECT IF(GROUPING(ch.label), 'All channels', COALESCE(ch.label, 'Not recorded')) AS channel,
       COUNT(*)                                                               AS applications,
       ROUND(100 * AVG(EXISTS (SELECT 1 FROM application_status_history h
                                JOIN application_statuses s ON s.status_id = h.to_status_id
                               WHERE h.application_id = a.application_id
                                 AND s.funnel_stage >= 3)), 1)                AS reached_interview_pct,
       SUM(st.code = 'accepted')                                              AS accepted
  FROM applications a
  JOIN application_statuses st      ON st.status_id = a.status_id
  LEFT JOIN application_channels ch ON ch.channel_id = a.channel_id
 WHERE a.deleted_at IS NULL
 GROUP BY ch.label WITH ROLLUP
HAVING COUNT(*) >= 2;

-- -----------------------------------------------------------------------------
-- Q9  The skills this user is missing most often, across the jobs applied to
--     Techniques: JOINs, NOT EXISTS against the user's own skills, GROUP BY.
--     Tells the user what to learn next: required skills of their target jobs
--     they do not have yet.
-- -----------------------------------------------------------------------------
SELECT s.name                       AS missing_skill,
       COUNT(*)                     AS jobs_requiring_it,
       GROUP_CONCAT(DISTINCT jp.title ORDER BY jp.title SEPARATOR '; ') AS example_jobs
  FROM applications a
  JOIN job_postings jp ON jp.job_id   = a.job_id
  JOIN job_skills   js ON js.job_id   = a.job_id AND js.is_required
  JOIN skills       s  ON s.skill_id  = js.skill_id
 WHERE a.user_id = @user_id
   AND a.deleted_at IS NULL
   AND NOT EXISTS (SELECT 1 FROM user_skills us
                    WHERE us.user_id = a.user_id AND us.skill_id = js.skill_id)
 GROUP BY s.skill_id, s.name
 ORDER BY jobs_requiring_it DESC, s.name
 LIMIT 10;

-- =============================================================================
--  B. THE JOB MARKET (shared data; the 1M-row table after the import)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Q10 Top 5 skills in demand per country
--     Techniques: chained CTEs (aggregate, re-aggregate, rank), ROW_NUMBER()
--     per partition (top-N per group). MySQL has no QUALIFY, so the window
--     result is filtered one level out.
--     OPTIMISED (Deliverable 11, 11.3): the 9M-row join is grouped on narrow
--     integer ids FIRST (location_id, skill_id -> 12k rows); countries and
--     skill names are joined to that small result afterwards. Grouping the
--     join directly by country code and skill NAME took 50 s on 1M postings;
--     this version takes about 7 s, using the covering index Q16.
--     (Per industry is the view v_top_skills_by_industry; the imported LinkedIn
--     companies have no industry, so the market is split by country here.)
-- -----------------------------------------------------------------------------
WITH demand AS (
    SELECT jp.location_id, js.skill_id, COUNT(*) AS postings
      FROM job_postings jp
      JOIN job_skills   js ON js.job_id = jp.job_id
     WHERE jp.closed_at IS NULL
     GROUP BY jp.location_id, js.skill_id
),
by_country AS (
    SELECT l.country_code, d.skill_id, SUM(d.postings) AS postings
      FROM demand d
      JOIN locations l ON l.location_id = d.location_id
     GROUP BY l.country_code, d.skill_id
),
ranked AS (
    SELECT b.*,
           ROW_NUMBER() OVER (PARTITION BY country_code ORDER BY postings DESC, skill_id) AS rn
      FROM by_country b
)
SELECT r.country_code, r.rn AS rank_in_country, s.name AS skill, r.postings
  FROM ranked r
  JOIN skills s ON s.skill_id = r.skill_id
 WHERE r.rn <= 5
 ORDER BY r.country_code, r.rn;

-- -----------------------------------------------------------------------------
-- Q11 Salary quartiles by experience level, in annual USD
--     Techniques: JOINs to two lookups, NTILE(4) and PERCENT_RANK() windows.
--     Only postings that state a salary (the LinkedIn import has none, the
--     seeded ones do). The mid-point of the range is converted to annual USD.
--     Levels mix countries (PKR and GBP salaries differ ~5x), which is why the
--     quartiles jump; add a country filter for a like-for-like benchmark.
-- -----------------------------------------------------------------------------
WITH pay AS (
    SELECT jp.job_id,
           el.label                                        AS level,
           el.seniority_rank,
           (jp.salary_min + jp.salary_max) / 2 * pp.annual_multiplier * cur.usd_rate AS annual_usd
      FROM job_postings jp
      JOIN experience_levels el ON el.experience_level_id = jp.experience_level_id
      JOIN pay_periods       pp ON pp.pay_period_id       = jp.pay_period_id
      JOIN currencies        cur ON cur.currency_code     = jp.currency_code
     WHERE jp.currency_code IS NOT NULL      -- implied by the JOIN, but stated so the optimizer
       AND jp.salary_min IS NOT NULL         -- uses the currency FK index: 176 rows read
       AND jp.salary_max IS NOT NULL         -- instead of 1M (0.8 s -> under 1 ms, 11.3)
),
q AS (
    SELECT p.*,
           NTILE(4)       OVER (PARTITION BY level ORDER BY annual_usd) AS quartile,
           PERCENT_RANK() OVER (PARTITION BY level ORDER BY annual_usd) AS pct_rank
      FROM pay p
)
SELECT level,
       COUNT(*)                                       AS postings,
       ROUND(MIN(annual_usd))                         AS min_usd,
       ROUND(MAX(CASE WHEN quartile = 1 THEN annual_usd END)) AS q1_usd,
       ROUND(MAX(CASE WHEN quartile = 2 THEN annual_usd END)) AS median_usd,
       ROUND(MAX(CASE WHEN quartile = 3 THEN annual_usd END)) AS q3_usd,
       ROUND(MAX(annual_usd))                         AS max_usd,
       ROUND(MAX(CASE WHEN pct_rank <= 0.9 THEN annual_usd END)) AS p90_usd
  FROM q
 GROUP BY level, seniority_rank
 ORDER BY seniority_rank;

-- -----------------------------------------------------------------------------
-- Q12 New postings per day with a 7-day moving average (last 60 days)
--     Techniques: CTE, GROUP BY day, AVG() OVER a sliding ROWS frame.
--     Served by ix_job_postings_open_posted / the posted_date range.
-- -----------------------------------------------------------------------------
WITH daily AS (
    SELECT posted_date, COUNT(*) AS new_postings
      FROM job_postings
     WHERE posted_date >= CURRENT_DATE - INTERVAL 60 DAY
     GROUP BY posted_date
)
SELECT posted_date,
       new_postings,
       ROUND(AVG(new_postings) OVER (ORDER BY posted_date
                                     ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS moving_avg_7d
  FROM daily
 ORDER BY posted_date;

-- -----------------------------------------------------------------------------
-- Q13 Fastest-growing employers: last 30 days vs the 30 days before
--     Techniques: derived table, conditional aggregation, HAVING, RANK() on a
--     computed ratio, scalar subquery for the market-wide growth to compare to.
--     OPTIMISED (11.3): counted per company_id inside the derived table, which
--     reads only ix_job_postings_company_posted (company_id, posted_date) as a
--     covering index; company names are joined to the 10 survivors only.
--     Joining companies before grouping took 4.3 s on 1M postings, this 0.25 s.
-- -----------------------------------------------------------------------------
SELECT c.name                                                     AS company,
       g.last_30_days,
       g.previous_30_days,
       ROUND(g.last_30_days / g.previous_30_days, 2)              AS growth_ratio,
       (SELECT ROUND(SUM(posted_date >= CURRENT_DATE - INTERVAL 30 DAY)
                     / NULLIF(SUM(posted_date < CURRENT_DATE - INTERVAL 30 DAY), 0), 2)
          FROM job_postings
         WHERE posted_date >= CURRENT_DATE - INTERVAL 60 DAY)      AS market_ratio,
       RANK() OVER (ORDER BY g.last_30_days / g.previous_30_days DESC) AS growth_rank
  FROM (SELECT company_id,
               SUM(posted_date >= CURRENT_DATE - INTERVAL 30 DAY) AS last_30_days,
               SUM(posted_date <  CURRENT_DATE - INTERVAL 30 DAY) AS previous_30_days
          FROM job_postings
         WHERE posted_date >= CURRENT_DATE - INTERVAL 60 DAY
         GROUP BY company_id
        HAVING previous_30_days >= 3 AND last_30_days >= 3     -- ignore tiny employers: 1 -> 3 is not "growth"
       ) AS g
  JOIN companies c ON c.company_id = g.company_id
 ORDER BY growth_rank, c.name
 LIMIT 10;

-- -----------------------------------------------------------------------------
-- Q14 Keyword search ranked by relevance, with title matches weighted double
--     Techniques: two FULLTEXT indexes (Q1 and Q2 of Deliverable 4), BOOLEAN
--     MODE (+must, -exclude, "phrase"), relevance arithmetic, LIMIT paging.
--     This is the query sp_search_jobs runs (its inner page), with a fixed term.
-- -----------------------------------------------------------------------------
SET @terms = '+data +engineer -intern';
SELECT jp.job_id,
       jp.title,
       c.name                                                           AS company,
       jp.posted_date,
       ROUND(2 * MATCH (jp.title) AGAINST (@terms IN BOOLEAN MODE)
               + MATCH (jp.title, jp.description) AGAINST (@terms IN BOOLEAN MODE), 3) AS relevance
  FROM job_postings jp
  JOIN companies c ON c.company_id = jp.company_id
 WHERE MATCH (jp.title, jp.description) AGAINST (@terms IN BOOLEAN MODE)
   AND jp.closed_at IS NULL
 ORDER BY relevance DESC, jp.posted_date DESC
 LIMIT 20;

-- =============================================================================
--  C. SCHEMA-DRIVEN AND GUI-SHAPED QUERIES
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Q15 Every legal path from 'applied' to 'accepted'
--     Techniques: RECURSIVE CTE walking the status_transitions graph, a cycle
--     guard on the path string, a self-JOIN of the lookup.
--     Proves from the DATA (not from code) which routes the triggers allow;
--     the GUI help page can show this list.
-- -----------------------------------------------------------------------------
WITH RECURSIVE paths (last_status_id, path, steps) AS (
    SELECT status_id, CAST(label AS CHAR(500)), 0
      FROM application_statuses WHERE code = 'applied'
    UNION ALL
    SELECT t.to_status_id,
           CONCAT(p.path, ' -> ', s.label),
           p.steps + 1
      FROM paths p
      JOIN status_transitions    t ON t.from_status_id = p.last_status_id
      JOIN application_statuses  s ON s.status_id      = t.to_status_id
     WHERE p.steps < 8
       AND FIND_IN_SET(s.label, REPLACE(p.path, ' -> ', ',')) = 0   -- never revisit a status
)
SELECT steps, path
  FROM paths
 WHERE last_status_id = (SELECT status_id FROM application_statuses WHERE code = 'accepted')
 ORDER BY steps, path;

-- -----------------------------------------------------------------------------
-- Q16 One JSON document per application for the kanban card
--     Techniques: CTE, JSON_ARRAYAGG as an ordered WINDOW function, JSON_OBJECT, LEFT JOIN.
--     One round trip gives the GUI the card AND its interview rounds, instead
--     of one extra query per card.
-- -----------------------------------------------------------------------------
-- JSON_ARRAYAGG as a GROUP BY aggregate has no ORDER BY in MySQL, so the rounds
-- could come out in any order. Used as a WINDOW function it does take one:
-- every row of the partition gets the full, ordered array, and DISTINCT keeps one.
WITH rounds AS (
    SELECT DISTINCT
           i.application_id,
           JSON_ARRAYAGG(JSON_OBJECT('round', i.round_no, 'type', it.label,
                                     'at', DATE_FORMAT(i.scheduled_at, '%Y-%m-%d %H:%i'),
                                     'outcome', i.outcome))
               OVER (PARTITION BY i.application_id ORDER BY i.round_no
                     ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS interviews
      FROM interviews i
      JOIN interview_types it ON it.interview_type_id = i.interview_type_id
)
SELECT a.application_id,
       JSON_OBJECT('title', jp.title, 'company', c.name, 'status', st.code,
                   'applied', a.applied_date, 'priority', a.priority,
                   'interviews', COALESCE(r.interviews, JSON_ARRAY())) AS card
  FROM applications a
  JOIN job_postings jp         ON jp.job_id    = a.job_id
  JOIN companies    c          ON c.company_id = jp.company_id
  JOIN application_statuses st ON st.status_id = a.status_id
  LEFT JOIN rounds  r          ON r.application_id = a.application_id
 WHERE a.user_id = @user_id AND a.deleted_at IS NULL
 ORDER BY st.sort_order, a.priority DESC;

-- -----------------------------------------------------------------------------
-- Q17 Skills that appear together (pairs) among the 15 most demanded skills
--     Techniques: CTE, SELF-JOIN of job_skills on job_id, s1 < s2 to count each
--     pair once, IN-subquery against the CTE.
--     Limited to the top 15 skills: a self-join of a 7M-row table on all
--     skills would produce billions of pairs.
-- -----------------------------------------------------------------------------
WITH top_skills AS (
    SELECT skill_id FROM job_skills GROUP BY skill_id ORDER BY COUNT(*) DESC LIMIT 15
)
SELECT s1.name AS skill_a,
       s2.name AS skill_b,
       COUNT(*) AS postings_with_both
  FROM job_skills a
  JOIN job_skills b ON b.job_id = a.job_id AND b.skill_id > a.skill_id
  JOIN skills s1    ON s1.skill_id = a.skill_id
  JOIN skills s2    ON s2.skill_id = b.skill_id
 WHERE a.skill_id IN (SELECT skill_id FROM top_skills)
   AND b.skill_id IN (SELECT skill_id FROM top_skills)
 GROUP BY a.skill_id, b.skill_id, s1.name, s2.name
 ORDER BY postings_with_both DESC
 LIMIT 15;

-- -----------------------------------------------------------------------------
-- Q18 "Users like me": other users who share the most skills with this user
--     Techniques: SELF-JOIN of user_skills, aggregation, a weighted score.
--     Shared skills count more when both users are strong in them. Only ids
--     and counts are returned, never another user's name or email: this is the
--     shape an anonymised "people like you applied to..." feature would use.
-- -----------------------------------------------------------------------------
SELECT other.user_id                                     AS similar_user_id,
       COUNT(*)                                          AS shared_skills,
       SUM(LEAST(me.proficiency, other.proficiency))     AS overlap_score
  FROM user_skills me
  JOIN user_skills other ON other.skill_id = me.skill_id AND other.user_id <> me.user_id
 WHERE me.user_id = @user_id
 GROUP BY other.user_id
 ORDER BY overlap_score DESC, shared_skills DESC
 LIMIT 5;
