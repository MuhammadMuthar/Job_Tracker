-- =============================================================================
--  DEV TEST for 04_triggers.sql (evidence for Deliverable 6; Deliverable 14
--  turns these into the full test script).
--  Run with --force so a refused statement does not stop the run:
--    mysql --force -h <host> -u <user> -p <db> < dev/04_triggers_test.sql
--  Every "expect 50xx" line must be followed by that error and nothing else;
--  every "expect OK" line by no error. The result checks print 1 when correct.
--  Creates its own users (t6a@test, t6b@test), so it can run on any data.
-- =============================================================================
SET @app_user_id = NULL, @status_change_at = NULL, @status_change_note = NULL;

DELETE FROM users WHERE email IN ('t6a@test.dev', 't6b@test.dev');   -- re-runnable (cascades)

INSERT INTO users (full_name, email, password_hash) VALUES ('Trigger Test A', 't6a@test.dev', 'scrypt:32768:8:1$aaaaaaaaaaaaaaaaaaaaaa');
SET @ua = LAST_INSERT_ID();
INSERT INTO users (full_name, email, password_hash) VALUES ('Trigger Test B', 't6b@test.dev', 'scrypt:32768:8:1$bbbbbbbbbbbbbbbbbbbbbb');
SET @ub = LAST_INSERT_ID();
SET @app_user_id = @ua;

INSERT INTO resumes (user_id, title, file_path) VALUES (@ua, 'A CV', 'ua/a.pdf');  SET @ra = LAST_INSERT_ID();
INSERT INTO resumes (user_id, title, file_path) VALUES (@ub, 'B CV', 'ub/b.pdf');  SET @rb = LAST_INSERT_ID();
INSERT INTO contacts (user_id, full_name) VALUES (@ua, 'A friend');  SET @ca = LAST_INSERT_ID();
INSERT INTO contacts (user_id, full_name) VALUES (@ub, 'B friend');  SET @cb = LAST_INSERT_ID();

SET @company = (SELECT MIN(company_id) FROM companies);
INSERT INTO job_postings (company_id, title, posted_date) VALUES (@company, 'Open job 1', CURRENT_DATE - INTERVAL 10 DAY); SET @j1 = LAST_INSERT_ID();
INSERT INTO job_postings (company_id, title, posted_date) VALUES (@company, 'Open job 2', CURRENT_DATE - INTERVAL 10 DAY); SET @j2 = LAST_INSERT_ID();
INSERT INTO job_postings (company_id, title, posted_date) VALUES (@company, 'Open job 3', CURRENT_DATE - INTERVAL 10 DAY); SET @j3 = LAST_INSERT_ID();
INSERT INTO job_postings (company_id, title, posted_date, closed_at) VALUES (@company, 'Closed job', CURRENT_DATE - INTERVAL 30 DAY, NOW() - INTERVAL 5 DAY); SET @jc = LAST_INSERT_ID();

-- ---------------------------------------------------------------- job_postings
SELECT 'P1 expect 5015 (external_ref without platform, insert)' AS test;
INSERT INTO job_postings (company_id, title, posted_date, external_ref) VALUES (@company, 'x', CURRENT_DATE, 'EXT-1');
SELECT 'P2 expect 5015 (external_ref without platform, update)' AS test;
UPDATE job_postings SET external_ref = 'EXT-2' WHERE job_id = @j1;

