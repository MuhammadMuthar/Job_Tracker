-- =============================================================================
--  DEV TEST for 05_routines.sql (evidence for Deliverable 7).
--  Run after the volume fixture and 01-05, with --force:
--    mysql --force -h <host> -u <user> -p <db> < dev/05_routines_test.sql
--  "expect 50xx" lines must be followed by that error; "expect OK" by none.
--  Result checks print 1 when correct. Re-runnable: it removes its own users.
-- =============================================================================
DELETE FROM users WHERE email IN ('r7a@test.dev', 'r7b@test.dev');

-- ------------------------------------------------------------------ A. accounts
SELECT 'A1 expect OK (register; email is trimmed and lower-cased)' AS test;
CALL sp_register_user('Routine Test A', '  R7A@Test.dev ', 'scrypt:32768:8:1$aaaaaaaaaaaaaaaaaaaaaa', @ua);
CALL sp_register_user('Routine Test B', 'r7b@test.dev',     'scrypt:32768:8:1$bbbbbbbbbbbbbbbbbbbbbb', @ub);
SELECT (SELECT email FROM users WHERE user_id = @ua) = 'r7a@test.dev' AS a1_email_normalised,
       EXISTS (SELECT 1 FROM user_preferences WHERE user_id = @ua)  AS a1_preferences_row;
SELECT 'A2 expect 5024 (same email, other case)' AS test;
CALL sp_register_user('Dup', 'R7A@TEST.DEV', 'scrypt:32768:8:1$cccccccccccccccccccccc', @dup);
SELECT 'A3 expect OK (login lookup returns one row)' AS test;
CALL sp_get_login('r7a@TEST.dev');
CALL sp_set_preferences(@ua, NULL, NULL, NULL, NULL, NULL, NULL, NULL, TRUE);   -- no preferences yet

-- ------------------------------------------------------------------ B. skills and resumes
-- Pick a recent open job with skills; give user A its two required skills and one optional.
SET @job = (SELECT jp.job_id FROM job_postings jp
             WHERE jp.closed_at IS NULL AND jp.posted_date >= CURRENT_DATE - INTERVAL 10 DAY
               AND EXISTS (SELECT 1 FROM job_skills js WHERE js.job_id = jp.job_id)
             ORDER BY jp.job_id LIMIT 1);
SET @req1 = (SELECT MIN(skill_id) FROM job_skills WHERE job_id = @job AND is_required);
SET @req2 = (SELECT MAX(skill_id) FROM job_skills WHERE job_id = @job AND is_required);
SET @opt1 = (SELECT MIN(skill_id) FROM job_skills WHERE job_id = @job AND NOT is_required);
CALL sp_set_user_skill(@ua, @req1, 4, 2.0);
CALL sp_set_user_skill(@ua, @req2, 3, NULL);
CALL sp_set_user_skill(@ua, @opt1, 2, NULL);
CALL sp_set_user_skill(@ua, @opt1, 5, 3.0);          -- upsert: changes the level
SELECT proficiency = 5 AS b1_skill_upserted FROM user_skills WHERE user_id = @ua AND skill_id = @opt1;

SELECT fn_match_score(@ua, @job) AS b2_fn_match_pct,
       (SELECT match_pct FROM v_user_job_match WHERE user_id = @ua AND job_id = @job) AS b2_view_match_pct,
       fn_match_score(@ua, @job) = (SELECT match_pct FROM v_user_job_match
                                     WHERE user_id = @ua AND job_id = @job) AS b2_function_equals_view;

