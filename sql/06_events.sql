-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 8 · events.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run after 01_schema.sql ... 05_routines.sql:
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 06_events.sql
--
--  THREE HOUSEKEEPING JOBS
--    1. sp_job_create_stale_reminders  daily 03:00 UTC (08:00 in Pakistan)
--       "Follow up" reminder for every application with no activity for 14
--       days (reuses v_stale_applications, so the dashboard and the job agree).
--    2. sp_job_expire_postings         daily 00:15 UTC
--       Closes open postings whose expiry date has passed (index Q7).
--    3. sp_job_purge_soft_deleted      weekly, Sunday 02:00 UTC
--       Erases rows soft-deleted more than 30 days ago (the "undo" window).
--    sp_run_housekeeping runs all three and returns one summary row: it is the
--    FALLBACK for hosts where the event scheduler is off (see below).
--    sp_job_list_resume_files (no event) lists the resume paths still in use,
--    so `flask housekeeping` can delete orphan files (added in Deliverable 13).
--
--  DESIGN
--    * Each EVENT only CALLs a procedure. The logic is therefore testable by
--      hand (CALL ...), reusable by the fallback, and visible in one place.
--    * Every job is IDEMPOTENT: running it twice, or late, gives the same end
--      state. A missed night is simply caught up by the next run.
--    * Every job takes a named lock (GET_LOCK) for its run, so the event and a
--      fallback run, or two app servers, can never work on the same rows at
--      once. The lock name includes DATABASE(), because on a shared managed
--      server lock names are global.
--    * Big updates and deletes run in BATCHES with a COMMIT after each batch,
--      so a 1M-row table is never locked by one long transaction and the
--      replica (managed hosts replicate) receives small transactions.
--
--  TIME ZONE: an event's schedule is stored in the session time zone at the
--  moment it is created. This script sets UTC first, so the schedule and every
--  NOW() inside the jobs are UTC, like all DATETIME data in the schema.
--
--  MANAGED HOSTS
--    * Creating events needs only the EVENT privilege on the database, which the
--      owner account has. No DEFINER clause: the definer is the account running
--      this file, and the events run with its rights. (If that account is ever
--      dropped, the events stop: re-run this file as the new owner.)
--    * Turning the scheduler ON needs SYSTEM_VARIABLES_ADMIN or SUPER, which a
--      managed-host user does NOT have (tested: error 1227). Most hosts run with
--      event_scheduler = ON (the MySQL 8 default). The last statement of this
--      file reports the setting. If it is OFF, use the fallback:
--          CALL sp_run_housekeeping();
--      from cron, Windows Task Scheduler, a scheduled GitHub Actions workflow,
--      or the "flask housekeeping" command (Deliverables 15 and 17).
-- =============================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';

DROP EVENT IF EXISTS ev_expire_postings;
DROP EVENT IF EXISTS ev_stale_application_reminders;
DROP EVENT IF EXISTS ev_purge_soft_deleted;
DROP PROCEDURE IF EXISTS sp_job_expire_postings;
DROP PROCEDURE IF EXISTS sp_job_create_stale_reminders;
DROP PROCEDURE IF EXISTS sp_job_purge_soft_deleted;
DROP PROCEDURE IF EXISTS sp_run_housekeeping;
DROP PROCEDURE IF EXISTS sp_job_list_resume_files;

DELIMITER $$

