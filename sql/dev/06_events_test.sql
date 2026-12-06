-- =============================================================================
--  DEV TEST for 06_events.sql (evidence for Deliverable 8).
--  Run after the volume fixture and 01-06, with --force:
--    mysql --force -h <host> -u <user> -p <db> < dev/06_events_test.sql
--  Result checks print 1 when correct. The lock test and the "events really
--  fire" test need two sessions and a wait, so they are in 08_events_notes.md.
-- =============================================================================
DELETE FROM users WHERE email IN ('e8p@test.dev', 'e8q@test.dev');

-- ------------------------------------------------------------------ JOB 1: expire postings
SET @expired_open = (SELECT COUNT(*) FROM job_postings WHERE closed_at IS NULL AND expiry_date < CURRENT_DATE);
SET @t = NOW(6);
CALL sp_job_expire_postings(@closed);
SELECT @expired_open AS x1_expired_but_open_before, @closed AS x1_closed,
       ROUND(TIMESTAMPDIFF(MICROSECOND, @t, NOW(6)) / 1000) AS x1_ms;
SELECT @closed = @expired_open AS x1_all_closed,
       NOT EXISTS (SELECT 1 FROM job_postings WHERE closed_at IS NULL AND expiry_date < CURRENT_DATE) AS x1_none_left;
CALL sp_job_expire_postings(@closed2);
SELECT @closed2 = 0 AS x2_second_run_changes_nothing;

-- ------------------------------------------------------------------ JOB 2: stale reminders
SET @expected = (SELECT COUNT(*)
                   FROM v_stale_applications s JOIN users u ON u.user_id = s.user_id
                  WHERE s.days_inactive >= 14 AND s.status_code <> 'ghosted'
                    AND u.is_active AND u.deleted_at IS NULL
                    AND NOT EXISTS (SELECT 1 FROM reminders r
                                     WHERE r.application_id = s.application_id AND r.completed_at IS NULL));
SET @t = NOW(6);
CALL sp_job_create_stale_reminders(14, @created);
SELECT @expected AS s1_expected, @created AS s1_created,
       ROUND(TIMESTAMPDIFF(MICROSECOND, @t, NOW(6)) / 1000) AS s1_ms;
SELECT @created = @expected AS s1_count_matches;
CALL sp_job_create_stale_reminders(14, @created2);
SELECT @created2 = 0 AS s2_no_duplicates_on_second_run;
SELECT COUNT(*) = 0 AS s3_none_for_ghosted
  FROM reminders r JOIN applications a ON a.application_id = r.application_id
 WHERE r.created_by = 'system' AND r.title LIKE 'No activity for %' AND a.status_id = 10;
SELECT COUNT(*) AS s4_reminders_now_overdue_shown_on_dashboards
  FROM v_reminders WHERE title LIKE 'No activity for %' AND reminder_state IN ('overdue','due_today');
SELECT 'S5 expect 5023 (threshold 0)' AS test;
CALL sp_job_create_stale_reminders(0, @x);

-- ------------------------------------------------------------------ JOB 3: purge
-- User P: account deleted 40 days ago (everything goes).
-- User Q: live, with one row of each kind on each side of the rules.
CALL sp_register_user('Purge P', 'e8p@test.dev', 'scrypt:32768:8:1$pppppppppppppppppppppp', @up);
CALL sp_register_user('Purge Q', 'e8q@test.dev', 'scrypt:32768:8:1$qqqqqqqqqqqqqqqqqqqqqq', @uq);
SET @j1 = (SELECT MIN(job_id) FROM job_postings WHERE closed_at IS NULL);
SET @j2 = (SELECT MIN(job_id) FROM job_postings WHERE closed_at IS NULL AND job_id > @j1);
SET @j3 = (SELECT MIN(job_id) FROM job_postings WHERE closed_at IS NULL AND job_id > @j2);
CALL sp_apply_to_job(@up, @j1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, @ap);
CALL sp_add_resume(@uq, 'Old CV',  'v1', 'q/old.pdf',  TRUE,  @r_old);
CALL sp_add_resume(@uq, 'Used CV', 'v1', 'q/used.pdf', FALSE, @r_used);
CALL sp_save_contact(@uq, NULL, NULL, 'Old contact',  NULL, NULL, NULL, NULL, NULL, @c_old);
CALL sp_save_contact(@uq, NULL, NULL, 'Referrer',     NULL, NULL, NULL, NULL, NULL, @c_ref);
CALL sp_apply_to_job(@uq, @j1, @r_used, NULL, @c_ref, NULL, NULL, NULL, NULL, @q_live);
-- (explicit resume: with NULL the default, Old CV, would be used and so correctly kept)
CALL sp_apply_to_job(@uq, @j2, @r_used, NULL, NULL, NULL, NULL, NULL, NULL, @q_old);
CALL sp_apply_to_job(@uq, @j3, @r_used, NULL, NULL, NULL, NULL, NULL, NULL, @q_recent);
SET @p_history = (SELECT COUNT(*) FROM application_status_history WHERE application_id = @q_old);