-- ---------------------------------------------------------------- applications: insert
SELECT 'A1 expect 5002 (new application not Applied)' AS test;
INSERT INTO applications (user_id, job_id, status_id) VALUES (@ua, @j1, 4);
SELECT 'A2 expect 5003 (applied date in the future)' AS test;
INSERT INTO applications (user_id, job_id, applied_date) VALUES (@ua, @j1, CURRENT_DATE + INTERVAL 5 DAY);
SELECT 'A3 expect 5004 (another user''s resume)' AS test;
INSERT INTO applications (user_id, job_id, resume_id) VALUES (@ua, @j1, @rb);
SELECT 'A4 expect 5005 (another user''s referral contact)' AS test;
INSERT INTO applications (user_id, job_id, referral_contact_id) VALUES (@ua, @j1, @cb);
SELECT 'A5 expect 5007 (posting closed before applied date)' AS test;
INSERT INTO applications (user_id, job_id) VALUES (@ua, @jc);
SELECT 'A6 expect OK (logged past application to a posting closed later)' AS test;
INSERT INTO applications (user_id, job_id, applied_date) VALUES (@ua, @jc, CURRENT_DATE - INTERVAL 20 DAY);
SET @apc = LAST_INSERT_ID();
SELECT 'A7 expect OK (explicit NULL applied_date becomes today)' AS test;
SET @status_change_note = 'Applied on the company site';
INSERT INTO applications (user_id, job_id, resume_id, referral_contact_id, applied_date)
VALUES (@ua, @j1, @ra, @ca, NULL);
SET @a1 = LAST_INSERT_ID();
SELECT (applied_date = CURRENT_DATE) AS a7_applied_today FROM applications WHERE application_id = @a1;
SELECT COUNT(*) = 1 AND MAX(from_status_id) IS NULL AND MAX(to_status_id) = 1
       AND MAX(change_note) = 'Applied on the company site' AS a7_first_history_row
  FROM application_status_history WHERE application_id = @a1;
SELECT (@status_change_note IS NULL) AS a7_note_consumed;
SELECT (DATE(changed_at) = CURRENT_DATE - INTERVAL 20 DAY) AS a6_backdated_first_row
  FROM application_status_history WHERE application_id = @apc;

-- ---------------------------------------------------------------- applications: update
SELECT 'U1 expect 5006 (move application to another user)' AS test;
UPDATE applications SET user_id = @ub WHERE application_id = @a1;
SELECT 'U2 expect OK (applied -> screening)' AS test;
UPDATE applications SET status_id = 2 WHERE application_id = @a1;
SELECT 'U3 expect 5001 (screening -> accepted is not a legal move)' AS test;
UPDATE applications SET status_id = 6 WHERE application_id = @a1;
SELECT 'U4 expect OK (screening -> interviewing)' AS test;
UPDATE applications SET status_id = 4 WHERE application_id = @a1;

-- interview + reminder on the live application
INSERT INTO interviews (application_id, round_no, interview_type_id, mode, scheduled_at)
VALUES (@a1, 1, 2, 'video', NOW() + INTERVAL 3 DAY);
SET @i1 = LAST_INSERT_ID();
INSERT INTO reminders (user_id, interview_id, reminder_type, title, due_at)
VALUES (@ua, @i1, 'interview_prep', 'Prepare for round 1', NOW() + INTERVAL 2 DAY);
SET @rem_i1 = LAST_INSERT_ID();
INSERT INTO reminders (user_id, application_id, reminder_type, title, due_at)
VALUES (@ua, @a1, 'follow_up', 'Follow up', NOW() + INTERVAL 7 DAY);
SET @rem_a1 = LAST_INSERT_ID();

SELECT 'I1 expect 5011 (interviewer is another user''s contact)' AS test;
INSERT INTO interview_contacts (interview_id, contact_id) VALUES (@i1, @cb);
SELECT 'I2 expect OK (interviewer is own contact)' AS test;
INSERT INTO interview_contacts (interview_id, contact_id) VALUES (@i1, @ca);
SELECT 'I3 expect 5006 (move interview to another application)' AS test;
UPDATE interviews SET application_id = @apc WHERE interview_id = @i1;

SELECT 'R1 expect 5013 (reminder linked to both application and interview)' AS test;
INSERT INTO reminders (user_id, application_id, interview_id, title, due_at) VALUES (@ua, @a1, @i1, 'x', NOW());
SELECT 'R2 expect 5014 (reminder on another user''s application)' AS test;
INSERT INTO reminders (user_id, application_id, title, due_at) VALUES (@ub, @a1, 'x', NOW());
SELECT 'R3 expect 5014 (reminder on another user''s interview)' AS test;
INSERT INTO reminders (user_id, interview_id, title, due_at) VALUES (@ub, @i1, 'x', NOW());
SELECT 'R4 expect 5006 (move reminder to another user)' AS test;
UPDATE reminders SET user_id = @ub WHERE reminder_id = @rem_a1;

