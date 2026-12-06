-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 9 · security.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run LAST, as the database OWNER account, after 01_schema.sql ... 06_events.sql:
--    mysql -h <host> -P <port> -u <owner> -p --ssl-mode=REQUIRED <database> < 07_security.sql
--  RE-RUN IT whenever you re-run 03_views.sql, 05_routines.sql or 06_events.sql:
--  MySQL deletes the EXECUTE grant on a routine when the routine is dropped.
--  It is idempotent: running it again never changes a password.
--
--  THE MODEL: least privilege, enforced by the database, not by the app
--    role               for                      may do
--    app_user           the Flask app (jt_app)   EXECUTE the 36 public routines,
--                                                SELECT 26 views + 18 shared tables.
--                                                NOTHING on users, applications,
--                                                contacts... : every private write
--                                                goes through a procedure that
--                                                checks ownership.
--    analyst_readonly   jt_analyst               SELECT market data, one
--                                                anonymised view, and 4 harmless
--                                                columns of users. No personal data.
--    admin              teammates jt_dev2/3      Full DML and DDL on THIS database
--                                                only. No GRANT, no user management.
--    housekeeping       jt_jobs                  EXECUTE sp_run_housekeeping (the
--                                                scheduler-off fallback, D8) and
--                                                sp_job_list_resume_files (D13) only.
--
--  MANAGED HOSTS (tested with an owner account that has CREATE USER, CREATE
--  ROLE and GRANT OPTION on the database, but no SUPER and no ROLE_ADMIN):
--    * CREATE ROLE, CREATE USER and GRANT <privilege> work.
--    * GRANT <role> TO <user> FAILS with error 1227 (needs ROLE_ADMIN).
--    The script handles this by itself: it always creates the roles (they
--    document the design), then tries to give each account its role. If the
--    host refuses, it grants the SAME privilege list to the account directly.
--    The last result set says which mode was used. Both modes give each account
--    exactly the same rights.
--
--  PASSWORDS: no password is written in this file (it lives in Git). Each new
--  account gets a RANDOM PASSWORD that MySQL shows ONCE, in the first result
--  sets of this script. Copy each one into that person's .env at once (see
--  09_security_notes.md). An existing account keeps its password on a re-run.
--  To rotate:  ALTER USER 'jt_app'@'%' IDENTIFIED BY RANDOM PASSWORD RETAIN CURRENT PASSWORD;
--  (both passwords work until  ALTER USER 'jt_app'@'%' DISCARD OLD PASSWORD;)
--
--  ACCOUNT NAMES start with jt_ (job tracker) so they cannot clash with the
--  host's own accounts. Rename jt_dev2 / jt_dev3 to your teammates' names
--  before the first run if you like (search and replace in this file).
-- =============================================================================

SET NAMES utf8mb4;

-- =============================================================================
--  1. Anonymised view for the analyst (needs to exist before it is granted)
-- -----------------------------------------------------------------------------
--  Outcomes per industry across ALL users, but a row is shown only when at
--  least 5 different users contribute to it (k-anonymity, k = 5), so no single
--  person's job search can be read from the numbers.
-- =============================================================================
DROP VIEW IF EXISTS v_anon_outcomes_by_industry;
CREATE VIEW v_anon_outcomes_by_industry AS
SELECT c.industry_id,
       ind.name                                         AS industry_name,
       COUNT(DISTINCT o.user_id)                        AS users,
       COUNT(*)                                         AS applications,
       ROUND(100 * SUM(o.got_response)   / COUNT(*), 1) AS response_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 3) / COUNT(*), 1) AS interview_rate_pct,
       ROUND(100 * SUM(o.max_stage >= 4) / COUNT(*), 1) AS offer_rate_pct,
       ROUND(AVG(o.days_to_response), 1)                AS avg_days_to_response
  FROM v_application_outcomes o
  JOIN applications a ON a.application_id = o.application_id
  JOIN job_postings jp ON jp.job_id       = a.job_id
  JOIN companies    c  ON c.company_id    = jp.company_id
  LEFT JOIN industries ind ON ind.industry_id = c.industry_id
 GROUP BY c.industry_id, ind.name
HAVING COUNT(DISTINCT o.user_id) >= 5;