-- =============================================================================
--  JOB 1. Close expired postings
-- -----------------------------------------------------------------------------
--  Uses ix_job_postings_open_expiry (closed_at, expiry_date): an equality on
--  "open" plus a short range of just-expired rows (Deliverable 4, Q7). The
--  ORDER BY follows that index, which also makes each LIMIT batch
--  deterministic (safe for any binlog format).
--  OUT p_closed: number of postings closed. Returns -1 if another run holds the lock.
-- =============================================================================
CREATE PROCEDURE sp_job_expire_postings(OUT p_closed INT)
MODIFIES SQL DATA
job: BEGIN
    DECLARE v_batch     INT;
    DECLARE v_lock_name VARCHAR(64) DEFAULT CONCAT(DATABASE(), '.job_expire_postings');
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DO RELEASE_LOCK(v_lock_name);
        RESIGNAL;
    END;

    SET p_closed = 0;
    IF GET_LOCK(v_lock_name, 0) <> 1 THEN      -- another run is busy: skip, do not wait
        SET p_closed = -1;
        LEAVE job;
    END IF;

    REPEAT
        START TRANSACTION;
            UPDATE job_postings
               SET closed_at = NOW()
             WHERE closed_at IS NULL
               AND expiry_date < CURRENT_DATE
             ORDER BY closed_at, expiry_date, job_id
             LIMIT 5000;
            SET v_batch = ROW_COUNT();
        COMMIT;
        SET p_closed = p_closed + v_batch;
    UNTIL v_batch < 5000 END REPEAT;

    DO RELEASE_LOCK(v_lock_name);
END$$

-- =============================================================================
--  JOB 2. Follow-up reminders for stale applications
-- -----------------------------------------------------------------------------
--  A stale application (v_stale_applications, Deliverable 5) is still in
--  progress, has had no activity for p_days, and has no future interview.
--  Rules on top of that:
--    * only for active accounts;
--    * not for "No response" (ghosted): the user has already marked it as
--      silent, so nagging every two weeks would only annoy;
--    * not when the application already has an open reminder, so the job never
--      stacks duplicates. Completing the reminder counts as activity (see
--      last_activity_at), so the next one comes p_days later at the earliest.
--  One INSERT ... SELECT for all users: set-based, not a cursor loop.
--  OUT p_created: reminders created. -1 if another run holds the lock.
-- =============================================================================
CREATE PROCEDURE sp_job_create_stale_reminders(IN p_days SMALLINT UNSIGNED, OUT p_created INT)
MODIFIES SQL DATA
job: BEGIN
    DECLARE v_lock_name VARCHAR(64) DEFAULT CONCAT(DATABASE(), '.job_stale_reminders');
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DO RELEASE_LOCK(v_lock_name);
        RESIGNAL;
    END;

    SET p_created = 0;
    IF p_days IS NULL OR p_days < 1 THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The stale threshold must be at least 1 day.';
    END IF;
    IF GET_LOCK(v_lock_name, 0) <> 1 THEN
        SET p_created = -1;
        LEAVE job;
    END IF;

    SET @app_user_id = NULL;                    -- audit actor: the system
    START TRANSACTION;
        INSERT INTO reminders (user_id, application_id, reminder_type, title, due_at, created_by)
        SELECT s.user_id,
               s.application_id,
               'follow_up',
               LEFT(CONCAT('No activity for ', s.days_inactive, ' days: follow up with ',
                           s.company_name), 150),
               NOW(),
               'system'
          FROM v_stale_applications s
          JOIN users u ON u.user_id = s.user_id
         WHERE s.days_inactive >= p_days
           AND s.status_code <> 'ghosted'
           AND u.is_active = TRUE
           AND u.deleted_at IS NULL
           AND NOT EXISTS (SELECT 1 FROM reminders r
                            WHERE r.application_id = s.application_id
                              AND r.completed_at IS NULL);
        SET p_created = ROW_COUNT();
    COMMIT;

    DO RELEASE_LOCK(v_lock_name);
END$$

-- =============================================================================
--  JOB 3. Purge soft-deleted rows after the grace period
-- -----------------------------------------------------------------------------
--  Soft delete gives the user an "undo" window (sp_restore_application). After
--  p_days the rows are erased for good:
--    * users         : the account and, by FK cascade, all its private rows
--                      (the right to be forgotten). Audited by trg_users_ad.
--    * applications  : with their history, interviews, offer and reminders by
--                      cascade. Audited by trg_applications_ad.
--    * contacts and resumes: only when NOTHING live still points at them.
--      A deleted resume that was sent with an application is part of that
--      application's history ("success by resume" needs it), so it is kept
--      (hidden in the GUI) until the application itself is purged.
--  The minimum grace period is 7 days, so a typo cannot erase recent data.
--  Resume FILES are not touched here (a database job cannot delete files):
--  the Flask housekeeping command removes files no resume row points to.
--  Batches of 1,000 rows, one COMMIT each.
--  Returns -1 in p_users if another run holds the lock.
-- =============================================================================
CREATE PROCEDURE sp_job_purge_soft_deleted(IN  p_days         SMALLINT UNSIGNED,
                                           OUT p_users        INT,
                                           OUT p_applications INT,
                                           OUT p_contacts     INT,
                                           OUT p_resumes      INT)
