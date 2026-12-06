-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 6 · triggers.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run after 01_schema.sql, 02_indexes.sql and 03_views.sql:
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 04_triggers.sql
--
--  MANAGED HOSTS, READ FIRST
--    With binary logging on (every managed host) and no SUPER privilege, MySQL
--    refuses CREATE TRIGGER with error 1419 unless the server variable
--    log_bin_trust_function_creators is ON. The owner account cannot set it
--    with SET GLOBAL; it is a provider setting (Aiven: service "Advanced
--    configuration"; RDS: parameter group; Railway gives a root account, so
--    nothing to do). Turn it on ONCE before running this file. The same
--    setting is needed for the stored FUNCTIONS in 05_routines.sql.
--    No DEFINER clause is written, so the definer is the user running this file.
--
--  WHAT THE TRIGGERS DO (30 triggers on 9 tables)
--    1. STATUS HISTORY. applications.status_id is the single source of truth.
--       Every change writes one application_status_history row automatically;
--       nobody (not even the GUI) writes history by hand.
--    2. STATE MACHINE. A status change is checked against status_transitions
--       BEFORE it happens, and refused with a readable message, for example
--       "Cannot move an application from Rejected to Interviewing".
--    3. BUSINESS RULES the schema could not express (MySQL error 3823 forbids a
--       CHECK on a column with a cascading FK, and a CHECK cannot read another
--       table or call CURDATE()): ownership across users, "an offer needs the
--       Offer stage", the reminders exclusive arc, external_ref needs a platform.
--    4. AUTOMATION. Closing an application cancels its upcoming interviews and
--       completes its open reminders; a finished interview completes its
--       reminders; applied_date defaults to today.
--    5. AUDIT. INSERT / UPDATE / DELETE on users, applications, interviews and
--       offers are written to audit_log as JSON, together with the app user and
--       the database account. audit_log and the history table are append-only.
--
--  ERRORS FOR THE GUI
--    Every rule raises SQLSTATE '45000' with its own MYSQL_ERRNO 5001-5020 and a
--    short message that can be shown to the user as it is. Flask maps
--    err.errno to a flash category (table in 06_triggers_notes.md).
--
--  SESSION VARIABLES (set by the stored procedures of Deliverable 7)
--    @app_user_id         the logged-in user, stored as audit_log.actor_user_id.
--                         NULL means "not through the app" (admin, event, import).
--    @status_change_note  optional note saved on the next history row.
--    @status_change_at    optional time for the next history row, for importing
--                         past data (default NOW()). Must not be in the future
--                         or before the previous history row.
--    The two @status_change_* variables are CONSUMED: the trigger sets them back
--    to NULL after one use, so a value can never leak into a later statement on
--    a pooled connection. Change status ONE ROW PER STATEMENT when using them.
--
--  CASCADES: MySQL does not fire triggers for rows changed by an FK cascade.
--  That is relied on deliberately: deleting a user or an application removes
--  its history rows by cascade although the history table blocks DELETE, and
--  the parent's own DELETE trigger writes the audit row.
--
--  NAMING: trg_<table>_<timing><event>, with bi = BEFORE INSERT, au = AFTER
--  UPDATE and so on. One trigger per table, timing and event, so the order of
--  checks is the order of the code, not of FOLLOWS/PRECEDES clauses.
-- =============================================================================

SET NAMES utf8mb4;

-- Re-runnable: dropping a trigger that does not exist is only a note.
DROP TRIGGER IF EXISTS trg_job_postings_bi;
DROP TRIGGER IF EXISTS trg_job_postings_bu;
DROP TRIGGER IF EXISTS trg_applications_bi;
DROP TRIGGER IF EXISTS trg_applications_ai;
DROP TRIGGER IF EXISTS trg_applications_bu;
DROP TRIGGER IF EXISTS trg_applications_au;
DROP TRIGGER IF EXISTS trg_applications_ad;
DROP TRIGGER IF EXISTS trg_status_history_bi;
DROP TRIGGER IF EXISTS trg_status_history_bu;
DROP TRIGGER IF EXISTS trg_status_history_bd;
DROP TRIGGER IF EXISTS trg_interviews_bi;
DROP TRIGGER IF EXISTS trg_interviews_ai;
DROP TRIGGER IF EXISTS trg_interviews_bu;
DROP TRIGGER IF EXISTS trg_interviews_au;
DROP TRIGGER IF EXISTS trg_interviews_ad;
DROP TRIGGER IF EXISTS trg_interview_contacts_bi;
DROP TRIGGER IF EXISTS trg_interview_contacts_bu;
DROP TRIGGER IF EXISTS trg_offers_bi;
DROP TRIGGER IF EXISTS trg_offers_ai;
DROP TRIGGER IF EXISTS trg_offers_bu;
DROP TRIGGER IF EXISTS trg_offers_au;
DROP TRIGGER IF EXISTS trg_offers_bd;
DROP TRIGGER IF EXISTS trg_offers_ad;
DROP TRIGGER IF EXISTS trg_reminders_bi;
DROP TRIGGER IF EXISTS trg_reminders_bu;
DROP TRIGGER IF EXISTS trg_users_ai;
DROP TRIGGER IF EXISTS trg_users_au;
DROP TRIGGER IF EXISTS trg_users_ad;
DROP TRIGGER IF EXISTS trg_audit_log_bu;
DROP TRIGGER IF EXISTS trg_audit_log_bd;