CALL sp_add_resume(@ua, 'Backend CV', 'v1', 'r7a/backend.pdf', FALSE, @r1);
CALL sp_add_resume(@ua, 'Data CV',    'v1', 'r7a/data.pdf',    TRUE,  @r2);
SELECT (SELECT resume_id FROM resumes WHERE user_id = @ua AND default_marker = 1) = @r2 AS b3_new_default;
SELECT 'B4 expect 5022 (same resume title twice)' AS test;
CALL sp_add_resume(@ua, 'Backend CV', 'v2', 'r7a/backend2.pdf', FALSE, @r3);
CALL sp_set_default_resume(@ua, @r1);
SELECT (SELECT resume_id FROM resumes WHERE user_id = @ua AND default_marker = 1) = @r1 AS b5_default_switched;
SELECT 'B6 expect 5021 (user B sets user A''s resume as default)' AS test;
CALL sp_set_default_resume(@ub, @r1);

-- ------------------------------------------------------------------ C. contacts
CALL sp_save_contact(@ua, NULL, NULL, 'Ayesha Recruiter', 'Recruiter', 'ayesha@corp.example', NULL, NULL, NULL, @c1);
CALL sp_save_contact(@ua, NULL, NULL, 'Bilal Engineer', 'Engineer', NULL, NULL, NULL, NULL, @c2);
CALL sp_save_contact(@ub, NULL, NULL, 'B''s contact', NULL, NULL, NULL, NULL, NULL, @cb);
SELECT 'C1 expect 5022 (two contacts with one email)' AS test;
CALL sp_save_contact(@ua, NULL, NULL, 'Other', NULL, 'AYESHA@corp.example', NULL, NULL, NULL, @cx);
SELECT 'C2 expect 5021 (user B edits user A''s contact)' AS test;
CALL sp_save_contact(@ub, @c1, NULL, 'Hacked', NULL, NULL, NULL, NULL, NULL, @cx);
SELECT (SELECT full_name FROM contacts WHERE contact_id = @c1) = 'Ayesha Recruiter' AS c2_unchanged;

