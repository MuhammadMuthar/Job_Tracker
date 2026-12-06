-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 4 · indexes.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run after 01_schema.sql:
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 02_indexes.sql
--
--  WHAT ALREADY EXISTS (from 01_schema.sql, not repeated here)
--    * PRIMARY KEYs (clustered) and every UNIQUE key, e.g.
--        uq_applications_user_job (user_id, job_id)   -> "my applications", duplicate guard
--        uq_job_postings_source_ref (platform_id, external_ref) -> idempotent import
--        uq_locations_place (country_code, state_region, city)  -> location lookup on import
--    * One index per foreign key, created automatically by InnoDB. When an index
--      below starts with the same column, InnoDB DROPS the automatic one, so a
--      composite index here replaces it instead of adding a near-duplicate.
--
--  RULES FOLLOWED
--    1. Every index names the query it serves (Q-number, also used in the notes).
--    2. Composite column order = equality columns first, then the range/sort column.
--    3. InnoDB secondary indexes already contain the primary key, so "covering"
--       indexes do not need to repeat it.
--    4. Write-heavy tables (application_status_history, audit_log, job_skills
--       during bulk import) get the minimum: only what a real query needs.
--    5. Low-selectivity single-column indexes (work_mode_id alone has 3 values)
--       are NOT created: the optimizer would ignore them on 1M rows.
--
--  RE-RUNNABLE: each index is created only if it does not exist yet, so running
--  the file twice is a no-op. (MySQL 8.0 has no CREATE INDEX IF NOT EXISTS, and
--  "drop then re-create" fails here: once a composite index has replaced the
--  automatic FK index, MySQL refuses to drop it, error 1553.) A small helper
--  procedure does the check and is removed at the end. Creating a PROCEDURE needs
--  only CREATE ROUTINE on this database, which managed hosts (Aiven, Railway)
--  grant; no SUPER is required. To CHANGE an index definition, re-run
--  01_schema.sql and then this file.
--
--  BULK IMPORT NOTE (Deliverable 10): for the 1M-row load it is faster to load
--  job_postings / job_skills first and run this file AFTERWARDS. Building an index
--  once over loaded data is much cheaper than updating it row by row, and the
--  FULLTEXT index in particular should always be built after the load.
-- =============================================================================

SET NAMES utf8mb4;

DROP PROCEDURE IF EXISTS tmp_add_index_if_missing;
DELIMITER $$
CREATE PROCEDURE tmp_add_index_if_missing(IN p_table      VARCHAR(64),
                                          IN p_index      VARCHAR(64),
                                          IN p_definition VARCHAR(500))
    MODIFIES SQL DATA
    SQL SECURITY INVOKER
BEGIN
    IF NOT EXISTS (SELECT 1
                     FROM information_schema.statistics
                    WHERE table_schema = DATABASE()
                      AND table_name   = p_table
                      AND index_name   = p_index) THEN
        -- Identifiers cannot be bound as parameters, so the statement is built as
        -- text. The values only ever come from the literals in this file, never
        -- from users, so there is no injection risk.
        SET @tmp_sql = CONCAT('ALTER TABLE `', p_table, '` ADD ', p_definition);
        PREPARE tmp_stmt FROM @tmp_sql;
        EXECUTE tmp_stmt;
        DEALLOCATE PREPARE tmp_stmt;
    END IF;
END$$
DELIMITER ;

-- =============================================================================
-- 1. job_postings  (≈1M rows, read-mostly: bulk-loaded, then searched)
-- =============================================================================

-- Q1  Keyword search (job search screen):
--       WHERE MATCH(title, description) AGAINST (? IN NATURAL LANGUAGE MODE)
--     A MATCH() must list exactly the columns of one FULLTEXT index.
CALL tmp_add_index_if_missing('job_postings', 'ft_job_postings_title_description',
     'FULLTEXT INDEX ft_job_postings_title_description (title, description)');

-- Q2  Relevance boost and "search titles only":
--       ORDER BY 2 * MATCH(title) AGAINST (?) + MATCH(title, description) AGAINST (?) DESC
--     A word in the title is a much stronger signal than the same word deep in
--     the description; this needs its own title-only FULLTEXT index.
CALL tmp_add_index_if_missing('job_postings', 'ft_job_postings_title',
     'FULLTEXT INDEX ft_job_postings_title (title)');