DELIMITER $$

-- =============================================================================
--  1. JOB POSTINGS: external_ref needs a platform                     (5015)
-- -----------------------------------------------------------------------------
--  An external id such as "X123" only means something on the site it came from,
--  and UNIQUE (platform_id, external_ref) cannot stop duplicates when
--  platform_id is NULL (NULLs never collide). A CHECK is impossible because
--  platform_id has ON DELETE SET NULL (error 3823).
--  No audit trigger here on purpose: the 1M-row import would write 1M audit rows.
-- =============================================================================
CREATE TRIGGER trg_job_postings_bi
BEFORE INSERT ON job_postings
FOR EACH ROW
BEGIN
    IF NEW.external_ref IS NOT NULL AND NEW.platform_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5015,
            MESSAGE_TEXT = 'A posting with an external reference must name its platform.';
    END IF;
END$$

CREATE TRIGGER trg_job_postings_bu
BEFORE UPDATE ON job_postings
FOR EACH ROW
BEGIN
    IF NEW.external_ref IS NOT NULL AND NEW.platform_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5015,
            MESSAGE_TEXT = 'A posting with an external reference must name its platform.';
    END IF;
END$$

-- =============================================================================
--  2. APPLICATIONS
-- =============================================================================

-- -----------------------------------------------------------------------------
--  BEFORE INSERT: defaults and every rule a new application must meet.
-- -----------------------------------------------------------------------------
CREATE TRIGGER trg_applications_bi
BEFORE INSERT ON applications
FOR EACH ROW
BEGIN
    -- Defaults. The column DEFAULTs cover an omitted column; these lines also
    -- cover an explicit NULL from a form (MySQL checks NOT NULL after BEFORE
    -- triggers, so the trigger can still fill the value in).
    IF NEW.applied_date IS NULL THEN
        SET NEW.applied_date = CURRENT_DATE;
    END IF;
    IF NEW.status_id IS NULL THEN
        SET NEW.status_id = 1;
    END IF;

    -- Every application starts at "Applied"; later stages are reached through
    -- status changes, so the history always starts at the beginning and the
    -- funnel can trust it.
    IF NEW.status_id <> (SELECT status_id FROM application_statuses WHERE code = 'applied') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5002,
            MESSAGE_TEXT = 'A new application must start with the status Applied.';
    END IF;

    -- Not in the future. NOW() is UTC; a user east of UTC can already be on
    -- "tomorrow", so one day of tolerance is allowed.
    IF NEW.applied_date > CURRENT_DATE + INTERVAL 1 DAY THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5003,
            MESSAGE_TEXT = 'The applied date cannot be in the future.';
    END IF;

    -- The account must be live.
    IF EXISTS (SELECT 1 FROM users
                WHERE user_id = NEW.user_id
                  AND (deleted_at IS NOT NULL OR is_active = FALSE)) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5019,
            MESSAGE_TEXT = 'This account is deactivated and cannot add applications.';
    END IF;

    -- The posting must have been open on the applied date. Logging an
    -- application made last week to a posting that closed yesterday is fine.
    IF EXISTS (SELECT 1 FROM job_postings
                WHERE job_id = NEW.job_id
                  AND closed_at IS NOT NULL
                  AND DATE(closed_at) < NEW.applied_date) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5007,
            MESSAGE_TEXT = 'This job posting was already closed on the applied date.';
    END IF;

    -- Ownership: the resume and the referral contact must be the same user's
    -- own, live rows. A foreign key only proves the row exists.
    IF NEW.resume_id IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM resumes
            WHERE resume_id = NEW.resume_id
              AND user_id = NEW.user_id
              AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5004,
            MESSAGE_TEXT = 'The chosen resume does not belong to this user.';
    END IF;
    IF NEW.referral_contact_id IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM contacts
            WHERE contact_id = NEW.referral_contact_id
              AND user_id = NEW.user_id
              AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5005,
            MESSAGE_TEXT = 'The referral contact does not belong to this user.';
    END IF;

    -- Optional back-dated time for the first history row (imports).
    IF @status_change_at IS NOT NULL
       AND (CAST(@status_change_at AS DATETIME) IS NULL
            OR CAST(@status_change_at AS DATETIME) > NOW()
            OR CAST(@status_change_at AS DATETIME) < TIMESTAMP(NEW.applied_date)) THEN
        SET @status_change_at = NULL;   -- consumed even on failure
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5020,
            MESSAGE_TEXT = 'The status change time must be between the applied date and now.';
    END IF;