-- ------------------------------------------------------------------ D. search and recommendations
SELECT 'D1 expect OK (keyword search, 5 per page, so up to 6 rows)' AS test;
CALL sp_search_jobs(@ua, 'database engineer', NULL, NULL, NULL, NULL, NULL, 1, 5);
SELECT 'D2 expect OK (filters only, newest first)' AS test;
CALL sp_search_jobs(@ua, NULL, 3, 3, NULL, NULL, 20000, 2, 3);   -- remote, associate, >= 20k USD, page 2
SELECT 'D3 expect 5023 (page size 0)' AS test;
CALL sp_search_jobs(@ua, NULL, NULL, NULL, NULL, NULL, NULL, 1, 0);
SELECT 'D4 injection attempt is just a search term: expect OK, no error' AS test;
CALL sp_search_jobs(@ua, ''') OR 1=1; DROP TABLE users; --', NULL, NULL, NULL, NULL, NULL, 1, 3);
SELECT COUNT(*) > 0 AS d4_users_table_still_there FROM users;
SELECT @sj_sql IS NULL AND @sj_kw IS NULL AS d4_session_vars_cleared;
SELECT 'D5 expect OK (recommendations; top match_pct = fn_match_score of the chosen job)' AS test;
SELECT fn_match_score(@ua, @job) AS d5_expected_top_match_pct, @job AS d5_chosen_job;
CALL sp_recommend_jobs(@ua, 5);
SELECT 'D5b expect OK (desired salary 60k USD/year: the chosen low-paid job drops out)' AS test;
CALL sp_set_preferences(@ua, 60000, 'USD', 6, NULL, NULL, NULL, NULL, TRUE);
SELECT (SELECT annual_salary_usd FROM v_job_search WHERE job_id = @job) AS d5b_chosen_job_salary_usd;
CALL sp_recommend_jobs(@ua, 5);
SELECT 'D6 expect 5023 (limit 0)' AS test;
CALL sp_recommend_jobs(@ua, 0);
CALL sp_save_job(@ua, @job, 'Looks good');
CALL sp_save_job(@ua, @job, 'Updated note');            -- second save updates the note
SELECT note = 'Updated note' AS d7_save_is_upsert FROM saved_jobs WHERE user_id = @ua AND job_id = @job;

-- ------------------------------------------------------------------ E. applications
SELECT 'E1 expect OK (apply: default resume, referral channel, follow-up reminder)' AS test;
CALL sp_apply_to_job(@ua, @job, NULL, NULL, @c1, CURRENT_DATE - INTERVAL 1 DAY, 2, 'Dear team', '  ', @a1);
SELECT @a1 = (SELECT MAX(application_id) FROM applications WHERE user_id = @ua) AS e1_out_id_correct,
       resume_id = @r1 AS e1_default_resume_used,
       channel_id = 3  AS e1_channel_referral,
       notes IS NULL   AS e1_blank_notes_null
  FROM applications WHERE application_id = @a1;
SELECT COUNT(*) = 1 AS e1_followup_reminder FROM reminders
 WHERE application_id = @a1 AND reminder_type = 'follow_up' AND created_by = 'system';
SELECT @app_user_id IS NULL AS e1_session_cleared;
SELECT 'E2 expect 5022 (apply twice)' AS test;
CALL sp_apply_to_job(@ua, @job, NULL, NULL, NULL, NULL, NULL, NULL, NULL, @ax);
SELECT 'E3 expect 5004 (trigger error passes through the procedure unchanged)' AS test;
SET @job2 = (SELECT MIN(job_id) FROM job_postings WHERE closed_at IS NULL AND job_id > @job);
CALL sp_apply_to_job(@ua, @job2, (SELECT resume_id FROM resumes WHERE user_id <> @ua LIMIT 1),
                     NULL, NULL, NULL, NULL, NULL, NULL, @ax);
SELECT @app_user_id IS NULL AS e3_session_cleared_after_error;
SELECT 'E4 expect 5021 (user B changes user A''s application)' AS test;
CALL sp_change_application_status(@ub, @a1, 2, NULL, NULL);
SELECT 'E5 expect OK (screening, logged as 2 hours ago)' AS test;
CALL sp_change_application_status(@ua, @a1, 2, 'Recruiter call', NOW() - INTERVAL 2 HOUR);
SELECT 'E6 expect OK (drop on the same column is a no-op)' AS test;
CALL sp_change_application_status(@ua, @a1, 2, NULL, NULL);
SELECT COUNT(*) = 2 AS e6_still_two_history_rows FROM application_status_history WHERE application_id = @a1;
SELECT change_note = 'Recruiter call' AS e5_note_saved FROM application_status_history
 WHERE application_id = @a1 AND to_status_id = 2;
SELECT 'E7 expect 5001 (Screening -> Accepted)' AS test;
CALL sp_change_application_status(@ua, @a1, 6, NULL, NULL);

-- ------------------------------------------------------------------ F. interviews
SELECT 'F1 expect 5011 and FULL rollback (one interviewer is user B''s contact)' AS test;
CALL sp_schedule_interview(@ua, @a1, 2, 'video', NOW() + INTERVAL 3 DAY, 60, NULL,
                           JSON_ARRAY(@c1, @cb), @i0);
SELECT (SELECT status_id FROM applications WHERE application_id = @a1) = 2 AS f1_status_not_changed,
       NOT EXISTS (SELECT 1 FROM interviews WHERE application_id = @a1) AS f1_no_interview_row;
SELECT 'F2 expect 5023 (bad mode)' AS test;
CALL sp_schedule_interview(@ua, @a1, 2, 'zoom', NOW() + INTERVAL 3 DAY, 60, NULL, NULL, @i0);
SELECT 'F3 expect OK (round 1: moves to Interviewing, two interviewers, prep reminder)' AS test;
CALL sp_schedule_interview(@ua, @a1, 2, 'video', NOW() + INTERVAL 3 DAY, 60, 'https://meet.example/x',
                           JSON_ARRAY(@c1, @c2, @c2), @i1);
SELECT (SELECT status_id FROM applications WHERE application_id = @a1) = 4 AS f3_now_interviewing,
       (SELECT round_no FROM interviews WHERE interview_id = @i1) = 1 AS f3_round_1,
       (SELECT COUNT(*) FROM interview_contacts WHERE interview_id = @i1) = 2 AS f3_two_interviewers_dedup,
       (SELECT COUNT(*) FROM reminders WHERE interview_id = @i1 AND reminder_type = 'interview_prep') = 1 AS f3_prep_reminder,
       (SELECT change_note FROM application_status_history WHERE application_id = @a1 AND to_status_id = 4)
           = 'Interview scheduled: Technical' AS f3_history_note;
CALL sp_schedule_interview(@ua, @a1, 8, 'onsite', NOW() + INTERVAL 6 DAY, 90, NULL, NULL, @i2);
SELECT (SELECT round_no FROM interviews WHERE interview_id = @i2) = 2 AS f4_round_2;
SELECT 'F5 expect OK (reschedule round 1; its prep reminder moves with it)' AS test;
CALL sp_update_interview(@ua, @i1, NULL, NULL, NOW() + INTERVAL 4 DAY, NULL, 'https://meet.example/y');
SELECT TIMESTAMPDIFF(MINUTE, due_at, (SELECT scheduled_at FROM interviews WHERE interview_id = @i1)) = 1440
       AS f5_reminder_still_one_day_before
  FROM reminders WHERE interview_id = @i1 AND reminder_type = 'interview_prep';
CALL sp_record_interview_outcome(@ua, @i1, 'passed', 'Went well');
SELECT completed_at IS NOT NULL AS f6_prep_reminder_completed_on_outcome
  FROM reminders WHERE interview_id = @i1 AND reminder_type = 'interview_prep';
SELECT 'F7 expect 5023 (bad outcome)' AS test;
CALL sp_record_interview_outcome(@ua, @i1, 'great', NULL);
CALL sp_set_interview_contacts(@ua, @i2, JSON_ARRAY(@c2));
SELECT (SELECT COUNT(*) FROM interview_contacts WHERE interview_id = @i2) = 1 AS f8_contacts_replaced;

-- ------------------------------------------------------------------ G. offers
SELECT 'G1 expect OK (record offer: moves to Offer, deadline reminder)' AS test;
CALL sp_record_offer(@ua, @a1, 300000, 'pkr', 5, 100000, 10, NULL, 'Health', NULL,
                     CURRENT_DATE + INTERVAL 30 DAY, CURRENT_DATE + INTERVAL 7 DAY, @o1);
SELECT (SELECT status_id FROM applications WHERE application_id = @a1) = 5 AS g1_now_offer,
       (SELECT currency_code FROM offers WHERE offer_id = @o1) = 'PKR' AS g1_currency_upper,
       (SELECT COUNT(*) FROM reminders WHERE application_id = @a1 AND reminder_type = 'deadline') = 1 AS g1_deadline_reminder;
SELECT 'G2 expect OK (edit the offer: same offer id, reminder moved, not duplicated)' AS test;
CALL sp_record_offer(@ua, @a1, 320000, 'PKR', 5, 100000, 10, NULL, 'Health', NULL,
                     CURRENT_DATE + INTERVAL 30 DAY, CURRENT_DATE + INTERVAL 10 DAY, @o2);
SELECT @o2 = @o1 AS g2_same_offer,
       (SELECT base_salary FROM offers WHERE offer_id = @o1) = 320000 AS g2_updated,
       (SELECT COUNT(*) FROM reminders WHERE application_id = @a1 AND reminder_type = 'deadline') = 1 AS g2_one_deadline_reminder,
       (SELECT DATE(due_at) FROM reminders WHERE application_id = @a1 AND reminder_type = 'deadline')
           = CURRENT_DATE + INTERVAL 9 DAY AS g2_reminder_moved;
SELECT 'G3 expect OK (accept: future round 2 cancelled, all reminders done)' AS test;
CALL sp_respond_to_offer(@ua, @a1, TRUE, 'Signed');
SELECT (SELECT status_id FROM applications WHERE application_id = @a1) = 6 AS g3_accepted,
       (SELECT outcome FROM interviews WHERE interview_id = @i2) = 'cancelled' AS g3_round2_cancelled,
       NOT EXISTS (SELECT 1 FROM v_reminders WHERE user_id = @ua AND application_id = @a1
                    AND reminder_state <> 'done') AS g3_no_open_reminders;
SELECT 'G4 expect 5001 (offer on an Applied application: "Applied to Offer")' AS test;
CALL sp_apply_to_job(@ua, @job2, NULL, 1, NULL, NULL, NULL, NULL, NULL, @a2);
CALL sp_record_offer(@ua, @a2, 1000, 'USD', 5, NULL, NULL, NULL, NULL, NULL, NULL, NULL, @ox);
SELECT NOT EXISTS (SELECT 1 FROM offers WHERE application_id = @a2) AS g4_no_offer_row;

-- ------------------------------------------------------------------ H. reminders
CALL sp_add_reminder(@ua, NULL, NULL, 'networking', 'Message alumni', NOW() + INTERVAL 1 DAY, @rm1);
SELECT 'H1 expect 5013 (both links)' AS test;
CALL sp_add_reminder(@ua, @a2, @i1, 'custom', 'x', NOW(), @rmx);
SELECT 'H2 expect 5021 (user B completes user A''s reminder)' AS test;
CALL sp_complete_reminder(@ub, @rm1);
CALL sp_complete_reminder(@ua, @rm1);
SET @first_done = (SELECT completed_at FROM reminders WHERE reminder_id = @rm1);
CALL sp_complete_reminder(@ua, @rm1);
SELECT completed_at = @first_done AS h3_complete_is_idempotent FROM reminders WHERE reminder_id = @rm1;
CALL sp_delete_reminder(@ua, @rm1);
SELECT 'H4 expect 5021 (delete it again)' AS test;
CALL sp_delete_reminder(@ua, @rm1);

-- ------------------------------------------------------------------ E (cont.). delete and restore
CALL sp_delete_application(@ua, @a2);
SELECT 'E8 expect 5021 (change a deleted application)' AS test;
CALL sp_change_application_status(@ua, @a2, 2, NULL, NULL);
CALL sp_restore_application(@ua, @a2);
SELECT deleted_at IS NULL AS e9_restored FROM applications WHERE application_id = @a2;

-- ------------------------------------------------------------------ I. read procedures
SELECT 'I1 expect OK (application detail: 5 result sets)' AS test;
CALL sp_get_application_detail(@ua, @a1);
SELECT 'I2 expect 5021 (user B reads user A''s application)' AS test;
CALL sp_get_application_detail(@ub, @a1);
SELECT 'I3 expect OK (dashboard: 4 result sets)' AS test;
CALL sp_dashboard_stats(@ua, 14);
SELECT 'I4 expect OK (dashboard for a user with no data: zeros, no warning)' AS test;
CALL sp_dashboard_stats(@ub, 14);

-- ------------------------------------------------------------------ account
CALL sp_change_password(@ua, 'scrypt:32768:8:1$dddddddddddddddddddddd');
CALL sp_deactivate_account(@ub);
SELECT 'Z1 expect 5019 (deactivated user B does anything)' AS test;
CALL sp_add_reminder(@ub, NULL, NULL, NULL, 'x', NOW(), @rmx);
SELECT 'Z2 expect OK (login lookup for a deactivated account returns no row)' AS test;
CALL sp_get_login('r7b@test.dev');

SELECT COUNT(*) = 0 AS consistency_check_empty FROM v_status_consistency_check;
SELECT @app_user_id IS NULL AND @status_change_at IS NULL AND @status_change_note IS NULL
       AS session_vars_clean_at_end;

DELETE FROM users WHERE email IN ('r7a@test.dev', 'r7b@test.dev');