-- Q3  Default listing, newest open jobs first (job search with no keyword):
--       WHERE closed_at IS NULL ORDER BY posted_date DESC LIMIT 20
--     IS NULL is an equality lookup for the optimizer, so the rows come out of
--     the index already sorted: no filesort, and it stops after 20 rows.
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_open_posted',
     'INDEX ix_job_postings_open_posted (closed_at, posted_date)');

-- Q4  Company page: "all jobs at this company, newest first":
--       WHERE company_id = ? ORDER BY posted_date DESC
--     Also serves the FK check for company deletion, so it replaces the
--     automatic fk_job_postings_company index.
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_company_posted',
     'INDEX ix_job_postings_company_posted (company_id, posted_date)');

-- Q5  Filter panel (work mode + seniority, the two most-used filters) and
--     sp_recommend_jobs, sorted by recency:
--       WHERE work_mode_id = ? AND experience_level_id = ? ORDER BY posted_date DESC
--     Alone, each column has 3-6 distinct values (useless as an index); together
--     with posted_date they narrow and sort. Replaces fk_job_postings_work_mode.
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_mode_level_posted',
     'INDEX ix_job_postings_mode_level_posted (work_mode_id, experience_level_id, posted_date)');

-- Q6  Location filter, and the salary-benchmark view grouped by location:
--       WHERE location_id = ? ORDER BY posted_date DESC
--     Replaces fk_job_postings_location.
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_location_posted',
     'INDEX ix_job_postings_location_posted (location_id, posted_date)');

-- Q7  Nightly expiry event (Deliverable 8):
--       UPDATE job_postings SET closed_at = NOW()
--        WHERE closed_at IS NULL AND expiry_date < CURRENT_DATE
--     Equality on closed_at IS NULL first, then the range on expiry_date, so only
--     the OPEN postings that have just expired are touched. A plain (expiry_date)
--     index was tried first and rejected: most postings in a year-old dataset
--     have already expired AND been closed, so expiry_date alone matched almost
--     every row and the optimizer ignored it (see the notes, section 4.3).
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_open_expiry',
     'INDEX ix_job_postings_open_expiry (closed_at, expiry_date)');

-- Q16 Market analytics over open postings grouped by place (Deliverable 11,
--     queries Q10 "top skills per country" and the salary/location views):
--       SELECT jp.location_id, js.skill_id, COUNT(*) FROM job_postings jp
--         JOIN job_skills js ON js.job_id = jp.job_id
--        WHERE jp.closed_at IS NULL GROUP BY jp.location_id, js.skill_id
--     COVERING for the job_postings side (closed_at, location_id + the PK's
--     job_id), so the wide rows with their descriptions are never read.
--     Added after measuring on 1M postings: the job_postings side of that join
--     fell from 9.9 s to 0.3 s (Deliverable 11, section 11.3).
CALL tmp_add_index_if_missing('job_postings', 'ix_job_postings_open_location',
     'INDEX ix_job_postings_open_location (closed_at, location_id)');

-- =============================================================================
-- 2. job_skills  (≈10-15M rows: the M:N bridge; the PK is (job_id, skill_id))
-- =============================================================================

-- Q8  "Top skills in demand", skill-gap and fn_match_score go from skill to jobs:
--       SELECT skill_id, COUNT(*) FROM job_skills WHERE is_required = 1 GROUP BY skill_id
--       ... JOIN job_skills js ON js.skill_id = us.skill_id
--     The PK only helps job -> skills. This index is COVERING: (skill_id, is_required)
--     plus the PK's job_id that InnoDB appends, so job_skills rows are never read.
--     Replaces the automatic fk_job_skills_skill index (same size, more useful).
CALL tmp_add_index_if_missing('job_skills', 'ix_job_skills_skill_required',
     'INDEX ix_job_skills_skill_required (skill_id, is_required)');

-- =============================================================================
-- 3. locations, companies  (shared, small-to-medium, read-mostly)
-- =============================================================================

-- Q9  Location autocomplete in the search form and the user profile:
--       WHERE city LIKE 'Lah%'
--     The UNIQUE key starts with country_code, so it cannot serve a city prefix.
CALL tmp_add_index_if_missing('locations', 'ix_locations_city',
     'INDEX ix_locations_city (city)');

-- companies: nothing extra.
--   * uq_companies_name_normalized already serves dedupe and name lookups.
--   * the automatic fk_companies_industry index serves "top skills by industry".