END$$

-- -----------------------------------------------------------------------------
--  AFTER INSERT: the first history row (NULL -> Applied) and the audit row.
-- -----------------------------------------------------------------------------
CREATE TRIGGER trg_applications_ai
AFTER INSERT ON applications
FOR EACH ROW
BEGIN
    -- A back-dated application gets a back-dated first row (midnight of the
    -- applied date), so "days to response" is right for logged past
    -- applications too.
    INSERT INTO application_status_history
           (application_id, from_status_id, to_status_id, changed_at, change_note)
    VALUES (NEW.application_id, NULL, NEW.status_id,
            COALESCE(CAST(@status_change_at AS DATETIME),
                     IF(NEW.applied_date < CURRENT_DATE, TIMESTAMP(NEW.applied_date), NOW())),
            @status_change_note);
    SET @status_change_at = NULL, @status_change_note = NULL;

    -- notes and cover_letter are deliberately not audited: they are long
    -- private free text, and the audit log is about who changed what state.
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('applications', NEW.application_id, 'INSERT', @app_user_id, USER(), NULL,
            JSON_OBJECT('user_id', NEW.user_id, 'job_id', NEW.job_id,
                        'status_id', NEW.status_id, 'resume_id', NEW.resume_id,
                        'channel_id', NEW.channel_id, 'referral_contact_id', NEW.referral_contact_id,
                        'applied_date', NEW.applied_date, 'priority', NEW.priority,
                        'deleted_at', NEW.deleted_at));
END$$

