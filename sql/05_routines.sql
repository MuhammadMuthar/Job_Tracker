-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 7 · routines.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run after 01_schema.sql ... 04_triggers.sql:
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 05_routines.sql
--
--  WHAT IS IN HERE
--    36 public routines (35 procedures and fn_match_score) and 2 internal
--    helpers. They are the ONLY way the Flask app changes data: Deliverable 9
--    gives the app role EXECUTE on the public routines and SELECT on the views,
--    and nothing on the tables. The groups are:
--      A. account and profile     E. applications
--      B. skills and resumes      F. interviews
--      C. contacts                G. offers
--      D. job search and matching H. reminders, I. dashboard
--    Housekeeping procedures for the scheduled jobs (stale reminders, expiry,
--    purge) belong to Deliverable 8 and are in 06_events.sql.
--
--  RULES EVERY PUBLIC PROCEDURE FOLLOWS
--    1. p_user_id is the FIRST parameter and comes from the Flask login
--       session, never from the request. Every id passed in (application,
--       interview, contact...) is checked to belong to p_user_id. "Not yours"
--       and "does not exist" give the SAME error (5021), so a user cannot probe
--       which ids exist.
--    2. Writes run in ONE transaction with an EXIT HANDLER that rolls back,
--       clears the session variables and RESIGNALs, so the caller gets the
--       original error code (a trigger's 5001, a CHECK's 3819...) unchanged.
--       Duplicate-key errors (1062) get their own handler and a readable message.
--    3. @app_user_id is set for the triggers' audit rows and cleared at the end,
--       on success and on failure.
--    4. Rows that are read and then changed are locked with SELECT ... FOR
--       UPDATE OF <table>, so two browser tabs cannot race (for example two
--       interviews both getting round 2). Only the user's row is locked, never
--       shared lookup rows.
--    5. Business rules that are invariants live in the triggers (06); the
--       procedures add workflow: "record an offer" also moves the application
--       to Offer, "schedule an interview" also moves it to Interviewing and
--       adds a preparation reminder.
--
--  ERRORS: SQLSTATE '45000', MYSQL_ERRNO 5021-5024 (5001-5020 are the triggers').
--    5021 record not found (or not yours)     5023 invalid input
--    5022 duplicate                           5024 email already registered
--
--  MANAGED HOSTS
--    * No DEFINER clause: the definer is the account running this file.
--      SQL SECURITY DEFINER (the default) is what lets the app role run a
--      procedure without any table rights.
--    * CREATE FUNCTION needs log_bin_trust_function_creators = ON when binary
--      logging is on and the user has no SUPER (same setting as the triggers,
--      see 06_triggers_notes.md 6.1). Procedures do not need it.
--    * Every routine declares its data access (READS SQL DATA / MODIFIES SQL
--      DATA), as hosts with binary logging expect.
-- =============================================================================

SET NAMES utf8mb4;

DROP FUNCTION  IF EXISTS fn_match_score;
DROP PROCEDURE IF EXISTS sp_assert_active_user;
DROP PROCEDURE IF EXISTS sp_lock_application;
DROP PROCEDURE IF EXISTS sp_register_user;
DROP PROCEDURE IF EXISTS sp_get_login;
DROP PROCEDURE IF EXISTS sp_record_login;
DROP PROCEDURE IF EXISTS sp_get_profile;
DROP PROCEDURE IF EXISTS sp_update_profile;
DROP PROCEDURE IF EXISTS sp_change_password;
DROP PROCEDURE IF EXISTS sp_set_preferences;
DROP PROCEDURE IF EXISTS sp_deactivate_account;
DROP PROCEDURE IF EXISTS sp_set_user_skill;
DROP PROCEDURE IF EXISTS sp_remove_user_skill;
DROP PROCEDURE IF EXISTS sp_add_resume;
DROP PROCEDURE IF EXISTS sp_set_default_resume;
DROP PROCEDURE IF EXISTS sp_delete_resume;
DROP PROCEDURE IF EXISTS sp_save_contact;
DROP PROCEDURE IF EXISTS sp_delete_contact;
DROP PROCEDURE IF EXISTS sp_search_jobs;
DROP PROCEDURE IF EXISTS sp_recommend_jobs;
DROP PROCEDURE IF EXISTS sp_save_job;
DROP PROCEDURE IF EXISTS sp_unsave_job;
DROP PROCEDURE IF EXISTS sp_apply_to_job;
DROP PROCEDURE IF EXISTS sp_update_application;
DROP PROCEDURE IF EXISTS sp_change_application_status;
DROP PROCEDURE IF EXISTS sp_delete_application;
DROP PROCEDURE IF EXISTS sp_restore_application;
DROP PROCEDURE IF EXISTS sp_get_application_detail;
DROP PROCEDURE IF EXISTS sp_schedule_interview;
DROP PROCEDURE IF EXISTS sp_update_interview;
DROP PROCEDURE IF EXISTS sp_set_interview_contacts;
DROP PROCEDURE IF EXISTS sp_record_interview_outcome;
DROP PROCEDURE IF EXISTS sp_record_offer;
DROP PROCEDURE IF EXISTS sp_respond_to_offer;
DROP PROCEDURE IF EXISTS sp_add_reminder;
DROP PROCEDURE IF EXISTS sp_complete_reminder;
DROP PROCEDURE IF EXISTS sp_delete_reminder;
DROP PROCEDURE IF EXISTS sp_dashboard_stats;

DELIMITER $$

-- =============================================================================
--  0. INTERNAL HELPERS (not granted to the app role)
-- =============================================================================

-- Refuses unknown, deactivated or deleted accounts with one message.
CREATE PROCEDURE sp_assert_active_user(IN p_user_id INT UNSIGNED)
READS SQL DATA
BEGIN
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM users
                                          WHERE user_id = p_user_id
                                            AND is_active = TRUE
                                            AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5019,
            MESSAGE_TEXT = 'This account is deactivated or does not exist.';
    END IF;
END$$

-- Locks one of the user's live applications for the rest of the caller's
-- transaction and returns its status code. Must be called inside a transaction.
CREATE PROCEDURE sp_lock_application(IN  p_user_id        INT UNSIGNED,
                                     IN  p_application_id INT UNSIGNED,
                                     OUT p_status_code    VARCHAR(20))
READS SQL DATA
BEGIN
    DECLARE v_found BOOLEAN DEFAULT TRUE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_found = FALSE;

    SET p_status_code = NULL;
    SELECT s.code
      INTO p_status_code
      FROM applications a
      JOIN application_statuses s ON s.status_id = a.status_id
     WHERE a.application_id = p_application_id
       AND a.user_id        = p_user_id
       AND a.deleted_at IS NULL
       FOR UPDATE OF a;                 -- lock the user's row only, not the lookup row

    IF NOT v_found THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
            MESSAGE_TEXT = 'Application not found.';
    END IF;
END$$

-- =============================================================================
--  D (first, because procedures below use it). MATCH SCORE
-- -----------------------------------------------------------------------------
--  Same formula as v_user_job_match (Deliverable 5), so the job page, the
--  search results and the recommendations always show the same number:
--      match % = (2 x required skills held + optional skills held)
--                / (2 x required skills + optional skills)
--  NULL when the job lists no skills: "unknown" is not 0 %.
--  NOT DETERMINISTIC: the result changes when the user's skills change.
-- =============================================================================
CREATE FUNCTION fn_match_score(p_user_id INT UNSIGNED, p_job_id INT UNSIGNED)
RETURNS DECIMAL(4,1)
NOT DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE v_required_total INT;
    DECLARE v_optional_total INT;
    DECLARE v_required_have  INT;
    DECLARE v_optional_have  INT;

    -- An aggregate always returns one row, so there is no NOT FOUND case.
    SELECT SUM(js.is_required),
           SUM(NOT js.is_required),
           SUM(js.is_required AND us.skill_id IS NOT NULL),
           SUM(NOT js.is_required AND us.skill_id IS NOT NULL)
      INTO v_required_total, v_optional_total, v_required_have, v_optional_have
      FROM job_skills js
      LEFT JOIN user_skills us ON us.user_id  = p_user_id
                              AND us.skill_id = js.skill_id
     WHERE js.job_id = p_job_id;

    IF COALESCE(2 * v_required_total + v_optional_total, 0) = 0 THEN
        RETURN NULL;
    END IF;
    RETURN ROUND(100 * (2 * v_required_have + v_optional_have)
                     / (2 * v_required_total + v_optional_total), 1);
END$$

-- =============================================================================
--  A. ACCOUNT AND PROFILE
-- =============================================================================

-- Flask hashes the password (werkzeug scrypt) before calling; the database
-- never sees a plain-text password (the CHECK on its length is a second guard).
CREATE PROCEDURE sp_register_user(IN  p_full_name     VARCHAR(150),
                                  IN  p_email         VARCHAR(254),
                                  IN  p_password_hash VARCHAR(255),
                                  OUT p_user_id       INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5024,
            MESSAGE_TEXT = 'An account with this email already exists.';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_user_id = NULL;
    START TRANSACTION;
        -- Emails are compared case-insensitively by the collation, but are
        -- stored trimmed and lower-case so the UNIQUE key sees one spelling.
        INSERT INTO users (full_name, email, password_hash)
        VALUES (TRIM(p_full_name), LOWER(TRIM(p_email)), p_password_hash);
        SET p_user_id = LAST_INSERT_ID();
        -- Every user has exactly one preferences row (1:1), created here so
        -- the settings page never has to handle "no row yet".
        INSERT INTO user_preferences (user_id) VALUES (p_user_id);
    COMMIT;
END$$

-- Returns 0 or 1 row. Flask checks the hash with werkzeug and shows the same
-- "wrong email or password" message for both cases.
CREATE PROCEDURE sp_get_login(IN p_email VARCHAR(254))
READS SQL DATA
BEGIN
    SELECT user_id, full_name, password_hash, is_active, timezone
      FROM users
     WHERE email = LOWER(TRIM(p_email))
       AND deleted_at IS NULL;
END$$

CREATE PROCEDURE sp_record_login(IN p_user_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    -- One autocommitted statement: no transaction needed. Not audited (see triggers).
    UPDATE users SET last_login_at = NOW()
     WHERE user_id = p_user_id AND deleted_at IS NULL;
END$$

-- -----------------------------------------------------------------------------
--  sp_get_profile  (added in Deliverable 13, the GUI API contract)
--  users, user_preferences, user_skills and resumes are private tables, and
--  the app account has no SELECT on them (Deliverable 9). The profile page,
--  the settings page and the resume dropdown on the "Apply" form still need
--  to read them, so this procedure is their only read path. It returns four
--  result sets from ONE snapshot, like sp_get_application_detail:
--    1 profile (never password_hash)    3 my skills, by category then name
--    2 preferences, with labels         4 my resumes, the default first
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_get_profile(IN p_user_id INT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION READ ONLY;
        IF NOT EXISTS (SELECT 1 FROM users
                        WHERE user_id = p_user_id AND deleted_at IS NULL AND is_active) THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Account not found.';
        END IF;

        -- 1. Profile. The hash is left out on purpose: only sp_get_login returns it.
        SELECT u.user_id, u.full_name, u.email, u.phone, u.university, u.degree,
               u.graduation_year, u.location_id, l.city, l.country_code,
               u.timezone, u.last_login_at, u.created_at
          FROM users u
          LEFT JOIN locations l ON l.location_id = u.location_id
         WHERE u.user_id = p_user_id;

        -- 2. Preferences (always exactly one row: sp_register_user creates it).
        SELECT p.desired_salary_min, p.currency_code, p.pay_period_id, pp.label AS pay_period,
               p.preferred_location_id, l.city AS preferred_city, l.country_code AS preferred_country,
               p.work_mode_id, wm.label AS work_mode,
               p.employment_type_id, et.label AS employment_type,
               p.experience_level_id, el.label AS experience_level,
               p.willing_to_relocate, p.updated_at
          FROM user_preferences p
          LEFT JOIN pay_periods pp      ON pp.pay_period_id       = p.pay_period_id
          LEFT JOIN locations l         ON l.location_id          = p.preferred_location_id
          LEFT JOIN work_modes wm       ON wm.work_mode_id        = p.work_mode_id
          LEFT JOIN employment_types et ON et.employment_type_id  = p.employment_type_id
          LEFT JOIN experience_levels el ON el.experience_level_id = p.experience_level_id
         WHERE p.user_id = p_user_id;

        -- 3. Skills
        SELECT us.skill_id, s.name AS skill_name, sc.name AS skill_category,
               us.proficiency, us.years_experience
          FROM user_skills us
          JOIN skills s ON s.skill_id = us.skill_id
          LEFT JOIN skill_categories sc ON sc.skill_category_id = s.skill_category_id
         WHERE us.user_id = p_user_id
         ORDER BY sc.name, s.name;

        -- 4. Resumes (soft-deleted ones are hidden). file_path stays server-side:
        --    Flask streams the file, so the path is never put in a page.
        SELECT r.resume_id, r.title, r.version_label, r.file_path, r.is_default,
               r.uploaded_at, r.updated_at,
               (SELECT COUNT(*) FROM applications a
                 WHERE a.resume_id = r.resume_id AND a.deleted_at IS NULL) AS applications_using
          FROM resumes r
         WHERE r.user_id = p_user_id AND r.deleted_at IS NULL
         ORDER BY r.is_default DESC, r.uploaded_at DESC;
    COMMIT;
END$$

CREATE PROCEDURE sp_update_profile(IN p_user_id         INT UNSIGNED,
                                   IN p_full_name       VARCHAR(150),
                                   IN p_phone           VARCHAR(16),
                                   IN p_university      VARCHAR(150),
                                   IN p_degree          VARCHAR(100),
                                   IN p_graduation_year SMALLINT UNSIGNED,
                                   IN p_location_id     INT UNSIGNED,
                                   IN p_timezone        VARCHAR(64))
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        -- Empty form fields arrive as '' and are stored as NULL.
        UPDATE users
           SET full_name       = TRIM(p_full_name),
               phone           = NULLIF(TRIM(p_phone), ''),
               university      = NULLIF(TRIM(p_university), ''),
               degree          = NULLIF(TRIM(p_degree), ''),
               graduation_year = p_graduation_year,
               location_id     = p_location_id,
               timezone        = COALESCE(NULLIF(TRIM(p_timezone), ''), 'UTC')
         WHERE user_id = p_user_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

CREATE PROCEDURE sp_change_password(IN p_user_id INT UNSIGNED, IN p_new_password_hash VARCHAR(255))
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        UPDATE users SET password_hash = p_new_password_hash WHERE user_id = p_user_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

CREATE PROCEDURE sp_set_preferences(IN p_user_id               INT UNSIGNED,
                                    IN p_desired_salary_min    DECIMAL(12,2),
                                    IN p_currency_code         CHAR(3),
                                    IN p_pay_period_id         TINYINT UNSIGNED,
                                    IN p_preferred_location_id INT UNSIGNED,
                                    IN p_work_mode_id          TINYINT UNSIGNED,
                                    IN p_employment_type_id    TINYINT UNSIGNED,
                                    IN p_experience_level_id   TINYINT UNSIGNED,
                                    IN p_willing_to_relocate   BOOLEAN)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    START TRANSACTION;
        -- Upsert: works even for an account created before this procedure existed.
        INSERT INTO user_preferences
               (user_id, desired_salary_min, currency_code, pay_period_id, preferred_location_id,
                work_mode_id, employment_type_id, experience_level_id, willing_to_relocate)
        VALUES (p_user_id, p_desired_salary_min, p_currency_code, p_pay_period_id, p_preferred_location_id,
                p_work_mode_id, p_employment_type_id, p_experience_level_id, COALESCE(p_willing_to_relocate, FALSE))
        AS new_row
        ON DUPLICATE KEY UPDATE
               desired_salary_min    = new_row.desired_salary_min,
               currency_code         = new_row.currency_code,
               pay_period_id         = new_row.pay_period_id,
               preferred_location_id = new_row.preferred_location_id,
               work_mode_id          = new_row.work_mode_id,
               employment_type_id    = new_row.employment_type_id,
               experience_level_id   = new_row.experience_level_id,
               willing_to_relocate   = new_row.willing_to_relocate;
    COMMIT;
END$$

-- Soft delete. The purge event (Deliverable 8) erases the account and, by
-- cascade, all private rows after the grace period; until then an admin can
-- restore it.
CREATE PROCEDURE sp_deactivate_account(IN p_user_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        UPDATE users SET is_active = FALSE, deleted_at = NOW() WHERE user_id = p_user_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- =============================================================================
--  B. SKILLS AND RESUMES
-- =============================================================================

-- Add a skill or change its level (upsert on the (user_id, skill_id) key).
CREATE PROCEDURE sp_set_user_skill(IN p_user_id          INT UNSIGNED,
                                   IN p_skill_id         INT UNSIGNED,
                                   IN p_proficiency      TINYINT UNSIGNED,
                                   IN p_years_experience DECIMAL(3,1))
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    START TRANSACTION;
        INSERT INTO user_skills (user_id, skill_id, proficiency, years_experience)
        VALUES (p_user_id, p_skill_id, COALESCE(p_proficiency, 3), p_years_experience)
        AS new_row
        ON DUPLICATE KEY UPDATE proficiency      = new_row.proficiency,
                                years_experience = new_row.years_experience;
    COMMIT;
END$$

CREATE PROCEDURE sp_remove_user_skill(IN p_user_id INT UNSIGNED, IN p_skill_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    -- Deleting a row that is not there is not an error: the end state is the same.
    DELETE FROM user_skills WHERE user_id = p_user_id AND skill_id = p_skill_id;
END$$

-- The file itself is stored by Flask under uploads/<user_id>/; only the
-- relative path is kept here (the CHECK blocks '..' and absolute paths).
CREATE PROCEDURE sp_add_resume(IN  p_user_id       INT UNSIGNED,
                               IN  p_title         VARCHAR(100),
                               IN  p_version_label VARCHAR(30),
                               IN  p_file_path     VARCHAR(500),
                               IN  p_make_default  BOOLEAN,
                               OUT p_resume_id     INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5022,
            MESSAGE_TEXT = 'You already have a resume with this title.';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_resume_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    START TRANSACTION;
        -- The first resume is always the default. A new default first clears
        -- the old one, because UNIQUE (user_id, default_marker) allows one.
        IF p_make_default OR NOT EXISTS (SELECT 1 FROM resumes
                                          WHERE user_id = p_user_id AND deleted_at IS NULL) THEN
            UPDATE resumes SET is_default = FALSE
             WHERE user_id = p_user_id AND is_default = TRUE;
            SET p_make_default = TRUE;
        END IF;
        INSERT INTO resumes (user_id, title, version_label, file_path, is_default)
        VALUES (p_user_id, TRIM(p_title), NULLIF(TRIM(p_version_label), ''), p_file_path,
                COALESCE(p_make_default, FALSE));
        SET p_resume_id = LAST_INSERT_ID();
    COMMIT;
END$$

CREATE PROCEDURE sp_set_default_resume(IN p_user_id INT UNSIGNED, IN p_resume_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        SELECT COUNT(*) INTO v_found FROM resumes
         WHERE resume_id = p_resume_id AND user_id = p_user_id AND deleted_at IS NULL
           FOR UPDATE;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
                MESSAGE_TEXT = 'Resume not found.';
        END IF;
        -- Two statements in one transaction: clear, then set. A single UPDATE
        -- swapping both rows could hit the UNIQUE key half-way through.
        UPDATE resumes SET is_default = FALSE
         WHERE user_id = p_user_id AND is_default = TRUE AND resume_id <> p_resume_id;
        UPDATE resumes SET is_default = TRUE WHERE resume_id = p_resume_id;
    COMMIT;
END$$

-- Soft delete: applications keep pointing at the resume they were sent with,
-- so "success by resume version" stays correct.
CREATE PROCEDURE sp_delete_resume(IN p_user_id INT UNSIGNED, IN p_resume_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        SELECT COUNT(*) INTO v_found FROM resumes
         WHERE resume_id = p_resume_id AND user_id = p_user_id AND deleted_at IS NULL
           FOR UPDATE;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
                MESSAGE_TEXT = 'Resume not found.';
        END IF;
        UPDATE resumes SET deleted_at = NOW(), is_default = FALSE WHERE resume_id = p_resume_id;
    COMMIT;
END$$

-- =============================================================================
--  C. CONTACTS
-- =============================================================================

-- p_contact_id NULL creates a contact; otherwise the user's contact is updated.
CREATE PROCEDURE sp_save_contact(IN  p_user_id      INT UNSIGNED,
                                 IN  p_contact_id   INT UNSIGNED,
                                 IN  p_company_id   INT UNSIGNED,
                                 IN  p_full_name    VARCHAR(150),
                                 IN  p_job_title    VARCHAR(150),
                                 IN  p_email        VARCHAR(254),
                                 IN  p_phone        VARCHAR(16),
                                 IN  p_linkedin_url VARCHAR(255),
                                 IN  p_notes        TEXT,
                                 OUT p_out_contact_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5022,
            MESSAGE_TEXT = 'You already have a contact with this email.';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_out_contact_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    START TRANSACTION;
        IF p_contact_id IS NULL THEN
            INSERT INTO contacts (user_id, company_id, full_name, job_title, email, phone, linkedin_url, notes)
            VALUES (p_user_id, p_company_id, TRIM(p_full_name), NULLIF(TRIM(p_job_title), ''),
                    NULLIF(LOWER(TRIM(p_email)), ''), NULLIF(TRIM(p_phone), ''),
                    NULLIF(TRIM(p_linkedin_url), ''), NULLIF(TRIM(p_notes), ''));
            SET p_out_contact_id = LAST_INSERT_ID();
        ELSE
            SELECT COUNT(*) INTO v_found FROM contacts
             WHERE contact_id = p_contact_id AND user_id = p_user_id AND deleted_at IS NULL
               FOR UPDATE;
            IF v_found = 0 THEN
                SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
                    MESSAGE_TEXT = 'Contact not found.';
            END IF;
            UPDATE contacts
               SET company_id   = p_company_id,
                   full_name    = TRIM(p_full_name),
                   job_title    = NULLIF(TRIM(p_job_title), ''),
                   email        = NULLIF(LOWER(TRIM(p_email)), ''),
                   phone        = NULLIF(TRIM(p_phone), ''),
                   linkedin_url = NULLIF(TRIM(p_linkedin_url), ''),
                   notes        = NULLIF(TRIM(p_notes), '')
             WHERE contact_id = p_contact_id;
            SET p_out_contact_id = p_contact_id;
        END IF;
    COMMIT;
END$$

-- Soft delete: past referrals and interviews still show who it was.
CREATE PROCEDURE sp_delete_contact(IN p_user_id INT UNSIGNED, IN p_contact_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        SELECT COUNT(*) INTO v_found FROM contacts
         WHERE contact_id = p_contact_id AND user_id = p_user_id AND deleted_at IS NULL
           FOR UPDATE;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
                MESSAGE_TEXT = 'Contact not found.';
        END IF;
        UPDATE contacts SET deleted_at = NOW() WHERE contact_id = p_contact_id;
    COMMIT;
END$$

-- =============================================================================
--  D. JOB SEARCH, RECOMMENDATIONS, SAVED JOBS
-- =============================================================================

-- -----------------------------------------------------------------------------
--  sp_search_jobs: the job board.
--  Every filter is optional (NULL = any). Keyword search uses the FULLTEXT
--  index (Q1); without keywords the newest jobs come first.
--
--  WHY DYNAMIC SQL: a static "(p IS NULL OR col = p)" for every filter would
--  stop MySQL from choosing the right index for the filters actually used.
--  The statement is built from FIXED fragments only; every value is passed as
--  a ? placeholder with EXECUTE ... USING, so user input is never part of the
--  SQL text (no injection). An unused filter becomes "AND ? IS NULL", which is
--  a constant TRUE the optimizer removes, so USING always has the same list.
--
--  PAGING: returns at most p_page_size + 1 rows. If the extra row arrives,
--  the GUI shows a "Next" button and drops it (no expensive COUNT(*) over a
--  1M-row FULLTEXT result).
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_search_jobs(IN p_user_id             INT UNSIGNED,
                                IN p_keywords            VARCHAR(200),
                                IN p_work_mode_id        TINYINT UNSIGNED,
                                IN p_experience_level_id TINYINT UNSIGNED,
                                IN p_employment_type_id  TINYINT UNSIGNED,
                                IN p_location_id         INT UNSIGNED,
                                IN p_min_salary_usd      DECIMAL(12,2),
                                IN p_page                INT UNSIGNED,
                                IN p_page_size           TINYINT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE v_keywords VARCHAR(400) DEFAULT NULLIF(TRIM(p_keywords), '');
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        SET @sj_sql = NULL, @sj_kw = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    IF p_page_size IS NULL OR p_page_size NOT BETWEEN 1 AND 50 THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'Page size must be between 1 and 50.';
    END IF;
    SET p_page = GREATEST(COALESCE(p_page, 1), 1);

    -- Keywords -> BOOLEAN MODE with every word REQUIRED ("data engineer" means
    -- data AND engineer, as in any job board). NATURAL LANGUAGE MODE treats the
    -- words as OR: on 1M postings "data engineer" matched most of the table and
    -- took 6.4 s to rank; with +data +engineer it takes milliseconds
    -- (Deliverable 11, section 11.4). The user's own operator characters are
    -- removed first, so typing a quote or a minus can never cause a syntax
    -- error. Words shorter than 3 characters (and stopwords) stay OPTIONAL: they are not in the
    -- FULLTEXT index (innodb_ft_min_token_size = 3), and requiring one ("C",
    -- "Go") would return nothing. Those skills are matched by the skill filter.
    IF v_keywords IS NOT NULL THEN
        SET v_keywords = TRIM(REGEXP_REPLACE(REGEXP_REPLACE(v_keywords, '[-+<>()~*"@]', ' '), '[[:space:]]+', ' '));
        -- (?!...) skips InnoDB's default stopwords: they are not indexed either,
        -- so "+the" would also match nothing.
        SET v_keywords = NULLIF(REGEXP_REPLACE(v_keywords,
            '(^| )(?!(?i:about|are|com|for|from|how|that|the|this|was|what|when|where|who|will|with|und|www)( |$))([^ ]{3,})',
            '$1+$3'), '');
    END IF;

    -- EXECUTE ... USING only accepts user variables. They are cleared below.
    SET @sj_user   = p_user_id,
        @sj_kw     = v_keywords,
        @sj_mode   = p_work_mode_id,
        @sj_level  = p_experience_level_id,
        @sj_type   = p_employment_type_id,
        @sj_loc    = p_location_id,
        @sj_salary = p_min_salary_usd,
        @sj_limit  = p_page_size + 1,
        @sj_offset = (p_page - 1) * p_page_size;

    -- The INNER query finds one page of job ids on job_postings alone, so the
    -- index does the work (Q3 "newest open jobs", Q5 mode/level, Q1 FULLTEXT).
    -- The OUTER query adds labels from v_job_search and the per-user columns
    -- for those page_size + 1 rows only; fn_match_score never runs for the
    -- other matching postings. (Joining the label view inside the page query
    -- made "newest 20" take 227 ms instead of 0.1 ms in testing.)
    -- The salary expression is the same as v_job_search.annual_salary_usd.
    SET @sj_sql = CONCAT(
        'SELECT v.job_id, v.title, v.company_name, v.city, v.country_code, v.work_mode, ',
        '       v.experience_level, v.employment_type, v.annual_salary_usd, v.posted_date, ',
        '       v.days_since_posted, r.relevance, ',
        '       fn_match_score(?, v.job_id) AS match_pct, ',
        '       EXISTS (SELECT 1 FROM saved_jobs sj WHERE sj.user_id = ? AND sj.job_id = v.job_id) AS is_saved, ',
        '       EXISTS (SELECT 1 FROM applications a WHERE a.user_id = ? AND a.job_id = v.job_id ',
        '                  AND a.deleted_at IS NULL) AS has_applied ',
        '  FROM (SELECT jp.job_id, jp.posted_date, ',
        IF(v_keywords IS NULL,
           'COALESCE(?, 0)',
           CONCAT('MATCH (jp.title, jp.description) AGAINST (', QUOTE(v_keywords), ' IN BOOLEAN MODE)')),
        ' AS relevance ',
        '          FROM job_postings jp ',
        IF(p_min_salary_usd IS NULL, '',
           'JOIN pay_periods pp ON pp.pay_period_id = jp.pay_period_id JOIN currencies cur ON cur.currency_code = jp.currency_code '),
        '         WHERE jp.closed_at IS NULL ',
        IF(v_keywords IS NULL, 'AND ? IS NULL ',
           CONCAT('AND MATCH (jp.title, jp.description) AGAINST (', QUOTE(v_keywords), ' IN BOOLEAN MODE) ')),
        IF(p_work_mode_id        IS NULL, 'AND ? IS NULL ', 'AND jp.work_mode_id = ? '),
        IF(p_experience_level_id IS NULL, 'AND ? IS NULL ', 'AND jp.experience_level_id = ? '),
        IF(p_employment_type_id  IS NULL, 'AND ? IS NULL ', 'AND jp.employment_type_id = ? '),
        IF(p_location_id         IS NULL, 'AND ? IS NULL ', 'AND jp.location_id = ? '),
        IF(p_min_salary_usd      IS NULL, 'AND ? IS NULL ',
           'AND ROUND((COALESCE(jp.salary_min, jp.salary_max) + COALESCE(jp.salary_max, jp.salary_min)) / 2 * pp.annual_multiplier * cur.usd_rate, 0) >= ? '),
        IF(v_keywords IS NULL,
           'ORDER BY jp.posted_date DESC, jp.job_id DESC ',
           'ORDER BY relevance DESC, jp.posted_date DESC, jp.job_id DESC '),
        '         LIMIT ? OFFSET ?) AS r ',
        '  JOIN v_job_search v ON v.job_id = r.job_id ',
        -- a derived table has no order of its own, so the order is repeated
        IF(v_keywords IS NULL,
           'ORDER BY r.posted_date DESC, r.job_id DESC',
           'ORDER BY r.relevance DESC, r.posted_date DESC, r.job_id DESC'));

    -- The search terms go into the statement as a QUOTE()d literal, not a "?":
    -- with a placeholder MySQL cannot see that the MATCH in the select list and
    -- the one in WHERE are the same expression and scores every hit twice
    -- (1.1 s instead of 0.55 s for a broad search on 1M rows, Deliverable 11).
    -- QUOTE() escapes quotes and backslashes, and the operators were already
    -- stripped above, so the literal cannot change the statement.
    PREPARE stmt_search_jobs FROM @sj_sql;
    IF v_keywords IS NULL THEN
        EXECUTE stmt_search_jobs USING @sj_user, @sj_user, @sj_user, @sj_kw, @sj_kw,
                                       @sj_mode, @sj_level, @sj_type, @sj_loc, @sj_salary,
                                       @sj_limit, @sj_offset;
    ELSE
        EXECUTE stmt_search_jobs USING @sj_user, @sj_user, @sj_user,
                                       @sj_mode, @sj_level, @sj_type, @sj_loc, @sj_salary,
                                       @sj_limit, @sj_offset;
    END IF;
    DEALLOCATE PREPARE stmt_search_jobs;

    SET @sj_sql = NULL, @sj_user = NULL, @sj_kw = NULL, @sj_mode = NULL, @sj_level = NULL,
        @sj_type = NULL, @sj_loc = NULL, @sj_salary = NULL, @sj_limit = NULL, @sj_offset = NULL;
END$$

-- -----------------------------------------------------------------------------
--  sp_recommend_jobs: "jobs for you".
--  1. Candidates: open postings from the last 90 days that need at least one
--     skill the user has. They are found FROM the user's skills through the
--     covering index ix_job_skills_skill_required, so the 1M job_skills rows
--     are never scanned.
--  2. Preferences filter them: work mode, employment type, seniority within
--     one level, location (unless willing to relocate, or the job is remote),
--     and salary (jobs without a salary are kept: unknown is not "too low").
--  3. Jobs the user already applied to are left out.
--  4. Ranked by the same match formula as fn_match_score, then by recency.
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_recommend_jobs(IN p_user_id INT UNSIGNED, IN p_limit TINYINT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE v_mode       TINYINT UNSIGNED;
    DECLARE v_type       TINYINT UNSIGNED;
    DECLARE v_rank       TINYINT UNSIGNED;
    DECLARE v_location   INT UNSIGNED;
    DECLARE v_relocate   BOOLEAN DEFAULT FALSE;
    DECLARE v_salary_usd DECIMAL(14,2);
    DECLARE v_remote     TINYINT UNSIGNED;

    CALL sp_assert_active_user(p_user_id);
    IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The number of recommendations must be between 1 and 50.';
    END IF;

    -- Preferences: a missing row or a NULL field means "no preference".
    -- (One-row aggregate, so no NOT FOUND warning for a user without a row.)
    SELECT MAX(up.work_mode_id), MAX(up.employment_type_id), MAX(el.seniority_rank),
           MAX(up.preferred_location_id), COALESCE(MAX(up.willing_to_relocate), FALSE),
           MAX(up.desired_salary_min * pp.annual_multiplier * cur.usd_rate)
      INTO v_mode, v_type, v_rank, v_location, v_relocate, v_salary_usd
      FROM user_preferences up
      LEFT JOIN experience_levels el ON el.experience_level_id = up.experience_level_id
      LEFT JOIN pay_periods       pp ON pp.pay_period_id      = up.pay_period_id
      LEFT JOIN currencies        cur ON cur.currency_code    = up.currency_code
     WHERE up.user_id = p_user_id;
    SET v_remote = (SELECT work_mode_id FROM work_modes WHERE code = 'remote');

    SELECT v.job_id, v.title, v.company_name, v.city, v.country_code, v.work_mode,
           v.experience_level, v.employment_type, v.annual_salary_usd, v.posted_date,
           m.required_total, m.required_have, m.optional_total, m.optional_have,
           ROUND(100 * (2 * m.required_have + m.optional_have)
                     / (2 * m.required_total + m.optional_total), 1) AS match_pct
      FROM (SELECT hits.job_id, hits.required_have, hits.optional_have,
                   tot.required_total, tot.optional_total
              FROM (SELECT js.job_id,
                           SUM(js.is_required)     AS required_have,
                           SUM(NOT js.is_required) AS optional_have
                      FROM user_skills us
                      JOIN job_skills js ON js.skill_id = us.skill_id
                     WHERE us.user_id = p_user_id
                     GROUP BY js.job_id) AS hits
              JOIN job_postings jp ON jp.job_id = hits.job_id
              LEFT JOIN experience_levels el ON el.experience_level_id = jp.experience_level_id
              -- LATERAL (MySQL 8.0.14+): the job's skill totals, read by primary key
              -- only for candidates that survived the filters above.
              JOIN LATERAL (SELECT SUM(t.is_required)     AS required_total,
                                   SUM(NOT t.is_required) AS optional_total
                              FROM job_skills t
                             WHERE t.job_id = hits.job_id) AS tot ON TRUE
             WHERE jp.closed_at IS NULL
               AND jp.posted_date >= CURRENT_DATE - INTERVAL 90 DAY
               AND (v_mode IS NULL OR jp.work_mode_id IS NULL OR jp.work_mode_id = v_mode)
               AND (v_type IS NULL OR jp.employment_type_id IS NULL OR jp.employment_type_id = v_type)
               AND (v_rank IS NULL OR el.seniority_rank IS NULL OR ABS(el.seniority_rank - v_rank) <= 1)
               AND (v_location IS NULL OR v_relocate OR jp.work_mode_id = v_remote
                    OR jp.location_id = v_location)
               AND NOT EXISTS (SELECT 1 FROM applications a
                                WHERE a.user_id = p_user_id AND a.job_id = hits.job_id)
           ) AS m
      JOIN v_job_search v ON v.job_id = m.job_id
     WHERE v_salary_usd IS NULL OR v.annual_salary_usd IS NULL OR v.annual_salary_usd >= v_salary_usd
     ORDER BY match_pct DESC, v.posted_date DESC, v.job_id DESC
     LIMIT p_limit;
END$$

CREATE PROCEDURE sp_save_job(IN p_user_id INT UNSIGNED, IN p_job_id INT UNSIGNED, IN p_note VARCHAR(255))
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    IF NOT EXISTS (SELECT 1 FROM job_postings WHERE job_id = p_job_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Job not found.';
    END IF;
    START TRANSACTION;
        -- Saving twice just updates the note.
        INSERT INTO saved_jobs (user_id, job_id, note)
        VALUES (p_user_id, p_job_id, NULLIF(TRIM(p_note), ''))
        AS new_row
        ON DUPLICATE KEY UPDATE note = new_row.note;
    COMMIT;
END$$

CREATE PROCEDURE sp_unsave_job(IN p_user_id INT UNSIGNED, IN p_job_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DELETE FROM saved_jobs WHERE user_id = p_user_id AND job_id = p_job_id;
END$$

-- =============================================================================
--  E. APPLICATIONS
-- =============================================================================

-- -----------------------------------------------------------------------------
--  sp_apply_to_job
--  Smart defaults: the default resume when none is chosen; channel "Referral"
--  when a referral contact is given; today when no date is given. Adds a
--  system follow-up reminder one week after applying (unless that date has
--  already passed, for an application logged late).
--  The triggers check the rest (posting open, ownership, date) and write the
--  first history row and the audit row.
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_apply_to_job(IN  p_user_id             INT UNSIGNED,
                                 IN  p_job_id              INT UNSIGNED,
                                 IN  p_resume_id           INT UNSIGNED,
                                 IN  p_channel_id          TINYINT UNSIGNED,
                                 IN  p_referral_contact_id INT UNSIGNED,
                                 IN  p_applied_date        DATE,
                                 IN  p_priority            TINYINT UNSIGNED,
                                 IN  p_cover_letter        TEXT,
                                 IN  p_notes               TEXT,
                                 OUT p_application_id      INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_resume_id  INT UNSIGNED;
    DECLARE v_channel_id TINYINT UNSIGNED;
    DECLARE v_applied    DATE DEFAULT COALESCE(p_applied_date, CURRENT_DATE);

    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5022,
            MESSAGE_TEXT = 'You have already applied to this job. If you deleted it, restore it instead.';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        RESIGNAL;
    END;

    SET p_application_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    IF NOT EXISTS (SELECT 1 FROM job_postings WHERE job_id = p_job_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Job not found.';
    END IF;

    SET v_resume_id  = COALESCE(p_resume_id,
                                (SELECT resume_id FROM resumes
                                  WHERE user_id = p_user_id AND default_marker = 1));
    SET v_channel_id = COALESCE(p_channel_id,
                                IF(p_referral_contact_id IS NOT NULL,
                                   (SELECT channel_id FROM application_channels WHERE code = 'referral'),
                                   NULL));
    SET @app_user_id = p_user_id, @status_change_at = NULL, @status_change_note = NULL;

    START TRANSACTION;
        INSERT INTO applications (user_id, job_id, resume_id, channel_id, referral_contact_id,
                                  applied_date, priority, cover_letter, notes)
        VALUES (p_user_id, p_job_id, v_resume_id, v_channel_id, p_referral_contact_id,
                v_applied, COALESCE(p_priority, 3),
                NULLIF(TRIM(p_cover_letter), ''), NULLIF(TRIM(p_notes), ''));
        -- Rows inserted by the triggers do not change LAST_INSERT_ID() here:
        -- MySQL restores it when a trigger ends.
        SET p_application_id = LAST_INSERT_ID();

        IF v_applied + INTERVAL 7 DAY > CURRENT_DATE THEN
            INSERT INTO reminders (user_id, application_id, reminder_type, title, due_at, created_by)
            VALUES (p_user_id, p_application_id, 'follow_up', 'Follow up on your application',
                    TIMESTAMP(v_applied + INTERVAL 7 DAY, '09:00:00'), 'system');
        END IF;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- Edits everything except the status (which has its own procedure).
CREATE PROCEDURE sp_update_application(IN p_user_id             INT UNSIGNED,
                                       IN p_application_id      INT UNSIGNED,
                                       IN p_resume_id           INT UNSIGNED,
                                       IN p_channel_id          TINYINT UNSIGNED,
                                       IN p_referral_contact_id INT UNSIGNED,
                                       IN p_applied_date        DATE,
                                       IN p_priority            TINYINT UNSIGNED,
                                       IN p_cover_letter        TEXT,
                                       IN p_notes               TEXT)
MODIFIES SQL DATA
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);
        UPDATE applications
           SET resume_id           = p_resume_id,
               channel_id          = p_channel_id,
               referral_contact_id = p_referral_contact_id,
               applied_date        = COALESCE(p_applied_date, applied_date),
               priority            = COALESCE(p_priority, priority),
               cover_letter        = NULLIF(TRIM(p_cover_letter), ''),
               notes               = NULLIF(TRIM(p_notes), '')
         WHERE application_id = p_application_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- -----------------------------------------------------------------------------
--  sp_change_application_status: the Kanban drag-and-drop.
--  Dropping a card on its own column is a no-op, not an error. The trigger
--  checks the move against status_transitions and writes the history row.
--  p_changed_at lets a user log a change that happened earlier ("they called
--  me on Tuesday"); the trigger keeps it after the previous change and not in
--  the future.
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_change_application_status(IN p_user_id        INT UNSIGNED,
                                              IN p_application_id INT UNSIGNED,
                                              IN p_new_status_id  TINYINT UNSIGNED,
                                              IN p_note           VARCHAR(255),
                                              IN p_changed_at     DATETIME)
MODIFIES SQL DATA
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    IF NOT EXISTS (SELECT 1 FROM application_statuses WHERE status_id = p_new_status_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Unknown status.';
    END IF;

    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);
        IF v_code <> (SELECT code FROM application_statuses WHERE status_id = p_new_status_id) THEN
            SET @status_change_note = NULLIF(TRIM(p_note), ''),
                @status_change_at   = p_changed_at;
            UPDATE applications SET status_id = p_new_status_id
             WHERE application_id = p_application_id;
        END IF;
    COMMIT;
    SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
END$$

-- Soft delete. The trigger completes the application's open reminders.
CREATE PROCEDURE sp_delete_application(IN p_user_id INT UNSIGNED, IN p_application_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);
        UPDATE applications SET deleted_at = NOW() WHERE application_id = p_application_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- "Undo" for a deleted application, until the purge event removes it.
CREATE PROCEDURE sp_restore_application(IN p_user_id INT UNSIGNED, IN p_application_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        SELECT COUNT(*) INTO v_found FROM applications
         WHERE application_id = p_application_id AND user_id = p_user_id
           AND deleted_at IS NOT NULL
           FOR UPDATE;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021,
                MESSAGE_TEXT = 'Deleted application not found.';
        END IF;
        UPDATE applications SET deleted_at = NULL WHERE application_id = p_application_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- -----------------------------------------------------------------------------
--  sp_get_application_detail: everything the application page shows, as FIVE
--  result sets from ONE consistent snapshot (a READ ONLY transaction under
--  REPEATABLE READ), so the timeline can never disagree with the header.
--    1 header (overview + full cover letter)   4 offer (0 or 1 row)
--    2 status timeline, oldest first           5 reminders
--    3 interviews with interviewers
--  Flask reads them with cursor.stored_results().
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_get_application_detail(IN p_user_id INT UNSIGNED, IN p_application_id INT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION READ ONLY;
        IF NOT EXISTS (SELECT 1 FROM applications
                        WHERE application_id = p_application_id AND user_id = p_user_id
                          AND deleted_at IS NULL) THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Application not found.';
        END IF;

        SELECT o.*, a.cover_letter
          FROM v_application_overview o
          JOIN applications a ON a.application_id = o.application_id
         WHERE o.user_id = p_user_id AND o.application_id = p_application_id;

        SELECT h.history_id, h.changed_at,
               f.label AS from_status, t.label AS to_status, t.color_hex AS to_color,
               h.change_note
          FROM application_status_history h
          LEFT JOIN application_statuses f ON f.status_id = h.from_status_id
          JOIN application_statuses t      ON t.status_id = h.to_status_id
         WHERE h.application_id = p_application_id
         ORDER BY h.changed_at, h.history_id;

        SELECT * FROM v_interview_calendar
         WHERE user_id = p_user_id AND application_id = p_application_id
         ORDER BY round_no;

        SELECT * FROM v_offer_comparison
         WHERE user_id = p_user_id AND application_id = p_application_id;

        SELECT * FROM v_reminders
         WHERE user_id = p_user_id AND application_id = p_application_id
         ORDER BY completed_at IS NOT NULL, due_at;
    COMMIT;
END$$

-- =============================================================================
--  F. INTERVIEWS
-- =============================================================================

-- -----------------------------------------------------------------------------
--  sp_schedule_interview
--  * Round number = next free round for the application (the application row
--    is locked, so two tabs cannot both get round 2).
--  * An application still before the interview stage (Applied, Screening,
--    Assessment, No response) moves to Interviewing, with a history note.
--  * Interviewers come as a JSON array of contact ids, e.g. '[12, 15]', and
--    are inserted in one statement with JSON_TABLE (MySQL 8). The trigger
--    checks each one is the user's own contact.
--  * A preparation reminder is added one day before, if that is still ahead.
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_schedule_interview(IN  p_user_id           INT UNSIGNED,
                                       IN  p_application_id    INT UNSIGNED,
                                       IN  p_interview_type_id TINYINT UNSIGNED,
                                       IN  p_mode              VARCHAR(10),
                                       IN  p_scheduled_at      DATETIME,
                                       IN  p_duration_minutes  SMALLINT UNSIGNED,
                                       IN  p_location_or_link  VARCHAR(500),
                                       IN  p_interviewer_ids   JSON,
                                       OUT p_interview_id      INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_code       VARCHAR(20);
    DECLARE v_round      TINYINT UNSIGNED;
    DECLARE v_type_label VARCHAR(60);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        RESIGNAL;
    END;

    SET p_interview_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    IF p_mode IS NULL OR p_mode NOT IN ('onsite', 'video', 'phone') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The interview mode must be onsite, video or phone.';
    END IF;
    IF p_scheduled_at IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Choose a date and time.';
    END IF;
    IF p_interviewer_ids IS NOT NULL AND JSON_TYPE(p_interviewer_ids) <> 'ARRAY' THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'Interviewers must be a list of contact ids.';
    END IF;
    SET v_type_label = (SELECT label FROM interview_types WHERE interview_type_id = p_interview_type_id);
    IF v_type_label IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Unknown interview type.';
    END IF;

    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);

        IF v_code IN ('applied', 'screening', 'assessment', 'ghosted') THEN
            SET @status_change_note = CONCAT('Interview scheduled: ', v_type_label);
            UPDATE applications
               SET status_id = (SELECT status_id FROM application_statuses WHERE code = 'interviewing')
             WHERE application_id = p_application_id;
        END IF;

        SET v_round = (SELECT COALESCE(MAX(round_no), 0) + 1
                         FROM interviews WHERE application_id = p_application_id);
        INSERT INTO interviews (application_id, round_no, interview_type_id, mode,
                                scheduled_at, duration_minutes, location_or_link)
        VALUES (p_application_id, v_round, p_interview_type_id, p_mode,
                p_scheduled_at, COALESCE(p_duration_minutes, 60), NULLIF(TRIM(p_location_or_link), ''));
        SET p_interview_id = LAST_INSERT_ID();

        IF p_interviewer_ids IS NOT NULL THEN
            INSERT INTO interview_contacts (interview_id, contact_id)
            SELECT DISTINCT p_interview_id, jt.contact_id
              FROM JSON_TABLE(p_interviewer_ids, '$[*]'
                              COLUMNS (contact_id INT UNSIGNED PATH '$' ERROR ON ERROR)) AS jt;
        END IF;

        IF p_scheduled_at - INTERVAL 1 DAY > NOW() THEN
            INSERT INTO reminders (user_id, interview_id, reminder_type, title, due_at, created_by)
            VALUES (p_user_id, p_interview_id, 'interview_prep',
                    CONCAT('Prepare for round ', v_round, ' (', v_type_label, ')'),
                    p_scheduled_at - INTERVAL 1 DAY, 'system');
        END IF;
    COMMIT;
    SET @app_user_id = NULL, @status_change_note = NULL;
END$$

-- Reschedule or edit. Moving the time also moves the open system
-- preparation reminder, so it still fires one day before.
CREATE PROCEDURE sp_update_interview(IN p_user_id           INT UNSIGNED,
                                     IN p_interview_id      INT UNSIGNED,
                                     IN p_interview_type_id TINYINT UNSIGNED,
                                     IN p_mode              VARCHAR(10),
                                     IN p_scheduled_at      DATETIME,
                                     IN p_duration_minutes  SMALLINT UNSIGNED,
                                     IN p_location_or_link  VARCHAR(500))
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    IF p_mode IS NOT NULL AND p_mode NOT IN ('onsite', 'video', 'phone') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The interview mode must be onsite, video or phone.';
    END IF;

    SET @app_user_id = p_user_id;
    START TRANSACTION;
        SELECT COUNT(*) INTO v_found
          FROM interviews i
          JOIN applications a ON a.application_id = i.application_id
         WHERE i.interview_id = p_interview_id AND a.user_id = p_user_id AND a.deleted_at IS NULL
           FOR UPDATE OF i;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Interview not found.';
        END IF;

        UPDATE interviews
           SET interview_type_id = COALESCE(p_interview_type_id, interview_type_id),
               mode              = COALESCE(p_mode, mode),
               scheduled_at      = COALESCE(p_scheduled_at, scheduled_at),
               duration_minutes  = COALESCE(p_duration_minutes, duration_minutes),
               location_or_link  = NULLIF(TRIM(p_location_or_link), '')
         WHERE interview_id = p_interview_id;

        IF p_scheduled_at IS NOT NULL THEN
            UPDATE reminders
               SET due_at = p_scheduled_at - INTERVAL 1 DAY
             WHERE interview_id = p_interview_id
               AND created_by = 'system'
               AND reminder_type = 'interview_prep'
               AND completed_at IS NULL;
        END IF;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- Replaces the interviewer list with the given JSON array ('[]' clears it).
CREATE PROCEDURE sp_set_interview_contacts(IN p_user_id         INT UNSIGNED,
                                           IN p_interview_id    INT UNSIGNED,
                                           IN p_interviewer_ids JSON)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_interviewer_ids IS NULL OR JSON_TYPE(p_interviewer_ids) <> 'ARRAY' THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'Interviewers must be a list of contact ids.';
    END IF;

    START TRANSACTION;
        SELECT COUNT(*) INTO v_found
          FROM interviews i
          JOIN applications a ON a.application_id = i.application_id
         WHERE i.interview_id = p_interview_id AND a.user_id = p_user_id AND a.deleted_at IS NULL
           FOR UPDATE OF i;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Interview not found.';
        END IF;

        DELETE FROM interview_contacts WHERE interview_id = p_interview_id;
        INSERT INTO interview_contacts (interview_id, contact_id)
        SELECT DISTINCT p_interview_id, jt.contact_id
          FROM JSON_TABLE(p_interviewer_ids, '$[*]'
                          COLUMNS (contact_id INT UNSIGNED PATH '$' ERROR ON ERROR)) AS jt;
    COMMIT;
END$$

-- Records the result. The trigger completes the interview's reminders once
-- it is no longer pending. The application status is NOT changed
-- automatically: a failed round 1 does not always mean a rejection.
CREATE PROCEDURE sp_record_interview_outcome(IN p_user_id      INT UNSIGNED,
                                             IN p_interview_id INT UNSIGNED,
                                             IN p_outcome      VARCHAR(10),
                                             IN p_feedback     TEXT)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL;
        RESIGNAL;
    END;

    IF p_outcome IS NULL OR p_outcome NOT IN ('pending', 'passed', 'failed', 'cancelled', 'no_show') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The outcome must be pending, passed, failed, cancelled or no_show.';
    END IF;

    SET @app_user_id = p_user_id;
    START TRANSACTION;
        SELECT COUNT(*) INTO v_found
          FROM interviews i
          JOIN applications a ON a.application_id = i.application_id
         WHERE i.interview_id = p_interview_id AND a.user_id = p_user_id AND a.deleted_at IS NULL
           FOR UPDATE OF i;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Interview not found.';
        END IF;

        UPDATE interviews
           SET outcome  = p_outcome,
               feedback = COALESCE(NULLIF(TRIM(p_feedback), ''), feedback)
         WHERE interview_id = p_interview_id;
    COMMIT;
    SET @app_user_id = NULL;
END$$

-- =============================================================================
--  G. OFFERS
-- =============================================================================

-- -----------------------------------------------------------------------------
--  sp_record_offer: one form, two cases.
--  * Not at Offer yet: the application moves to Offer first (so the offer
--    trigger is satisfied). If that move is illegal (e.g. from Rejected) the
--    status trigger refuses it with its own message, 5001.
--  * Already at Offer: the existing offer is updated (one offer per application).
--  A deadline reminder is added (or moved) for the day before the deadline.
-- -----------------------------------------------------------------------------
CREATE PROCEDURE sp_record_offer(IN  p_user_id            INT UNSIGNED,
                                 IN  p_application_id     INT UNSIGNED,
                                 IN  p_base_salary        DECIMAL(12,2),
                                 IN  p_currency_code      CHAR(3),
                                 IN  p_pay_period_id      TINYINT UNSIGNED,
                                 IN  p_signing_bonus      DECIMAL(12,2),
                                 IN  p_annual_bonus_pct   DECIMAL(5,2),
                                 IN  p_equity_description VARCHAR(255),
                                 IN  p_benefits_summary   TEXT,
                                 IN  p_received_date      DATE,
                                 IN  p_start_date         DATE,
                                 IN  p_response_deadline  DATE,
                                 OUT p_offer_id           INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE v_due  DATETIME;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        RESIGNAL;
    END;

    SET p_offer_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);

        IF v_code <> 'offer' THEN
            SET @status_change_note = 'Offer received';
            UPDATE applications
               SET status_id = (SELECT status_id FROM application_statuses WHERE code = 'offer')
             WHERE application_id = p_application_id;
        END IF;

        INSERT INTO offers (application_id, base_salary, currency_code, pay_period_id, signing_bonus,
                            annual_bonus_pct, equity_description, benefits_summary, received_date,
                            start_date, response_deadline)
        VALUES (p_application_id, p_base_salary, UPPER(p_currency_code), p_pay_period_id, p_signing_bonus,
                p_annual_bonus_pct, NULLIF(TRIM(p_equity_description), ''), NULLIF(TRIM(p_benefits_summary), ''),
                COALESCE(p_received_date, CURRENT_DATE), p_start_date, p_response_deadline)
        AS new_row
        ON DUPLICATE KEY UPDATE
               base_salary        = new_row.base_salary,
               currency_code      = new_row.currency_code,
               pay_period_id      = new_row.pay_period_id,
               signing_bonus      = new_row.signing_bonus,
               annual_bonus_pct   = new_row.annual_bonus_pct,
               equity_description = new_row.equity_description,
               benefits_summary   = new_row.benefits_summary,
               received_date      = new_row.received_date,
               start_date         = new_row.start_date,
               response_deadline  = new_row.response_deadline;
        -- LAST_INSERT_ID() is not set on the UPDATE path, so read the id back.
        SET p_offer_id = (SELECT offer_id FROM offers WHERE application_id = p_application_id);

        SET v_due = TIMESTAMP(p_response_deadline - INTERVAL 1 DAY, '09:00:00');
        IF v_due > NOW() THEN
            IF EXISTS (SELECT 1 FROM reminders
                        WHERE application_id = p_application_id AND reminder_type = 'deadline'
                          AND created_by = 'system' AND completed_at IS NULL) THEN
                UPDATE reminders SET due_at = v_due
                 WHERE application_id = p_application_id AND reminder_type = 'deadline'
                   AND created_by = 'system' AND completed_at IS NULL;
            ELSE
                INSERT INTO reminders (user_id, application_id, reminder_type, title, due_at, created_by)
                VALUES (p_user_id, p_application_id, 'deadline', 'Decide on the offer', v_due, 'system');
            END IF;
        END IF;
    COMMIT;
    SET @app_user_id = NULL, @status_change_note = NULL;
END$$

-- Accept or decline. The triggers check that the application is at Offer and
-- has an offer row, then close its reminders.
CREATE PROCEDURE sp_respond_to_offer(IN p_user_id        INT UNSIGNED,
                                     IN p_application_id INT UNSIGNED,
                                     IN p_accept         BOOLEAN,
                                     IN p_note           VARCHAR(255))
MODIFIES SQL DATA
BEGIN
    DECLARE v_code VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;
        RESIGNAL;
    END;

    IF p_accept IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Choose accept or decline.';
    END IF;
    CALL sp_assert_active_user(p_user_id);
    SET @app_user_id = p_user_id;
    START TRANSACTION;
        CALL sp_lock_application(p_user_id, p_application_id, v_code);
        SET @status_change_note = NULLIF(TRIM(p_note), '');
        UPDATE applications
           SET status_id = (SELECT status_id FROM application_statuses
                             WHERE code = IF(p_accept, 'accepted', 'declined'))
         WHERE application_id = p_application_id;
    COMMIT;
    SET @app_user_id = NULL, @status_change_note = NULL;
END$$

-- =============================================================================
--  H. REMINDERS
-- =============================================================================

-- Link to an application, OR an interview, OR neither (a general to-do).
-- The trigger enforces the exclusive arc and ownership.
CREATE PROCEDURE sp_add_reminder(IN  p_user_id        INT UNSIGNED,
                                 IN  p_application_id INT UNSIGNED,
                                 IN  p_interview_id   INT UNSIGNED,
                                 IN  p_reminder_type  VARCHAR(20),
                                 IN  p_title          VARCHAR(150),
                                 IN  p_due_at         DATETIME,
                                 OUT p_reminder_id    INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_reminder_id = NULL;
    CALL sp_assert_active_user(p_user_id);
    IF COALESCE(p_reminder_type, 'custom') NOT IN
       ('follow_up', 'interview_prep', 'deadline', 'networking', 'custom') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Unknown reminder type.';
    END IF;
    IF p_due_at IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023, MESSAGE_TEXT = 'Choose when the reminder is due.';
    END IF;

    START TRANSACTION;
        INSERT INTO reminders (user_id, application_id, interview_id, reminder_type, title, due_at, created_by)
        VALUES (p_user_id, p_application_id, p_interview_id, COALESCE(p_reminder_type, 'custom'),
                TRIM(p_title), p_due_at, 'user');
        SET p_reminder_id = LAST_INSERT_ID();
    COMMIT;
END$$

-- Completing twice keeps the first completion time (idempotent).
CREATE PROCEDURE sp_complete_reminder(IN p_user_id INT UNSIGNED, IN p_reminder_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE v_found INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        SELECT COUNT(*) INTO v_found FROM reminders
         WHERE reminder_id = p_reminder_id AND user_id = p_user_id
           FOR UPDATE;
        IF v_found = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Reminder not found.';
        END IF;
        UPDATE reminders SET completed_at = COALESCE(completed_at, NOW())
         WHERE reminder_id = p_reminder_id;
    COMMIT;
END$$

CREATE PROCEDURE sp_delete_reminder(IN p_user_id INT UNSIGNED, IN p_reminder_id INT UNSIGNED)
MODIFIES SQL DATA
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
        DELETE FROM reminders WHERE reminder_id = p_reminder_id AND user_id = p_user_id;
        IF ROW_COUNT() = 0 THEN
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5021, MESSAGE_TEXT = 'Reminder not found.';
        END IF;
    COMMIT;
END$$

-- =============================================================================
--  I. DASHBOARD
-- -----------------------------------------------------------------------------
--  Four result sets from ONE read-only snapshot, so the numbers on one page
--  always add up:
--    1 KPI row        3 funnel (stage, reached, % of applied, % of previous)
--    2 Kanban counts  4 applications per week, last 12 weeks, zero-filled
--  All rates come from the single fact view v_application_outcomes (through
--  v_conversion_rates), so they match every other page.
-- =============================================================================
CREATE PROCEDURE sp_dashboard_stats(IN p_user_id INT UNSIGNED, IN p_stale_days SMALLINT UNSIGNED)
READS SQL DATA
BEGIN
    DECLARE v_applications   INT DEFAULT 0;
    DECLARE v_response_rate  DECIMAL(5,1);
    DECLARE v_interview_rate DECIMAL(5,1);
    DECLARE v_offer_rate     DECIMAL(5,1);
    DECLARE v_accept_rate    DECIMAL(5,1);
    DECLARE v_avg_days       DECIMAL(6,1);

    -- A brand-new user has no rows in the rate views: the SELECT ... INTO
    -- below then finds nothing, and this handler keeps the defaults instead
    -- of raising a "no data" warning.
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    CALL sp_assert_active_user(p_user_id);
    SET p_stale_days = COALESCE(p_stale_days, 14);

    START TRANSACTION READ ONLY;
        SELECT applications, response_rate_pct, interview_rate_pct, offer_rate_pct, offer_acceptance_pct
          INTO v_applications, v_response_rate, v_interview_rate, v_offer_rate, v_accept_rate
          FROM v_conversion_rates
         WHERE user_id = p_user_id;
        SELECT avg_days_to_response INTO v_avg_days
          FROM v_avg_days_to_response
         WHERE user_id = p_user_id;

        -- 1. KPI row
        SELECT p_user_id                                         AS user_id,
               v_applications                                    AS total_applications,
               (SELECT COUNT(*) FROM v_application_overview
                 WHERE user_id = p_user_id AND status_outcome = 'in_progress') AS active_applications,
               v_response_rate                                   AS response_rate_pct,
               v_interview_rate                                  AS interview_rate_pct,
               v_offer_rate                                      AS offer_rate_pct,
               v_accept_rate                                     AS offer_acceptance_pct,
               v_avg_days                                        AS avg_days_to_response,
               (SELECT COUNT(*) FROM v_upcoming_interviews
                 WHERE user_id = p_user_id AND start_at < NOW() + INTERVAL 7 DAY) AS interviews_next_7_days,
               (SELECT COUNT(*) FROM v_overdue_reminders
                 WHERE user_id = p_user_id)                      AS overdue_reminders,
               (SELECT COUNT(*) FROM v_stale_applications
                 WHERE user_id = p_user_id AND days_inactive >= p_stale_days) AS stale_applications,
               (SELECT COUNT(*) FROM v_offer_comparison
                 WHERE user_id = p_user_id AND offer_state = 'pending') AS pending_offers;

        -- 2. Kanban column counts (every status, including empty ones)
        SELECT status_id, status_code, status_label, color_hex, applications
          FROM v_pipeline_by_status
         WHERE user_id = p_user_id
         ORDER BY sort_order;

        -- 3. Funnel
        SELECT funnel_stage, stage_label, applications_reached, pct_of_applied, pct_of_previous_stage
          FROM v_application_funnel
         WHERE user_id = p_user_id
         ORDER BY funnel_stage;

        -- 4. Applications per week (Monday start), weeks with none shown as 0
        WITH RECURSIVE weeks (n, week_start) AS (
            SELECT 0, CURRENT_DATE - INTERVAL WEEKDAY(CURRENT_DATE) DAY
            UNION ALL
            SELECT n + 1, week_start - INTERVAL 7 DAY FROM weeks WHERE n < 11
        )
        SELECT w.week_start, COUNT(a.application_id) AS applications
          FROM weeks w
          LEFT JOIN applications a
                 ON a.user_id = p_user_id
                AND a.deleted_at IS NULL
                AND a.applied_date >= w.week_start
                AND a.applied_date <  w.week_start + INTERVAL 7 DAY
         GROUP BY w.week_start
         ORDER BY w.week_start;
    COMMIT;
END$$

DELIMITER ;

-- Quick self-check: 36 procedures (2 helpers + 34 public) and 1 function.
SELECT routine_type, COUNT(*) AS routines
  FROM information_schema.routines
 WHERE routine_schema = DATABASE()
 GROUP BY routine_type;
