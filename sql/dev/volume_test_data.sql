-- =============================================================================
--  DEV FIXTURE ONLY (not the seed data of Deliverable 10).
--  Synthetic volume data used to test indexes and views: 200k postings,
--  1M job_skills rows, 500 users, 20k applications with CONSISTENT status
--  histories, interviews, offers, reminders. Run on an EMPTY schema after
--  01_schema.sql, 02_indexes.sql and 03_views.sql and BEFORE 04_triggers.sql:
--  it writes status history directly, which the triggers (rightly) refuse.
--  Takes about 1-2 minutes.
--  Afterwards: SELECT * FROM v_status_consistency_check;  -- must be empty
-- =============================================================================
SET SESSION cte_max_recursion_depth = 1000000;
INSERT INTO industries (name) VALUES ('Software'),('Banking'),('Telecom'),('Healthcare'),('Education');
INSERT INTO locations (city,state_region,country_code)
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<200) SELECT CONCAT('City',i), CONCAT('Region',i%10), ELT(1+i%4,'PK','US','GB','AE') FROM n;
INSERT INTO companies (name, industry_id, hq_location_id)
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<2000) SELECT CONCAT('Company ',i), 1+i%5, 1+i%200 FROM n;
INSERT INTO platforms (name) VALUES ('LinkedIn'),('Indeed'),('Rozee');
INSERT INTO skills (name, skill_category_id)
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<3000) SELECT CONCAT('skill',i), 1+i%10 FROM n;
INSERT INTO job_postings (company_id,location_id,platform_id,external_ref,title,description,employment_type_id,work_mode_id,experience_level_id,salary_min,salary_max,currency_code,pay_period_id,posted_date,expiry_date,closed_at)
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<200000)
SELECT 1+i%2000, 1+i%200, 1+i%3, CONCAT('X',i),
  CONCAT(ELT(1+i%4,'Senior','Junior','Lead','Associate'),' ',ELT(1+(i DIV 4)%5,'Database Engineer','Data Analyst','Backend Developer','DevOps Engineer','QA Engineer')),
  'We are hiring.', 1+i%7, 1+i%3, 1+i%6,
  IF(i%3=0,NULL,30000+i%50000), IF(i%3=0,NULL,90000+i%50000), IF(i%3=0,NULL,ELT(1+i%2,'USD','PKR')), IF(i%3=0,NULL,ELT(1+i%2,6,5)),
  DATE_SUB(CURRENT_DATE, INTERVAL i%400 DAY), DATE_ADD(DATE_SUB(CURRENT_DATE, INTERVAL i%400 DAY), INTERVAL 30 DAY),
  IF(i%400 > 60, NOW(), NULL)
FROM n;
INSERT INTO job_skills (job_id, skill_id, is_required)
WITH RECURSIVE n AS (SELECT 0 k UNION ALL SELECT k+1 FROM n WHERE k<4)
SELECT j.job_id, 1 + (j.job_id*7 + n.k*613) % 3000, n.k<2 FROM job_postings j CROSS JOIN n;
INSERT INTO users (full_name,email,password_hash)
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<500) SELECT CONCAT('User ',i), CONCAT('u',i,'@example.com'), 'scrypt:32768:8:1$abcdefghijklmnopqrstuv' FROM n;
INSERT INTO resumes (user_id,title,version_label,file_path,is_default)
SELECT user_id, 'Backend CV', 'v1', CONCAT('u',user_id,'/a.pdf'), 1 FROM users UNION ALL
SELECT user_id, 'Data CV', 'v2', CONCAT('u',user_id,'/b.pdf'), 0 FROM users;
INSERT INTO user_skills (user_id, skill_id, proficiency)
WITH RECURSIVE n AS (SELECT 0 k UNION ALL SELECT k+1 FROM n WHERE k<199)
SELECT u.user_id, 1 + (u.user_id*31 + n.k*15) % 3000, 1 + n.k%5 FROM users u CROSS JOIN n;
INSERT INTO contacts (user_id, full_name, email, company_id) SELECT u.user_id, CONCAT('Contact ',u.user_id,'-',n.k), CONCAT('c',u.user_id,'_',n.k,'@x.com'), n.k FROM users u CROSS JOIN (SELECT 1 k UNION SELECT 2 UNION SELECT 3) n;
-- status paths
CREATE TABLE tmp_path (path_id INT, step INT, to_status INT, PRIMARY KEY(path_id, step));
INSERT INTO tmp_path VALUES (1,1,1),(2,1,1),(2,2,2),(3,1,1),(3,2,2),(3,3,4),(4,1,1),(4,2,8),(5,1,1),(5,2,2),(5,3,4),(5,4,8),
 (6,1,1),(6,2,10),(7,1,1),(7,2,2),(7,3,4),(7,4,5),(8,1,1),(8,2,2),(8,3,4),(8,4,5),(8,5,6);