-- -----------------------------------------------------------------------------
--  BEFORE UPDATE: the state machine and the ownership rules.
-- -----------------------------------------------------------------------------
CREATE TRIGGER trg_applications_bu
BEFORE UPDATE ON applications
FOR EACH ROW
BEGIN
    DECLARE v_msg       VARCHAR(128);
    DECLARE v_new_code  VARCHAR(20);
    DECLARE v_last_at   DATETIME;

    -- An application never moves to another user or another job. A "move"
    -- would silently rewrite the meaning of its history and interviews.
    IF NEW.user_id <> OLD.user_id OR NEW.job_id <> OLD.job_id THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5006,
            MESSAGE_TEXT = 'The user and the job of an application cannot be changed.';
    END IF;

    IF NEW.status_id <> OLD.status_id THEN
        -- A deleted application is frozen until it is restored.
        IF NEW.deleted_at IS NOT NULL THEN
            SET @status_change_at = NULL, @status_change_note = NULL;
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5017,
                MESSAGE_TEXT = 'A deleted application cannot change status. Restore it first.';
        END IF;

        -- The state machine. The message uses the labels the user sees.
        IF NOT EXISTS (SELECT 1 FROM status_transitions
                        WHERE from_status_id = OLD.status_id
                          AND to_status_id   = NEW.status_id) THEN
            SELECT CONCAT('Cannot move an application from ', f.label, ' to ', t.label, '.')
              INTO v_msg
              FROM application_statuses f
              JOIN application_statuses t ON t.status_id = NEW.status_id
             WHERE f.status_id = OLD.status_id;
            SET @status_change_at = NULL, @status_change_note = NULL;
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5001,
                MESSAGE_TEXT = v_msg;
        END IF;

        -- Accepting or declining needs the offer that is being accepted.
        SET v_new_code = (SELECT code FROM application_statuses WHERE status_id = NEW.status_id);
        IF v_new_code IN ('accepted', 'declined')
           AND NOT EXISTS (SELECT 1 FROM offers WHERE application_id = NEW.application_id) THEN
            SET @status_change_at = NULL, @status_change_note = NULL;
            SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5008,
                MESSAGE_TEXT = 'Record the offer details before accepting or declining it.';
        END IF;

        -- Optional back-dated change time: not in the future, and not before
        -- the previous history row, so the timeline stays in order.
        IF @status_change_at IS NOT NULL THEN
            SET v_last_at = (SELECT MAX(changed_at) FROM application_status_history
                              WHERE application_id = NEW.application_id);
            IF CAST(@status_change_at AS DATETIME) IS NULL
               OR CAST(@status_change_at AS DATETIME) > NOW()
               OR CAST(@status_change_at AS DATETIME) < v_last_at THEN
                SET @status_change_at = NULL, @status_change_note = NULL;
                SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5020,
                    MESSAGE_TEXT = 'The status change time must be after the previous change and not in the future.';
            END IF;
        END IF;
    END IF;

    -- Ownership is checked again only when the reference changes, so an
    -- unrelated edit (priority, notes) never fails because of an old row.
    IF NEW.resume_id IS NOT NULL AND NOT (NEW.resume_id <=> OLD.resume_id) AND NOT EXISTS (
           SELECT 1 FROM resumes
            WHERE resume_id = NEW.resume_id
              AND user_id = NEW.user_id
              AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5004,
            MESSAGE_TEXT = 'The chosen resume does not belong to this user.';
    END IF;
    IF NEW.referral_contact_id IS NOT NULL
       AND NOT (NEW.referral_contact_id <=> OLD.referral_contact_id) AND NOT EXISTS (
           SELECT 1 FROM contacts
            WHERE contact_id = NEW.referral_contact_id
              AND user_id = NEW.user_id
              AND deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5005,
            MESSAGE_TEXT = 'The referral contact does not belong to this user.';
    END IF;

    IF NEW.applied_date <> OLD.applied_date AND NEW.applied_date > CURRENT_DATE + INTERVAL 1 DAY THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5003,
            MESSAGE_TEXT = 'The applied date cannot be in the future.';
    END IF;
END$$

-- -----------------------------------------------------------------------------
--  AFTER UPDATE: history, automation and audit.
-- -----------------------------------------------------------------------------
CREATE TRIGGER trg_applications_au
AFTER UPDATE ON applications
FOR EACH ROW
BEGIN
    DECLARE v_outcome VARCHAR(20);

    IF NEW.status_id <> OLD.status_id THEN
        -- 1. History. The composite FK (from, to) -> status_transitions is a
        --    second, independent guard behind the check in the BEFORE trigger.
        INSERT INTO application_status_history
               (application_id, from_status_id, to_status_id, changed_at, change_note)
        VALUES (NEW.application_id, OLD.status_id, NEW.status_id,
                COALESCE(CAST(@status_change_at AS DATETIME), NOW()), @status_change_note);
        SET @status_change_at = NULL, @status_change_note = NULL;

        -- 2. Closing an application (rejected, withdrawn, declined, accepted)
        --    cancels its upcoming interviews and completes its open reminders,
        --    so the calendar and the reminder list never show dead work.
        SET v_outcome = (SELECT outcome FROM application_statuses WHERE status_id = NEW.status_id);
        IF v_outcome IN ('closed', 'success') THEN
            UPDATE interviews
               SET outcome = 'cancelled'
             WHERE application_id = NEW.application_id
               AND outcome = 'pending'
               AND scheduled_at > NOW();
            UPDATE reminders
               SET completed_at = NOW()
             WHERE completed_at IS NULL
               AND (application_id = NEW.application_id
                    OR interview_id IN (SELECT i.interview_id FROM interviews i
                                         WHERE i.application_id = NEW.application_id));
        END IF;
    END IF;

    -- 3. Soft-deleting an application completes its open reminders as well.
    IF OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL THEN
        UPDATE reminders
           SET completed_at = NOW()
         WHERE completed_at IS NULL
           AND (application_id = NEW.application_id
                OR interview_id IN (SELECT i.interview_id FROM interviews i
                                     WHERE i.application_id = NEW.application_id));
    END IF;

    -- 4. Audit, only when an audited column really changed. Editing notes or
    --    the cover letter is frequent and private, so it is not logged.
    IF NOT (NEW.status_id           <=> OLD.status_id)
       OR NOT (NEW.resume_id           <=> OLD.resume_id)
       OR NOT (NEW.channel_id          <=> OLD.channel_id)
       OR NOT (NEW.referral_contact_id <=> OLD.referral_contact_id)
       OR NOT (NEW.applied_date        <=> OLD.applied_date)
       OR NOT (NEW.priority            <=> OLD.priority)
       OR NOT (NEW.deleted_at          <=> OLD.deleted_at) THEN
        INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
        VALUES ('applications', NEW.application_id, 'UPDATE', @app_user_id, USER(),
                JSON_OBJECT('status_id', OLD.status_id, 'resume_id', OLD.resume_id,
                            'channel_id', OLD.channel_id, 'referral_contact_id', OLD.referral_contact_id,
                            'applied_date', OLD.applied_date, 'priority', OLD.priority,
                            'deleted_at', OLD.deleted_at),
                JSON_OBJECT('status_id', NEW.status_id, 'resume_id', NEW.resume_id,
                            'channel_id', NEW.channel_id, 'referral_contact_id', NEW.referral_contact_id,
                            'applied_date', NEW.applied_date, 'priority', NEW.priority,
                            'deleted_at', NEW.deleted_at));
    END IF;
END$$

-- -----------------------------------------------------------------------------
--  AFTER DELETE: audit the hard delete (normally done by the purge event).
--  Its history, interviews, offer and reminders go by cascade.
-- -----------------------------------------------------------------------------
CREATE TRIGGER trg_applications_ad
AFTER DELETE ON applications
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('applications', OLD.application_id, 'DELETE', @app_user_id, USER(),
            JSON_OBJECT('user_id', OLD.user_id, 'job_id', OLD.job_id,
                        'status_id', OLD.status_id, 'applied_date', OLD.applied_date,
                        'deleted_at', OLD.deleted_at),
            NULL);
END$$

-- =============================================================================
--  3. APPLICATION STATUS HISTORY: append-only, and only ever consistent
-- -----------------------------------------------------------------------------
--  A new history row is accepted only if it describes the move INTO the
--  application's current status FROM the status of the latest history row.
--  The triggers above always write exactly such a row. A hand-written row
--  cannot pass: once the history matches the live status, the only row that
--  would "fit" is a move from a status to itself, which status_transitions
--  forbids. So a duplicate or invented history is impossible even for an
--  account with INSERT rights, and no bypass flag exists to be abused.
-- =============================================================================
CREATE TRIGGER trg_status_history_bi
BEFORE INSERT ON application_status_history
FOR EACH ROW
BEGIN
    DECLARE v_current_status TINYINT UNSIGNED;
    DECLARE v_last_status    TINYINT UNSIGNED;
    DECLARE v_last_at        DATETIME;

    SET v_current_status = (SELECT status_id FROM applications
                             WHERE application_id = NEW.application_id);
    SELECT h.to_status_id, h.changed_at
      INTO v_last_status, v_last_at
      FROM (SELECT NULL AS d) AS one_row          -- always one row, so no "no data" warning
      LEFT JOIN (SELECT to_status_id, changed_at
                   FROM application_status_history
                  WHERE application_id = NEW.application_id
                  ORDER BY changed_at DESC, history_id DESC
                  LIMIT 1) AS h ON TRUE;

    IF v_current_status IS NULL
       OR NEW.to_status_id <> v_current_status
       OR NOT (NEW.from_status_id <=> v_last_status) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5009,
            MESSAGE_TEXT = 'Status history is written automatically. Change the application status instead.';
    END IF;
    IF NEW.changed_at > NOW() OR NEW.changed_at < v_last_at THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5020,
            MESSAGE_TEXT = 'The status change time must be after the previous change and not in the future.';
    END IF;
END$$

CREATE TRIGGER trg_status_history_bu
BEFORE UPDATE ON application_status_history
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5009,
        MESSAGE_TEXT = 'Status history is append-only and cannot be edited.';
END$$

CREATE TRIGGER trg_status_history_bd
BEFORE DELETE ON application_status_history
FOR EACH ROW
BEGIN
    -- Deleting the application removes its history by FK cascade, which does
    -- not fire this trigger. Only a direct DELETE is refused.
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5009,
        MESSAGE_TEXT = 'Status history is append-only and cannot be deleted.';
END$$

-- =============================================================================
--  4. INTERVIEWS
-- =============================================================================
CREATE TRIGGER trg_interviews_bi
BEFORE INSERT ON interviews
FOR EACH ROW
BEGIN
    DECLARE v_outcome VARCHAR(20);
    DECLARE v_deleted DATETIME;

    SELECT s.outcome, a.deleted_at
      INTO v_outcome, v_deleted
      FROM (SELECT NULL AS d) AS one_row
      LEFT JOIN applications a ON a.application_id = NEW.application_id
      LEFT JOIN application_statuses s ON s.status_id = a.status_id;

    -- v_outcome is NULL when the application does not exist: the FK reports that.
    IF v_deleted IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5017,
            MESSAGE_TEXT = 'This application is deleted. Restore it first.';
    END IF;
    IF v_outcome IN ('closed', 'success') THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5010,
            MESSAGE_TEXT = 'Interviews cannot be added to a closed application.';
    END IF;
END$$

CREATE TRIGGER trg_interviews_ai
AFTER INSERT ON interviews
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('interviews', NEW.interview_id, 'INSERT', @app_user_id, USER(), NULL,
            JSON_OBJECT('application_id', NEW.application_id, 'round_no', NEW.round_no,
                        'interview_type_id', NEW.interview_type_id, 'mode', NEW.mode,
                        'scheduled_at', NEW.scheduled_at, 'duration_minutes', NEW.duration_minutes,
                        'outcome', NEW.outcome));
END$$

CREATE TRIGGER trg_interviews_bu
BEFORE UPDATE ON interviews
FOR EACH ROW
BEGIN
    IF NEW.application_id <> OLD.application_id THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5006,
            MESSAGE_TEXT = 'An interview cannot be moved to another application.';
    END IF;
END$$

CREATE TRIGGER trg_interviews_au
AFTER UPDATE ON interviews
FOR EACH ROW
BEGIN
    -- Once an interview has a result (passed, failed, cancelled, no-show), its
    -- preparation reminders are no longer useful.
    IF OLD.outcome = 'pending' AND NEW.outcome <> 'pending' THEN
        UPDATE reminders
           SET completed_at = NOW()
         WHERE interview_id = NEW.interview_id
           AND completed_at IS NULL;
    END IF;

    -- Feedback and the meeting link are free text and are not audited.
    IF NOT (NEW.round_no          <=> OLD.round_no)
       OR NOT (NEW.interview_type_id <=> OLD.interview_type_id)
       OR NOT (NEW.mode              <=> OLD.mode)
       OR NOT (NEW.scheduled_at      <=> OLD.scheduled_at)
       OR NOT (NEW.duration_minutes  <=> OLD.duration_minutes)
       OR NOT (NEW.outcome           <=> OLD.outcome) THEN
        INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
        VALUES ('interviews', NEW.interview_id, 'UPDATE', @app_user_id, USER(),
                JSON_OBJECT('round_no', OLD.round_no, 'interview_type_id', OLD.interview_type_id,
                            'mode', OLD.mode, 'scheduled_at', OLD.scheduled_at,
                            'duration_minutes', OLD.duration_minutes, 'outcome', OLD.outcome),
                JSON_OBJECT('round_no', NEW.round_no, 'interview_type_id', NEW.interview_type_id,
                            'mode', NEW.mode, 'scheduled_at', NEW.scheduled_at,
                            'duration_minutes', NEW.duration_minutes, 'outcome', NEW.outcome));
    END IF;
END$$

CREATE TRIGGER trg_interviews_ad
AFTER DELETE ON interviews
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('interviews', OLD.interview_id, 'DELETE', @app_user_id, USER(),
            JSON_OBJECT('application_id', OLD.application_id, 'round_no', OLD.round_no,
                        'scheduled_at', OLD.scheduled_at, 'outcome', OLD.outcome),
            NULL);
END$$

-- =============================================================================
--  5. INTERVIEW CONTACTS: an interviewer must be one of the user's own contacts
-- =============================================================================
CREATE TRIGGER trg_interview_contacts_bi
BEFORE INSERT ON interview_contacts
FOR EACH ROW
BEGIN
    IF NOT EXISTS (SELECT 1
                     FROM interviews i
                     JOIN applications a ON a.application_id = i.application_id
                     JOIN contacts c     ON c.user_id = a.user_id
                    WHERE i.interview_id = NEW.interview_id
                      AND c.contact_id   = NEW.contact_id
                      AND c.deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5011,
            MESSAGE_TEXT = 'The interviewer must be one of your own contacts.';
    END IF;
END$$

CREATE TRIGGER trg_interview_contacts_bu
BEFORE UPDATE ON interview_contacts
FOR EACH ROW
BEGIN
    IF (NEW.interview_id <> OLD.interview_id OR NEW.contact_id <> OLD.contact_id)
       AND NOT EXISTS (SELECT 1
                         FROM interviews i
                         JOIN applications a ON a.application_id = i.application_id
                         JOIN contacts c     ON c.user_id = a.user_id
                        WHERE i.interview_id = NEW.interview_id
                          AND c.contact_id   = NEW.contact_id
                          AND c.deleted_at IS NULL) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5011,
            MESSAGE_TEXT = 'The interviewer must be one of your own contacts.';
    END IF;
END$$

-- =============================================================================
--  6. OFFERS: only at the Offer stage; kept once it has been answered
-- -----------------------------------------------------------------------------
--  offers has no status column (Deliverable 2, D-rule): its state is derived
--  from the application status, so these triggers keep the two in step.
-- =============================================================================
CREATE TRIGGER trg_offers_bi
BEFORE INSERT ON offers
FOR EACH ROW
BEGIN
    DECLARE v_code    VARCHAR(20);
    DECLARE v_deleted DATETIME;

    SELECT s.code, a.deleted_at
      INTO v_code, v_deleted
      FROM (SELECT NULL AS d) AS one_row
      LEFT JOIN applications a ON a.application_id = NEW.application_id
      LEFT JOIN application_statuses s ON s.status_id = a.status_id;

    IF v_deleted IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5017,
            MESSAGE_TEXT = 'This application is deleted. Restore it first.';
    END IF;
    IF v_code IS NOT NULL AND v_code <> 'offer' THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5012,
            MESSAGE_TEXT = 'Move the application to the Offer stage before recording an offer.';
    END IF;
END$$

CREATE TRIGGER trg_offers_ai
AFTER INSERT ON offers
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('offers', NEW.offer_id, 'INSERT', @app_user_id, USER(), NULL,
            JSON_OBJECT('application_id', NEW.application_id, 'base_salary', NEW.base_salary,
                        'currency_code', NEW.currency_code, 'pay_period_id', NEW.pay_period_id,
                        'signing_bonus', NEW.signing_bonus, 'annual_bonus_pct', NEW.annual_bonus_pct,
                        'start_date', NEW.start_date, 'response_deadline', NEW.response_deadline));
END$$

CREATE TRIGGER trg_offers_bu
BEFORE UPDATE ON offers
FOR EACH ROW
BEGIN
    IF NEW.application_id <> OLD.application_id THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5006,
            MESSAGE_TEXT = 'An offer cannot be moved to another application.';
    END IF;
END$$

CREATE TRIGGER trg_offers_au
AFTER UPDATE ON offers
FOR EACH ROW
BEGIN
    IF NOT (NEW.base_salary       <=> OLD.base_salary)
       OR NOT (NEW.currency_code     <=> OLD.currency_code)
       OR NOT (NEW.pay_period_id     <=> OLD.pay_period_id)
       OR NOT (NEW.signing_bonus     <=> OLD.signing_bonus)
       OR NOT (NEW.annual_bonus_pct  <=> OLD.annual_bonus_pct)
       OR NOT (NEW.start_date        <=> OLD.start_date)
       OR NOT (NEW.response_deadline <=> OLD.response_deadline) THEN
        INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
        VALUES ('offers', NEW.offer_id, 'UPDATE', @app_user_id, USER(),
                JSON_OBJECT('base_salary', OLD.base_salary, 'currency_code', OLD.currency_code,
                            'pay_period_id', OLD.pay_period_id, 'signing_bonus', OLD.signing_bonus,
                            'annual_bonus_pct', OLD.annual_bonus_pct, 'start_date', OLD.start_date,
                            'response_deadline', OLD.response_deadline),
                JSON_OBJECT('base_salary', NEW.base_salary, 'currency_code', NEW.currency_code,
                            'pay_period_id', NEW.pay_period_id, 'signing_bonus', NEW.signing_bonus,
                            'annual_bonus_pct', NEW.annual_bonus_pct, 'start_date', NEW.start_date,
                            'response_deadline', NEW.response_deadline));
    END IF;
END$$

-- An accepted or declined application must keep the offer it answered
-- (the mirror image of rule 5008). Cascades from deleting the application
-- do not fire this trigger, so purging still works.
CREATE TRIGGER trg_offers_bd
BEFORE DELETE ON offers
FOR EACH ROW
BEGIN
    IF EXISTS (SELECT 1
                 FROM applications a
                 JOIN application_statuses s ON s.status_id = a.status_id
                WHERE a.application_id = OLD.application_id
                  AND s.code IN ('accepted', 'declined')) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5018,
            MESSAGE_TEXT = 'This offer has been answered and cannot be deleted.';
    END IF;
END$$

CREATE TRIGGER trg_offers_ad
AFTER DELETE ON offers
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('offers', OLD.offer_id, 'DELETE', @app_user_id, USER(),
            JSON_OBJECT('application_id', OLD.application_id, 'base_salary', OLD.base_salary,
                        'currency_code', OLD.currency_code, 'pay_period_id', OLD.pay_period_id),
            NULL);
END$$

-- =============================================================================
--  7. REMINDERS: exclusive arc and ownership                    (5013, 5014)
-- -----------------------------------------------------------------------------
--  A reminder is about an application, OR about an interview, OR about
--  neither (a general to-do), never both. It must point at the same user's
--  rows. A CHECK cannot do either: both FKs cascade (error 3823), and
--  ownership needs another table.
-- =============================================================================
CREATE TRIGGER trg_reminders_bi
BEFORE INSERT ON reminders
FOR EACH ROW
BEGIN
    IF NEW.application_id IS NOT NULL AND NEW.interview_id IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5013,
            MESSAGE_TEXT = 'A reminder can be linked to an application or to an interview, not both.';
    END IF;
    IF NEW.application_id IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM applications
            WHERE application_id = NEW.application_id AND user_id = NEW.user_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5014,
            MESSAGE_TEXT = 'The reminder is linked to an application that does not belong to this user.';
    END IF;
    IF NEW.interview_id IS NOT NULL AND NOT EXISTS (
           SELECT 1 FROM interviews i
             JOIN applications a ON a.application_id = i.application_id
            WHERE i.interview_id = NEW.interview_id AND a.user_id = NEW.user_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5014,
            MESSAGE_TEXT = 'The reminder is linked to an interview that does not belong to this user.';
    END IF;
END$$

CREATE TRIGGER trg_reminders_bu
BEFORE UPDATE ON reminders
FOR EACH ROW
BEGIN
    IF NEW.user_id <> OLD.user_id THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5006,
            MESSAGE_TEXT = 'A reminder cannot be moved to another user.';
    END IF;
    IF NEW.application_id IS NOT NULL AND NEW.interview_id IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5013,
            MESSAGE_TEXT = 'A reminder can be linked to an application or to an interview, not both.';
    END IF;
    IF NEW.application_id IS NOT NULL AND NOT (NEW.application_id <=> OLD.application_id)
       AND NOT EXISTS (SELECT 1 FROM applications
                        WHERE application_id = NEW.application_id AND user_id = NEW.user_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5014,
            MESSAGE_TEXT = 'The reminder is linked to an application that does not belong to this user.';
    END IF;
    IF NEW.interview_id IS NOT NULL AND NOT (NEW.interview_id <=> OLD.interview_id)
       AND NOT EXISTS (SELECT 1 FROM interviews i
                         JOIN applications a ON a.application_id = i.application_id
                        WHERE i.interview_id = NEW.interview_id AND a.user_id = NEW.user_id) THEN
        SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5014,
            MESSAGE_TEXT = 'The reminder is linked to an interview that does not belong to this user.';
    END IF;
END$$

-- =============================================================================
--  8. USERS: audit without secrets
-- -----------------------------------------------------------------------------
--  password_hash is never copied into the log; a change shows up only as
--  "password_changed": true. A login (last_login_at only) is not audited,
--  because it would fill the log with no information about data changes.
-- =============================================================================
CREATE TRIGGER trg_users_ai
AFTER INSERT ON users
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('users', NEW.user_id, 'INSERT', COALESCE(@app_user_id, NEW.user_id), USER(), NULL,
            JSON_OBJECT('full_name', NEW.full_name, 'email', NEW.email,
                        'is_active', NEW.is_active));
END$$

CREATE TRIGGER trg_users_au
AFTER UPDATE ON users
FOR EACH ROW
BEGIN
    IF NOT (NEW.full_name        <=> OLD.full_name)
       OR NOT (NEW.email            <=> OLD.email)
       OR NOT (NEW.password_hash    <=> OLD.password_hash)
       OR NOT (NEW.phone            <=> OLD.phone)
       OR NOT (NEW.university       <=> OLD.university)
       OR NOT (NEW.degree           <=> OLD.degree)
       OR NOT (NEW.graduation_year  <=> OLD.graduation_year)
       OR NOT (NEW.location_id      <=> OLD.location_id)
       OR NOT (NEW.timezone         <=> OLD.timezone)
       OR NOT (NEW.is_active        <=> OLD.is_active)
       OR NOT (NEW.deleted_at       <=> OLD.deleted_at) THEN
        INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
        VALUES ('users', NEW.user_id, 'UPDATE', @app_user_id, USER(),
                JSON_OBJECT('full_name', OLD.full_name, 'email', OLD.email, 'phone', OLD.phone,
                            'university', OLD.university, 'degree', OLD.degree,
                            'graduation_year', OLD.graduation_year, 'location_id', OLD.location_id,
                            'timezone', OLD.timezone, 'is_active', OLD.is_active,
                            'deleted_at', OLD.deleted_at),
                JSON_OBJECT('full_name', NEW.full_name, 'email', NEW.email, 'phone', NEW.phone,
                            'university', NEW.university, 'degree', NEW.degree,
                            'graduation_year', NEW.graduation_year, 'location_id', NEW.location_id,
                            'timezone', NEW.timezone, 'is_active', NEW.is_active,
                            'deleted_at', NEW.deleted_at,
                            'password_changed', NOT (NEW.password_hash <=> OLD.password_hash)));
    END IF;
END$$

CREATE TRIGGER trg_users_ad
AFTER DELETE ON users
FOR EACH ROW
BEGIN
    -- All of the user's private rows go by cascade; this row is the record
    -- that the account existed and when it was erased.
    INSERT INTO audit_log (table_name, row_pk, action, actor_user_id, db_user, old_values, new_values)
    VALUES ('users', OLD.user_id, 'DELETE', @app_user_id, USER(),
            JSON_OBJECT('email', OLD.email, 'created_at', OLD.created_at,
                        'deleted_at', OLD.deleted_at),
            NULL);
END$$

-- =============================================================================
--  9. AUDIT LOG: append-only                                              (5016)
-- -----------------------------------------------------------------------------
--  TRUNCATE and DROP bypass triggers; Deliverable 9 gives DROP only to the
--  owner account, so the app and analyst roles cannot do either.
-- =============================================================================
CREATE TRIGGER trg_audit_log_bu
BEFORE UPDATE ON audit_log
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5016,
        MESSAGE_TEXT = 'The audit log is append-only.';
END$$

CREATE TRIGGER trg_audit_log_bd
BEFORE DELETE ON audit_log
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 5016,
        MESSAGE_TEXT = 'The audit log is append-only.';
END$$

DELIMITER ;

-- Quick self-check: should list 30 triggers.
SELECT event_object_table AS table_name, COUNT(*) AS triggers
  FROM information_schema.triggers
 WHERE trigger_schema = DATABASE()
 GROUP BY event_object_table
 ORDER BY event_object_table;