MODIFIES SQL DATA
job: BEGIN
    DECLARE v_batch     INT;
    DECLARE v_cutoff    DATETIME;
    DECLARE v_lock_name VARCHAR(64) DEFAULT CONCAT(DATABASE(), '.job_purge');
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DO RELEASE_LOCK(v_lock_name);
        RESIGNAL;
    END;

    SET p_users = 0, p_applications = 0, p_contacts = 0, p_resumes = 0;
    IF p_days IS NULL OR p_days < 7 THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5023,
            MESSAGE_TEXT = 'The purge grace period must be at least 7 days.';
    END IF;
    IF GET_LOCK(v_lock_name, 0) <> 1 THEN
        SET p_users = -1;
        LEAVE job;
    END IF;

    SET v_cutoff = NOW() - INTERVAL p_days DAY;
    SET @app_user_id = NULL;

    -- 1. Accounts first: their cascade removes most of the other candidates.
    REPEAT
        START TRANSACTION;
            DELETE FROM users
             WHERE deleted_at < v_cutoff
             ORDER BY user_id
             LIMIT 1000;
            SET v_batch = ROW_COUNT();
        COMMIT;
        SET p_users = p_users + v_batch;
    UNTIL v_batch < 1000 END REPEAT;

    -- 2. Applications.
    REPEAT
        START TRANSACTION;
            DELETE FROM applications
             WHERE deleted_at < v_cutoff
             ORDER BY application_id
             LIMIT 1000;
            SET v_batch = ROW_COUNT();
        COMMIT;
        SET p_applications = p_applications + v_batch;
    UNTIL v_batch < 1000 END REPEAT;

    -- 3. Contacts nothing live refers to any more.
    REPEAT
        START TRANSACTION;
            DELETE FROM contacts
             WHERE deleted_at < v_cutoff
               AND NOT EXISTS (SELECT 1 FROM applications a
                                WHERE a.referral_contact_id = contacts.contact_id)
               AND NOT EXISTS (SELECT 1 FROM interview_contacts ic
                                WHERE ic.contact_id = contacts.contact_id)
             ORDER BY contact_id
             LIMIT 1000;
            SET v_batch = ROW_COUNT();
        COMMIT;
        SET p_contacts = p_contacts + v_batch;
    UNTIL v_batch < 1000 END REPEAT;

    -- 4. Resumes nothing refers to any more.
    REPEAT
        START TRANSACTION;
            DELETE FROM resumes
             WHERE deleted_at < v_cutoff
               AND NOT EXISTS (SELECT 1 FROM applications a
                                WHERE a.resume_id = resumes.resume_id)
             ORDER BY resume_id
             LIMIT 1000;
            SET v_batch = ROW_COUNT();
        COMMIT;
        SET p_resumes = p_resumes + v_batch;
    UNTIL v_batch < 1000 END REPEAT;

    DO RELEASE_LOCK(v_lock_name);
END$$

-- =============================================================================
--  FALLBACK / MANUAL RUN: all three jobs, with the default settings, and one
--  summary row. Safe to run at any time and as often as wanted (idempotent,
--  locked). Order: expire first, so stale reminders are computed on fresh data.
-- =============================================================================
CREATE PROCEDURE sp_run_housekeeping()
MODIFIES SQL DATA
BEGIN
    DECLARE v_closed       INT;
    DECLARE v_reminders    INT;
    DECLARE v_users        INT;
    DECLARE v_applications INT;
    DECLARE v_contacts     INT;
    DECLARE v_resumes      INT;
    DECLARE v_started      DATETIME(3) DEFAULT NOW(3);

    CALL sp_job_expire_postings(v_closed);
    CALL sp_job_create_stale_reminders(14, v_reminders);
    CALL sp_job_purge_soft_deleted(30, v_users, v_applications, v_contacts, v_resumes);

    SELECT v_started                                    AS started_at_utc,
           TIMESTAMPDIFF(MICROSECOND, v_started, NOW(3)) / 1000 AS duration_ms,
           v_closed                                     AS postings_closed,
           v_reminders                                  AS stale_reminders_created,
           v_users                                      AS users_purged,
           v_applications                               AS applications_purged,
           v_contacts                                   AS contacts_purged,
           v_resumes                                    AS resumes_purged;