CREATE TABLE tmp_app_src (i INT PRIMARY KEY, user_id INT, job_id INT, path_id INT, applied_date DATE) AS
WITH RECURSIVE n AS (SELECT 1 i UNION ALL SELECT i+1 FROM n WHERE i<20000)
SELECT i, 1+i%500 AS user_id, 1+(i*37)%200000 AS job_id, 1+(i DIV 500)%8 AS path_id, DATE_SUB(CURRENT_DATE, INTERVAL (i*7)%120 + 26 DAY) AS applied_date FROM n;
INSERT INTO applications (application_id,user_id,job_id,resume_id,status_id,channel_id,applied_date,created_at,updated_at)
SELECT s.i, s.user_id, s.job_id, (s.user_id*2-1) + (s.i%2), (SELECT p.to_status FROM tmp_path p WHERE p.path_id=s.path_id ORDER BY step DESC LIMIT 1),
       1+s.i%6, s.applied_date, s.applied_date,
       DATE_ADD(s.applied_date, INTERVAL ((SELECT MAX(step) FROM tmp_path p WHERE p.path_id=s.path_id)-1)*5 DAY)
FROM tmp_app_src s;
INSERT INTO application_status_history (application_id, from_status_id, to_status_id, changed_at)
SELECT s.i, (SELECT p0.to_status FROM tmp_path p0 WHERE p0.path_id=p.path_id AND p0.step=p.step-1), p.to_status,
       DATE_ADD(s.applied_date, INTERVAL (p.step-1)*5 DAY)
FROM tmp_app_src s JOIN tmp_path p ON p.path_id=s.path_id ORDER BY s.i, p.step;
INSERT INTO interviews (application_id, round_no, interview_type_id, mode, scheduled_at, outcome)
SELECT a.application_id, 1, 2, 'video', DATE_ADD(a.applied_date, INTERVAL 12 DAY), IF(DATE_ADD(a.applied_date, INTERVAL 12 DAY) < NOW(), 'passed', 'pending')
FROM applications a JOIN tmp_app_src s ON s.i=a.application_id WHERE s.path_id IN (3,5,7,8);
INSERT INTO interviews (application_id, round_no, interview_type_id, mode, scheduled_at)
SELECT a.application_id, 2, 5, 'onsite', DATE_ADD(DATE(NOW()), INTERVAL 1 + a.application_id%10 DAY) + INTERVAL 10 HOUR
FROM applications a JOIN tmp_app_src s ON s.i=a.application_id WHERE s.path_id = 3;
INSERT INTO interview_contacts (interview_id, contact_id)
SELECT i.interview_id, (SELECT MIN(contact_id) FROM contacts c WHERE c.user_id=a.user_id) FROM interviews i JOIN applications a USING (application_id);
INSERT INTO offers (application_id, base_salary, currency_code, pay_period_id, signing_bonus, annual_bonus_pct, received_date, response_deadline)
SELECT a.application_id, IF(a.application_id%2=0, 250000, 95000), IF(a.application_id%2=0,'PKR','USD'), IF(a.application_id%2=0,5,6), IF(a.application_id%3=0,5000,NULL), 10,
       DATE_ADD(a.applied_date, INTERVAL 15 DAY), DATE_ADD(a.applied_date, INTERVAL 25 DAY)
FROM applications a JOIN tmp_app_src s ON s.i=a.application_id WHERE s.path_id IN (7,8);
INSERT INTO reminders (user_id, application_id, title, due_at, completed_at) SELECT user_id, application_id, 'Follow up', DATE_ADD(applied_date, INTERVAL 7 DAY), IF(application_id%3=0, DATE_ADD(applied_date, INTERVAL 7 DAY), NULL) FROM applications;
INSERT INTO reminders (user_id, title, due_at) SELECT user_id, 'Update LinkedIn', NOW() + INTERVAL 2 DAY FROM users;
INSERT INTO saved_jobs (user_id, job_id) SELECT u.user_id, 1000+u.user_id FROM users u;
UPDATE applications SET deleted_at = NOW() WHERE application_id = 7;
ANALYZE TABLE job_postings, job_skills, applications, application_status_history, interviews, reminders, contacts, users, user_skills;
DROP TABLE tmp_path, tmp_app_src;