-- =============================================================================
--  2. Roles. Dropped and re-created so a re-run never keeps a stale privilege.
--     (Dropping a role removes it from every account; step 5 gives it back.)
-- =============================================================================
DROP ROLE IF EXISTS 'app_user', 'analyst_readonly', 'admin', 'housekeeping';
CREATE ROLE 'app_user', 'analyst_readonly', 'admin', 'housekeeping';

-- =============================================================================
--  3. Accounts. A new account prints its generated password ONCE: copy it.
--     REQUIRE SSL: the shared database is on the internet, so no account may
--     connect without TLS (the local demo server has TLS on by default too).
-- =============================================================================
-- The Flask app: a pool of up to 10 connections per running app, room for two
-- teammates running the app at once. Password never expires (a service account
-- that stops working at 3 AM is worse); rotate it by hand instead.
CREATE USER IF NOT EXISTS 'jt_app'@'%'
    IDENTIFIED BY RANDOM PASSWORD
    REQUIRE SSL
    WITH MAX_USER_CONNECTIONS 30
    PASSWORD EXPIRE NEVER
    COMMENT 'Flask app: EXECUTE public routines, SELECT views (role app_user)';

-- Scheduled housekeeping (cron / GitHub Actions fallback of Deliverable 8).
CREATE USER IF NOT EXISTS 'jt_jobs'@'%'
    IDENTIFIED BY RANDOM PASSWORD
    REQUIRE SSL
    WITH MAX_USER_CONNECTIONS 2
    PASSWORD EXPIRE NEVER
    COMMENT 'Housekeeping job: EXECUTE sp_run_housekeeping only (role housekeeping)';

-- People. Five wrong passwords lock the account for a day (brute force).
CREATE USER IF NOT EXISTS 'jt_analyst'@'%'
    IDENTIFIED BY RANDOM PASSWORD
    REQUIRE SSL
    WITH MAX_USER_CONNECTIONS 3
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1
    COMMENT 'Read-only market analytics, no personal data (role analyst_readonly)';

CREATE USER IF NOT EXISTS 'jt_dev2'@'%'
    IDENTIFIED BY RANDOM PASSWORD
    REQUIRE SSL
    WITH MAX_USER_CONNECTIONS 5
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1
    COMMENT 'Team member 2: develops and runs scripts (role admin)';

CREATE USER IF NOT EXISTS 'jt_dev3'@'%'
    IDENTIFIED BY RANDOM PASSWORD
    REQUIRE SSL
    WITH MAX_USER_CONNECTIONS 5
    FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1
    COMMENT 'Team member 3: develops and runs scripts (role admin)';

-- =============================================================================
--  4. Privilege lists ("profiles"), applied by a temporary helper.
--     Grants name the database with DATABASE(), so the same file works on
--     defaultdb (Aiven), railway (Railway) or job_tracker (local).
--     The helper is dropped at the end of the script.
-- =============================================================================
DROP PROCEDURE IF EXISTS tmp_exec;
DROP PROCEDURE IF EXISTS tmp_apply_profile;
DROP PROCEDURE IF EXISTS tmp_assign;

DELIMITER $$

CREATE PROCEDURE tmp_exec(IN p_sql TEXT)
SQL SECURITY INVOKER
BEGIN
    SET @tmp_sql = p_sql;
    PREPARE tmp_stmt FROM @tmp_sql;
    EXECUTE tmp_stmt;
    DEALLOCATE PREPARE tmp_stmt;
    SET @tmp_sql = NULL;
END$$