END$$

-- =============================================================================
--  sp_job_list_resume_files  (added in Deliverable 13, the GUI API contract)
--  The purge above deletes resume ROWS, but the files live on the Flask
--  server's disk. `flask housekeeping` (Deliverable 15) runs as jt_jobs, which
--  has no SELECT on any table, so it calls this to get every path that is
--  still referenced (soft-deleted resumes included: they are kept while an
--  application still points at them). Any file under uploads/ that is NOT in
--  this list and is older than one day is deleted by Flask. The one-day guard
--  covers a file saved a moment before its sp_add_resume call commits.
--  Returns only paths (uploads/<user_id>/<random>.pdf): no names, no e-mails.
-- =============================================================================
CREATE PROCEDURE sp_job_list_resume_files()
READS SQL DATA
BEGIN
    SELECT file_path FROM resumes ORDER BY file_path;
END$$

DELIMITER ;

-- =============================================================================
--  EVENTS (schedule in UTC, see the header)
--  ON COMPLETION PRESERVE keeps the definition after each run; the first run
--  is tomorrow, so installing the script never triggers a job by surprise.
--  The OUT values go into user variables of the event's own session and are
--  simply discarded.
-- =============================================================================
CREATE EVENT ev_expire_postings
    ON SCHEDULE EVERY 1 DAY
    STARTS TIMESTAMP(CURRENT_DATE + INTERVAL 1 DAY, '00:15:00')
    ON COMPLETION PRESERVE
    ENABLE
    COMMENT 'Close open postings past their expiry date (sp_job_expire_postings)'
    DO CALL sp_job_expire_postings(@ev_postings_closed);

CREATE EVENT ev_stale_application_reminders
    ON SCHEDULE EVERY 1 DAY
    STARTS TIMESTAMP(CURRENT_DATE + INTERVAL 1 DAY, '03:00:00')
    ON COMPLETION PRESERVE
    ENABLE
    COMMENT 'Follow-up reminders for applications idle 14+ days (sp_job_create_stale_reminders)'
    DO CALL sp_job_create_stale_reminders(14, @ev_reminders_created);

-- Next Sunday 02:00 UTC (WEEKDAY: Monday = 0 ... Sunday = 6).
CREATE EVENT ev_purge_soft_deleted
    ON SCHEDULE EVERY 1 WEEK
    STARTS TIMESTAMP(CURRENT_DATE + INTERVAL (6 - WEEKDAY(CURRENT_DATE)) DAY
                     + INTERVAL IF(WEEKDAY(CURRENT_DATE) = 6, 7, 0) DAY, '02:00:00')
    ON COMPLETION PRESERVE
    ENABLE
    COMMENT 'Erase rows soft-deleted more than 30 days ago (sp_job_purge_soft_deleted)'
    DO CALL sp_job_purge_soft_deleted(30, @ev_u, @ev_a, @ev_c, @ev_r);

SET time_zone = DEFAULT;

-- =============================================================================
--  STATUS REPORT: is the scheduler running on this host?
-- =============================================================================
SELECT @@GLOBAL.event_scheduler AS event_scheduler,
       IF(@@GLOBAL.event_scheduler = 'ON',
          'OK: the events below will run on schedule.',
          'Scheduler is OFF on this host: schedule CALL sp_run_housekeeping() instead (see 08_events_notes.md).')
           AS what_to_do;

SELECT event_name, status, interval_value, interval_field, starts, time_zone, event_comment
  FROM information_schema.events
 WHERE event_schema = DATABASE()
 ORDER BY event_name;
