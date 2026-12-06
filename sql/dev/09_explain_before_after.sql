-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 11 · EXPLAIN comparisons before / after indexing
-- -----------------------------------------------------------------------------
--  LOCAL COPY ONLY. Each comparison switches one index INVISIBLE for a moment
--  (the optimizer ignores it, nothing is dropped or rebuilt), runs
--  EXPLAIN ANALYZE, then switches it VISIBLE and runs it again. On the shared
--  database a teammate's app would be slow for those seconds. The last
--  statements make every index visible again, and the file can simply be
--  re-run if it stops half way.
--
--    mysql -h 127.0.0.1 -u <owner> -p <local_db> < dev/09_explain_before_after.sql
--
--  Meant for the database with the 1M-row import (Deliverable 10). Results and
--  the best-of-3 timings are in 11_queries_notes.md.
--
--  Why INVISIBLE instead of DROP/CREATE: rebuilding an index on 1M rows takes
--  minutes and a FULLTEXT rebuild far longer; INVISIBLE is a metadata change
--  that takes milliseconds and is exactly reversible.
-- =============================================================================

SET NAMES utf8mb4;

-- Test values chosen from the data itself, so the file works on any import:
-- the employer and the city with the most postings.
SET @company_id  = (SELECT company_id  FROM job_postings GROUP BY company_id  ORDER BY COUNT(*) DESC LIMIT 1);
SET @location_id = (SELECT location_id FROM job_postings WHERE location_id IS NOT NULL
                     GROUP BY location_id ORDER BY COUNT(*) DESC LIMIT 1);
SET @skill_id    = (SELECT skill_id FROM skills WHERE name = 'SQL');
SELECT @company_id AS company_id, @location_id AS location_id, @skill_id AS sql_skill_id,
       (SELECT COUNT(*) FROM job_postings) AS postings, (SELECT COUNT(*) FROM job_skills) AS job_skills_rows;

-- -----------------------------------------------------------------------------
-- E1  Default job board: the 20 newest open postings
--     Index: ix_job_postings_open_posted (closed_at, posted_date)
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_posted INVISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE closed_at IS NULL ORDER BY posted_date DESC LIMIT 20;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_posted VISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE closed_at IS NULL ORDER BY posted_date DESC LIMIT 20;

-- -----------------------------------------------------------------------------
-- E2  Company page: that company's postings, newest first
--     Index: ix_job_postings_company_posted (company_id, posted_date)
--     Without it the optimizer still has no other index on company_id (this
--     one replaced the automatic FK index), so it scans the table.
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_company_posted INVISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE company_id = @company_id ORDER BY posted_date DESC LIMIT 20;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_company_posted VISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE company_id = @company_id ORDER BY posted_date DESC LIMIT 20;

-- -----------------------------------------------------------------------------
-- E3  Filter panel: hybrid + entry level, newest first
--     Index: ix_job_postings_mode_level_posted (work_mode_id, experience_level_id, posted_date)
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_mode_level_posted INVISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE work_mode_id = 2 AND experience_level_id = 4 ORDER BY posted_date DESC LIMIT 20;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_mode_level_posted VISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE work_mode_id = 2 AND experience_level_id = 4 ORDER BY posted_date DESC LIMIT 20;

-- -----------------------------------------------------------------------------
-- E4  Location filter: postings in the busiest city, newest first
--     Index: ix_job_postings_location_posted (location_id, posted_date)
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_location_posted INVISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE location_id = @location_id ORDER BY posted_date DESC LIMIT 20;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_location_posted VISIBLE;
EXPLAIN ANALYZE
SELECT job_id, title, posted_date FROM job_postings
 WHERE location_id = @location_id ORDER BY posted_date DESC LIMIT 20;

-- -----------------------------------------------------------------------------
-- E5  Skill demand: how many open postings require SQL
--     Index: ix_job_skills_skill_required (skill_id, is_required), COVERING:
--     the primary key's job_id is inside every secondary index entry.
-- -----------------------------------------------------------------------------
ALTER TABLE job_skills ALTER INDEX ix_job_skills_skill_required INVISIBLE;
EXPLAIN ANALYZE
SELECT COUNT(*) FROM job_skills WHERE skill_id = @skill_id AND is_required;
ALTER TABLE job_skills ALTER INDEX ix_job_skills_skill_required VISIBLE;
EXPLAIN ANALYZE
SELECT COUNT(*) FROM job_skills WHERE skill_id = @skill_id AND is_required;

-- -----------------------------------------------------------------------------
-- E6  Nightly expiry job: open postings whose expiry date has passed
--     Index: ix_job_postings_open_expiry (closed_at, expiry_date)
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_expiry INVISIBLE;
EXPLAIN ANALYZE
SELECT COUNT(*) FROM job_postings WHERE closed_at IS NULL AND expiry_date < CURRENT_DATE;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_expiry VISIBLE;
EXPLAIN ANALYZE
SELECT COUNT(*) FROM job_postings WHERE closed_at IS NULL AND expiry_date < CURRENT_DATE;

-- -----------------------------------------------------------------------------
-- E7  Keyword search: LIKE '%…%' versus FULLTEXT
--     A FULLTEXT index cannot be made invisible (MATCH() needs it), so the
--     "before" is the query a developer would write without it.
--     Index: ft_job_postings_title_description (title, description)
-- -----------------------------------------------------------------------------
EXPLAIN ANALYZE
SELECT job_id, title FROM job_postings
 WHERE (title LIKE '%security%' AND title LIKE '%engineer%')
    OR (description LIKE '%security%' AND description LIKE '%engineer%')
 ORDER BY posted_date DESC LIMIT 20;
EXPLAIN ANALYZE
SELECT job_id, title FROM job_postings
 WHERE MATCH (title, description) AGAINST ('+security +engineer' IN BOOLEAN MODE)
 ORDER BY posted_date DESC LIMIT 20;

-- -----------------------------------------------------------------------------
-- E8  Not an index, a REWRITE: page 500 of the job board
--     Before: the view joins 5 tables for every skipped row (OFFSET 10,000).
--     After:  "deferred join" (what sp_search_jobs does): find the 20 ids on
--             the narrow index first, then join only those 20 rows.
-- -----------------------------------------------------------------------------
EXPLAIN ANALYZE
SELECT * FROM v_job_search ORDER BY posted_date DESC, job_id DESC LIMIT 20 OFFSET 10000;
EXPLAIN ANALYZE
SELECT v.*
  FROM (SELECT job_id FROM job_postings
         WHERE closed_at IS NULL
         ORDER BY posted_date DESC, job_id DESC
         LIMIT 20 OFFSET 10000) AS page
  JOIN v_job_search v ON v.job_id = page.job_id
 ORDER BY v.posted_date DESC, v.job_id DESC;

-- -----------------------------------------------------------------------------
-- Safety net: every index visible again (harmless if they already are).
-- -----------------------------------------------------------------------------
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_posted       VISIBLE;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_company_posted    VISIBLE;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_mode_level_posted VISIBLE;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_location_posted   VISIBLE;
ALTER TABLE job_postings ALTER INDEX ix_job_postings_open_expiry       VISIBLE;
ALTER TABLE job_skills   ALTER INDEX ix_job_skills_skill_required      VISIBLE;
SELECT table_name, index_name, is_visible
  FROM information_schema.statistics
 WHERE table_schema = DATABASE() AND is_visible = 'NO';     -- must return no rows