-- =============================================================================
-- 4. applications  (per-user reads; moderate writes: one row per application)
-- =============================================================================

-- Q10 Kanban board, pipeline funnel and stale-applications view, all per user:
--       WHERE user_id = ? AND deleted_at IS NULL ORDER BY status_id, updated_at DESC
--       WHERE user_id = ? GROUP BY status_id
--       WHERE user_id = ? AND status_id IN (...) AND updated_at < NOW() - INTERVAL ? DAY
--     ONE index serves all three: user equality, then status, then time.
--     (uq_applications_user_job already exists, but job_id sits second in it,
--      so it cannot help with status or time.)
CALL tmp_add_index_if_missing('applications', 'ix_applications_user_status_updated',
     'INDEX ix_applications_user_status_updated (user_id, status_id, updated_at)');

-- =============================================================================
-- 5. application_status_history  (append-only, WRITE-HEAVY: one row per move)
-- =============================================================================

-- Q11 Timeline on the application detail page, "latest status per application",
--     days-to-response (first move away from 'applied') and conversion rates:
--       WHERE application_id = ? ORDER BY changed_at
--     Replaces the automatic fk_status_history_application index, so this table
--     gains NO extra index overall. Its other two indexes are required by the
--     foreign keys on to_status_id and (from_status_id, to_status_id).
CALL tmp_add_index_if_missing('application_status_history', 'ix_status_history_application_changed',
     'INDEX ix_status_history_application_changed (application_id, changed_at)');

-- =============================================================================
-- 6. interviews, reminders, contacts  (per-user, small, read-heavy screens)
-- =============================================================================

-- Q12 Interview calendar (FullCalendar asks for a date range) and the
--     "upcoming interviews" view; also the reminder event for next-day interviews:
--       WHERE scheduled_at BETWEEN ? AND ?
--     The UNIQUE (application_id, round_no) key already covers per-application lookups.
CALL tmp_add_index_if_missing('interviews', 'ix_interviews_scheduled',
     'INDEX ix_interviews_scheduled (scheduled_at)');

-- Q13 Reminders screen and "overdue reminders" view:
--       WHERE user_id = ? AND completed_at IS NULL AND due_at < NOW() ORDER BY due_at
--     Equality on user_id, equality on completed_at IS NULL, range and sort on due_at.
--     Replaces the automatic fk_reminders_user index.
CALL tmp_add_index_if_missing('reminders', 'ix_reminders_user_open_due',
     'INDEX ix_reminders_user_open_due (user_id, completed_at, due_at)');

-- Q14 Contacts screen (alphabetical list, interviewer picker):
--       WHERE user_id = ? AND deleted_at IS NULL ORDER BY full_name
--     uq_contacts_user_email starts with user_id but is ordered by email.
CALL tmp_add_index_if_missing('contacts', 'ix_contacts_user_name',
     'INDEX ix_contacts_user_name (user_id, full_name)');

-- =============================================================================
-- 7. audit_log  (append-only, the most WRITE-HEAVY table: one index only)
-- =============================================================================

-- Q15 Admin "history of this record":
--       WHERE table_name = ? AND row_pk = ? ORDER BY logged_at
--     Deliberately the only secondary index: every audited write pays for each one.
CALL tmp_add_index_if_missing('audit_log', 'ix_audit_log_row',
     'INDEX ix_audit_log_row (table_name, row_pk, logged_at)');

-- =============================================================================
-- Clean up the helper and refresh statistics so the optimizer sees the new indexes.
-- (ANALYZE TABLE needs only SELECT and INSERT on the table: no SUPER.)
-- =============================================================================
DROP PROCEDURE IF EXISTS tmp_add_index_if_missing;

ANALYZE TABLE job_postings, job_skills, locations, applications,
              application_status_history, interviews, reminders, contacts, audit_log;

-- =============================================================================
-- Self-check (run manually): every secondary index with the query it serves.
--   SELECT table_name, index_name, index_type,
--          GROUP_CONCAT(column_name ORDER BY seq_in_index) AS columns
--     FROM information_schema.statistics
--    WHERE table_schema = DATABASE()
--      AND (index_name LIKE 'ix\_%' OR index_name LIKE 'ft\_%')
--    GROUP BY table_name, index_name, index_type;
-- =============================================================================