SELECT 'O1 expect 5012 (offer while Interviewing)' AS test;
INSERT INTO offers (application_id, base_salary, currency_code, pay_period_id) VALUES (@a1, 250000, 'PKR', 5);
SELECT 'O2 expect 5008 (go to Offer then accept without an offer row)' AS test;
UPDATE applications SET status_id = 5 WHERE application_id = @a1;
UPDATE applications SET status_id = 6 WHERE application_id = @a1;
SELECT 'O3 expect OK (record the offer, then accept)' AS test;
INSERT INTO offers (application_id, base_salary, currency_code, pay_period_id) VALUES (@a1, 250000, 'PKR', 5);
UPDATE applications SET status_id = 6 WHERE application_id = @a1;
SELECT (outcome = 'cancelled') AS o3_future_interview_cancelled FROM interviews WHERE interview_id = @i1;
SELECT COUNT(*) = 2 AS o3_both_reminders_completed FROM reminders
 WHERE reminder_id IN (@rem_i1, @rem_a1) AND completed_at IS NOT NULL;
SELECT 'O4 expect 5018 (delete an accepted offer)' AS test;
DELETE FROM offers WHERE application_id = @a1;
SELECT 'O5 expect 5010 (interview on an accepted application)' AS test;
INSERT INTO interviews (application_id, round_no, interview_type_id, mode, scheduled_at) VALUES (@a1, 2, 8, 'onsite', NOW() + INTERVAL 1 DAY);
SELECT 'O6 expect 5001 (accepted is final)' AS test;
UPDATE applications SET status_id = 9 WHERE application_id = @a1;

-- ---------------------------------------------------------------- the brief's example
INSERT INTO applications (user_id, job_id) VALUES (@ua, @j2);
SET @a2 = LAST_INSERT_ID();
UPDATE applications SET status_id = 8 WHERE application_id = @a2;
SELECT 'S1 expect 5001 "Cannot move an application from Rejected to Interviewing."' AS test;
UPDATE applications SET status_id = 4 WHERE application_id = @a2;

-- ---------------------------------------------------------------- history
SELECT 'H1 expect 5009 (edit history)' AS test;
UPDATE application_status_history SET to_status_id = 4 WHERE application_id = @a2;
SELECT 'H2 expect 5009 (delete history)' AS test;
DELETE FROM application_status_history WHERE application_id = @a2;
SELECT 'H3 expect 5009 (hand-written duplicate of the last move)' AS test;
INSERT INTO application_status_history (application_id, from_status_id, to_status_id) VALUES (@a2, 1, 8);
SELECT 'H4 expect 5009 (invented history row)' AS test;
INSERT INTO application_status_history (application_id, from_status_id, to_status_id) VALUES (@a2, 8, 9);

-- ---------------------------------------------------------------- back-dated changes (import path)
INSERT INTO applications (user_id, job_id, applied_date) VALUES (@ua, @j3, CURRENT_DATE - INTERVAL 30 DAY);
SET @a3 = LAST_INSERT_ID();
SELECT 'B1 expect OK (back-dated screening, 25 days ago)' AS test;
SET @status_change_at = NOW() - INTERVAL 25 DAY;
UPDATE applications SET status_id = 2 WHERE application_id = @a3;
SELECT (@status_change_at IS NULL) AS b1_time_consumed;
SELECT 'B2 expect 5020 (change time before the previous change)' AS test;
SET @status_change_at = NOW() - INTERVAL 28 DAY;
UPDATE applications SET status_id = 4 WHERE application_id = @a3;
SELECT (@status_change_at IS NULL) AS b2_time_consumed_on_failure;
SELECT 'B3 expect 5020 (change time in the future)' AS test;
SET @status_change_at = NOW() + INTERVAL 1 DAY;
UPDATE applications SET status_id = 4 WHERE application_id = @a3;
SELECT 'B4 expect OK (no time given: now)' AS test;
UPDATE applications SET status_id = 4 WHERE application_id = @a3;
SELECT COUNT(*) = 3 AS b4_three_history_rows,
       MAX(changed_at) > NOW() - INTERVAL 1 MINUTE AS b4_latest_is_now
  FROM application_status_history WHERE application_id = @a3;