-- Simulate the passage of time on the soft-delete stamps.
UPDATE users        SET deleted_at = NOW() - INTERVAL 40 DAY, is_active = FALSE WHERE user_id = @up;
UPDATE applications SET deleted_at = NOW() - INTERVAL 40 DAY WHERE application_id = @q_old;
UPDATE applications SET deleted_at = NOW() - INTERVAL 5 DAY  WHERE application_id = @q_recent;
UPDATE contacts     SET deleted_at = NOW() - INTERVAL 40 DAY WHERE contact_id IN (@c_old, @c_ref);
UPDATE resumes      SET deleted_at = NOW() - INTERVAL 40 DAY, is_default = FALSE WHERE resume_id IN (@r_old, @r_used);

SELECT 'P0 expect 5023 (grace period below 7 days)' AS test;
CALL sp_job_purge_soft_deleted(3, @u, @a, @c, @r);

SET @t = NOW(6);
CALL sp_job_purge_soft_deleted(30, @u, @a, @c, @r);
SELECT @u AS p1_users, @a AS p1_applications, @c AS p1_contacts, @r AS p1_resumes,
       ROUND(TIMESTAMPDIFF(MICROSECOND, @t, NOW(6)) / 1000) AS p1_ms;
SELECT NOT EXISTS (SELECT 1 FROM users WHERE user_id = @up)                AS p1_deleted_account_erased,
       NOT EXISTS (SELECT 1 FROM applications WHERE application_id = @ap)  AS p1_its_application_gone_by_cascade,
       NOT EXISTS (SELECT 1 FROM applications WHERE application_id = @q_old) AS p1_old_application_erased,
       @p_history > 0 AND NOT EXISTS (SELECT 1 FROM application_status_history
                                       WHERE application_id = @q_old) AS p1_its_history_gone_by_cascade,
       EXISTS (SELECT 1 FROM applications WHERE application_id = @q_recent) AS p1_recent_delete_kept_for_undo,
       EXISTS (SELECT 1 FROM applications WHERE application_id = @q_live)   AS p1_live_application_kept;
SELECT NOT EXISTS (SELECT 1 FROM contacts WHERE contact_id = @c_old) AS p2_unused_contact_erased,
       EXISTS     (SELECT 1 FROM contacts WHERE contact_id = @c_ref) AS p2_referral_contact_kept,
       NOT EXISTS (SELECT 1 FROM resumes  WHERE resume_id = @r_old)  AS p2_unused_resume_erased,
       EXISTS     (SELECT 1 FROM resumes  WHERE resume_id = @r_used) AS p2_resume_used_by_application_kept;
SELECT COUNT(*) >= 2 AND MAX(actor_user_id) IS NULL AS p3_purge_audited_as_system
  FROM audit_log
 WHERE action = 'DELETE'
   AND ((table_name = 'users' AND row_pk = @up) OR (table_name = 'applications' AND row_pk = @q_old));
CALL sp_job_purge_soft_deleted(30, @u2, @a2, @c2, @r2);
SELECT @u2 + @a2 + @c2 + @r2 = 0 AS p4_second_run_changes_nothing;

-- ------------------------------------------------------------------ fallback
SELECT 'F1 expect OK (fallback: one summary row)' AS test;
CALL sp_run_housekeeping();

SELECT COUNT(*) = 0 AS consistency_check_empty FROM v_status_consistency_check;
DELETE FROM users WHERE email IN ('e8p@test.dev', 'e8q@test.dev');