-- p_grantee is a quoted account or role, e.g. '`app_user`@`%`'.
CREATE PROCEDURE tmp_apply_profile(IN p_profile VARCHAR(30), IN p_grantee VARCHAR(100))
SQL SECURITY INVOKER
BEGIN
    DECLARE v_db   VARCHAR(80) DEFAULT CONCAT('`', DATABASE(), '`');
    DECLARE v_name VARCHAR(64);
    DECLARE v_kind VARCHAR(10);
    DECLARE v_cols VARCHAR(200);
    DECLARE v_done BOOLEAN DEFAULT FALSE;

    -- Every object a profile may use, with its kind. One list, so the grants
    -- ARE the documentation of who may touch what.
    DECLARE cur CURSOR FOR
        SELECT jt.obj, jt.kind, jt.cols
          FROM JSON_TABLE(
                 CASE p_profile
                 WHEN 'app_user' THEN JSON_ARRAY(
                   -- 36 public routines (not the 2 helpers, not the 4 jobs)
                   JSON_OBJECT('o','fn_match_score','k','function'),
                   JSON_OBJECT('o','sp_add_reminder','k','procedure'),
                   JSON_OBJECT('o','sp_add_resume','k','procedure'),
                   JSON_OBJECT('o','sp_apply_to_job','k','procedure'),
                   JSON_OBJECT('o','sp_change_application_status','k','procedure'),
                   JSON_OBJECT('o','sp_change_password','k','procedure'),
                   JSON_OBJECT('o','sp_complete_reminder','k','procedure'),
                   JSON_OBJECT('o','sp_dashboard_stats','k','procedure'),
                   JSON_OBJECT('o','sp_deactivate_account','k','procedure'),
                   JSON_OBJECT('o','sp_delete_application','k','procedure'),
                   JSON_OBJECT('o','sp_delete_contact','k','procedure'),
                   JSON_OBJECT('o','sp_delete_reminder','k','procedure'),
                   JSON_OBJECT('o','sp_delete_resume','k','procedure'),
                   JSON_OBJECT('o','sp_get_application_detail','k','procedure'),
                   JSON_OBJECT('o','sp_get_login','k','procedure'),
                   JSON_OBJECT('o','sp_get_profile','k','procedure'),
                   JSON_OBJECT('o','sp_recommend_jobs','k','procedure'),
                   JSON_OBJECT('o','sp_record_interview_outcome','k','procedure'),
                   JSON_OBJECT('o','sp_record_login','k','procedure'),
                   JSON_OBJECT('o','sp_record_offer','k','procedure'),
                   JSON_OBJECT('o','sp_register_user','k','procedure'),
                   JSON_OBJECT('o','sp_remove_user_skill','k','procedure'),
                   JSON_OBJECT('o','sp_respond_to_offer','k','procedure'),
                   JSON_OBJECT('o','sp_restore_application','k','procedure'),
                   JSON_OBJECT('o','sp_save_contact','k','procedure'),
                   JSON_OBJECT('o','sp_save_job','k','procedure'),
                   JSON_OBJECT('o','sp_schedule_interview','k','procedure'),
                   JSON_OBJECT('o','sp_search_jobs','k','procedure'),
                   JSON_OBJECT('o','sp_set_default_resume','k','procedure'),
                   JSON_OBJECT('o','sp_set_interview_contacts','k','procedure'),
                   JSON_OBJECT('o','sp_set_preferences','k','procedure'),
                   JSON_OBJECT('o','sp_set_user_skill','k','procedure'),
                   JSON_OBJECT('o','sp_unsave_job','k','procedure'),
                   JSON_OBJECT('o','sp_update_application','k','procedure'),
                   JSON_OBJECT('o','sp_update_interview','k','procedure'),
                   JSON_OBJECT('o','sp_update_profile','k','procedure'),
                   -- 26 views (all except the admin's v_status_consistency_check)
                   JSON_OBJECT('o','v_allowed_transitions','k','table'),
                   JSON_OBJECT('o','v_application_funnel','k','table'),
                   JSON_OBJECT('o','v_application_outcomes','k','table'),
                   JSON_OBJECT('o','v_application_overview','k','table'),
                   JSON_OBJECT('o','v_avg_days_to_response','k','table'),
                   JSON_OBJECT('o','v_conversion_rates','k','table'),
                   JSON_OBJECT('o','v_interview_calendar','k','table'),
                   JSON_OBJECT('o','v_job_search','k','table'),
                   JSON_OBJECT('o','v_offer_comparison','k','table'),
                   JSON_OBJECT('o','v_overdue_reminders','k','table'),
                   JSON_OBJECT('o','v_pipeline_by_status','k','table'),
                   JSON_OBJECT('o','v_reminders','k','table'),
                   JSON_OBJECT('o','v_salary_benchmarks','k','table'),
                   JSON_OBJECT('o','v_saved_jobs','k','table'),
                   JSON_OBJECT('o','v_stale_applications','k','table'),
                   JSON_OBJECT('o','v_status_catalog','k','table'),
                   JSON_OBJECT('o','v_success_by_channel','k','table'),
                   JSON_OBJECT('o','v_success_by_platform','k','table'),
                   JSON_OBJECT('o','v_success_by_resume','k','table'),
                   JSON_OBJECT('o','v_top_skills_by_industry','k','table'),
                   JSON_OBJECT('o','v_upcoming_interviews','k','table'),
                   JSON_OBJECT('o','v_user_contacts','k','table'),
                   JSON_OBJECT('o','v_user_job_match','k','table'),
                   JSON_OBJECT('o','v_user_job_skill_gap','k','table'),
                   JSON_OBJECT('o','v_user_role_summary','k','table'),
                   JSON_OBJECT('o','v_user_skill_summary','k','table'),
                   -- 18 SHARED tables: lookups and market data, no personal data.
                   -- (Dropdowns, autocomplete, and the job detail page, which
                   -- needs the full description and closed postings too.)
                   JSON_OBJECT('o','application_channels','k','table'),
                   JSON_OBJECT('o','application_statuses','k','table'),
                   JSON_OBJECT('o','companies','k','table'),
                   JSON_OBJECT('o','countries','k','table'),
                   JSON_OBJECT('o','currencies','k','table'),
                   JSON_OBJECT('o','employment_types','k','table'),
                   JSON_OBJECT('o','experience_levels','k','table'),
                   JSON_OBJECT('o','industries','k','table'),
                   JSON_OBJECT('o','interview_types','k','table'),
                   JSON_OBJECT('o','job_postings','k','table'),
                   JSON_OBJECT('o','job_skills','k','table'),
                   JSON_OBJECT('o','locations','k','table'),
                   JSON_OBJECT('o','pay_periods','k','table'),
                   JSON_OBJECT('o','platforms','k','table'),
                   JSON_OBJECT('o','skill_categories','k','table'),
                   JSON_OBJECT('o','skills','k','table'),
                   JSON_OBJECT('o','status_transitions','k','table'),
                   JSON_OBJECT('o','work_modes','k','table'))
                 WHEN 'analyst_readonly' THEN JSON_ARRAY(
                   -- market views and the anonymised view only
                   JSON_OBJECT('o','v_job_search','k','table'),
                   JSON_OBJECT('o','v_top_skills_by_industry','k','table'),
                   JSON_OBJECT('o','v_salary_benchmarks','k','table'),
                   JSON_OBJECT('o','v_status_catalog','k','table'),
                   JSON_OBJECT('o','v_anon_outcomes_by_industry','k','table'),
                   JSON_OBJECT('o','companies','k','table'),
                   JSON_OBJECT('o','countries','k','table'),
                   JSON_OBJECT('o','currencies','k','table'),
                   JSON_OBJECT('o','employment_types','k','table'),
                   JSON_OBJECT('o','experience_levels','k','table'),
                   JSON_OBJECT('o','industries','k','table'),
                   JSON_OBJECT('o','job_postings','k','table'),
                   JSON_OBJECT('o','job_skills','k','table'),
                   JSON_OBJECT('o','locations','k','table'),
                   JSON_OBJECT('o','pay_periods','k','table'),
                   JSON_OBJECT('o','platforms','k','table'),
                   JSON_OBJECT('o','skill_categories','k','table'),
                   JSON_OBJECT('o','skills','k','table'),
                   JSON_OBJECT('o','work_modes','k','table'),
                   -- COLUMN-LEVEL grant: sign-up and cohort statistics without
                   -- names, emails, phones, universities or password hashes.
                   JSON_OBJECT('o','users','k','columns',
                               'c','user_id, graduation_year, is_active, created_at'))
                 WHEN 'housekeeping' THEN JSON_ARRAY(
                   JSON_OBJECT('o','sp_run_housekeeping','k','procedure'),
                   -- resume paths only, for deleting orphan files (Deliverable 13)
                   JSON_OBJECT('o','sp_job_list_resume_files','k','procedure'))
                 ELSE JSON_ARRAY()
                 END,
                 '$[*]' COLUMNS (obj  VARCHAR(64)  PATH '$.o',
                                 kind VARCHAR(10)  PATH '$.k',
                                 cols VARCHAR(200) PATH '$.c')) AS jt;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    IF p_profile = 'admin' THEN
        -- Everything a developer needs on THIS database to run scripts 01-06
        -- and fix data. Deliberately missing: GRANT OPTION, and every global
        -- privilege (CREATE USER, PROCESS, FILE...).
        CALL tmp_exec(CONCAT(
            'GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE, ALTER, DROP, INDEX, ',
            'REFERENCES, CREATE VIEW, SHOW VIEW, CREATE ROUTINE, ALTER ROUTINE, TRIGGER, ',
            'EVENT, CREATE TEMPORARY TABLES, LOCK TABLES ON ', v_db, '.* TO ', p_grantee));
    END IF;

    OPEN cur;
    read_loop: LOOP
        FETCH cur INTO v_name, v_kind, v_cols;
        IF v_done THEN LEAVE read_loop; END IF;
        IF v_kind = 'procedure' THEN
            CALL tmp_exec(CONCAT('GRANT EXECUTE ON PROCEDURE ', v_db, '.`', v_name, '` TO ', p_grantee));
        ELSEIF v_kind = 'function' THEN
            CALL tmp_exec(CONCAT('GRANT EXECUTE ON FUNCTION ', v_db, '.`', v_name, '` TO ', p_grantee));
        ELSEIF v_kind = 'columns' THEN
            CALL tmp_exec(CONCAT('GRANT SELECT (', v_cols, ') ON ', v_db, '.`', v_name, '` TO ', p_grantee));
        ELSE
            CALL tmp_exec(CONCAT('GRANT SELECT ON ', v_db, '.`', v_name, '` TO ', p_grantee));
        END IF;
    END LOOP;
    CLOSE cur;
END$$

-- Gives an account its role; if the host refuses (no ROLE_ADMIN, error 1227),
-- grants the role's privilege list directly instead. Either way the account's
-- old direct privileges on this database are removed first, so a re-run (or a
-- move from one mode to the other) never leaves extra rights behind.
CREATE PROCEDURE tmp_assign(IN p_account VARCHAR(32), IN p_role VARCHAR(30))
SQL SECURITY INVOKER
BEGIN
    DECLARE v_grantee VARCHAR(100) DEFAULT CONCAT('`', p_account, '`@`%`');
    DECLARE v_mode    VARCHAR(20)  DEFAULT 'role';
    DECLARE CONTINUE HANDLER FOR 1227 SET v_mode = 'direct grants';

    CALL tmp_exec(CONCAT('REVOKE ALL PRIVILEGES, GRANT OPTION FROM ', v_grantee));

    CALL tmp_exec(CONCAT('GRANT `', p_role, '`@`%` TO ', v_grantee));
    IF v_mode = 'role' THEN
        -- Roles are inactive until activated: make it active at every login.
        CALL tmp_exec(CONCAT('SET DEFAULT ROLE `', p_role, '`@`%` TO ', v_grantee));
    ELSE
        CALL tmp_apply_profile(p_role, v_grantee);
    END IF;

    INSERT INTO tmp_security_report (account, role_name, mode)
    VALUES (p_account, p_role, v_mode);
END$$

DELIMITER ;

-- The report table: a real table (managed hosts with sql_require_primary_key
-- also apply it to TEMPORARY tables), dropped at the end.
DROP TABLE IF EXISTS tmp_security_report;
CREATE TABLE tmp_security_report (
    account   VARCHAR(32) NOT NULL PRIMARY KEY,
    role_name VARCHAR(30) NOT NULL,
    mode      VARCHAR(20) NOT NULL
);

-- =============================================================================
--  5. Fill the roles, then give every account its role (or the same rights).
-- =============================================================================
CALL tmp_apply_profile('app_user',         '`app_user`@`%`');
CALL tmp_apply_profile('analyst_readonly', '`analyst_readonly`@`%`');
CALL tmp_apply_profile('admin',            '`admin`@`%`');
CALL tmp_apply_profile('housekeeping',     '`housekeeping`@`%`');

CALL tmp_assign('jt_app',     'app_user');
CALL tmp_assign('jt_jobs',    'housekeeping');
CALL tmp_assign('jt_analyst', 'analyst_readonly');
CALL tmp_assign('jt_dev2',    'admin');
CALL tmp_assign('jt_dev3',    'admin');

-- =============================================================================
--  6. Report and clean up
-- =============================================================================
SELECT account, role_name, mode,
       IF(mode = 'role',
          'Role granted and active at login.',
          'Host does not allow granting roles: the role''s privileges were granted directly.')
           AS note
  FROM tmp_security_report
 ORDER BY account;

DROP TABLE tmp_security_report;
DROP PROCEDURE tmp_assign;
DROP PROCEDURE tmp_apply_profile;
DROP PROCEDURE tmp_exec;