SELECT days_to_response = 5 AS b4_days_to_response_from_backdated_rows
  FROM v_application_outcomes WHERE application_id = @a3;

-- ---------------------------------------------------------------- soft delete
INSERT INTO reminders (user_id, application_id, title, due_at) VALUES (@ua, @a3, 'Chase recruiter', NOW() + INTERVAL 1 DAY);
SET @rem_a3 = LAST_INSERT_ID();
UPDATE applications SET deleted_at = NOW() WHERE application_id = @a3;
SELECT (completed_at IS NOT NULL) AS d1_reminder_completed_on_soft_delete FROM reminders WHERE reminder_id = @rem_a3;
SELECT 'D1 expect 5017 (status change on a deleted application)' AS test;
UPDATE applications SET status_id = 8 WHERE application_id = @a3;
SELECT 'D2 expect 5017 (interview on a deleted application)' AS test;
INSERT INTO interviews (application_id, round_no, interview_type_id, mode, scheduled_at) VALUES (@a3, 1, 1, 'phone', NOW() + INTERVAL 1 DAY);
SELECT 'D3 expect OK (restore)' AS test;
UPDATE applications SET deleted_at = NULL WHERE application_id = @a3;

-- ---------------------------------------------------------------- users and audit
UPDATE users SET last_login_at = NOW() WHERE user_id = @ua;
UPDATE users SET password_hash = 'scrypt:32768:8:1$cccccccccccccccccccccc' WHERE user_id = @ua;
SELECT COUNT(*) = 1 AS u1_login_not_audited_password_audited,
       MAX(JSON_EXTRACT(new_values, '$.password_changed')) = TRUE AS u1_flag,
       MAX(JSON_CONTAINS_PATH(new_values, 'one', '$.password_hash')) = 0 AS u1_no_hash_in_log
  FROM audit_log WHERE table_name = 'users' AND row_pk = @ua AND action = 'UPDATE';
UPDATE users SET is_active = FALSE WHERE user_id = @ub;
SELECT 'U9 expect 5019 (deactivated user applies)' AS test;
INSERT INTO applications (user_id, job_id) VALUES (@ub, @j1);

SELECT 'L1 expect 5016 (edit audit log)' AS test;
UPDATE audit_log SET db_user = 'x' ORDER BY audit_id DESC LIMIT 1;
SELECT 'L2 expect 5016 (delete audit log)' AS test;
DELETE FROM audit_log ORDER BY audit_id DESC LIMIT 1;

SELECT action, COUNT(*) AS n, MIN(actor_user_id = @ua) AS actor_ok
  FROM audit_log
 WHERE table_name = 'applications' AND row_pk IN (@a1, @a2, @a3, @apc)
 GROUP BY action;

-- ---------------------------------------------------------------- whole database
SELECT COUNT(*) = 0 AS consistency_check_empty FROM v_status_consistency_check;

-- ---------------------------------------------------------------- cascades still work
SELECT 'C1 expect OK (hard-delete user A: history goes by cascade)' AS test;
DELETE FROM users WHERE user_id = @ua;
SELECT COUNT(*) = 0 AS c1_history_gone FROM application_status_history WHERE application_id IN (@a1, @a2, @a3, @apc);
SELECT COUNT(*) = 1 AS c1_user_delete_audited FROM audit_log WHERE table_name = 'users' AND row_pk = @ua AND action = 'DELETE';
DELETE FROM users WHERE user_id = @ub;
DELETE FROM job_postings WHERE job_id IN (@j1, @j2, @j3, @jc);
SET @app_user_id = NULL;
