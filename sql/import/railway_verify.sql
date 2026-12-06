-- Run after import_3 on the shared database. Read-only.
SELECT 'job_postings (incl. 200 demo)' AS what, COUNT(*) AS n FROM job_postings
UNION ALL SELECT 'companies', COUNT(*) FROM companies
UNION ALL SELECT 'locations', COUNT(*) FROM locations
UNION ALL SELECT 'skills', COUNT(*) FROM skills
UNION ALL SELECT 'job_skills', COUNT(*) FROM job_skills;
SELECT table_name, ROUND((data_length + index_length) / 1048576) AS mb
  FROM information_schema.tables WHERE table_schema = DATABASE() ORDER BY mb DESC LIMIT 8;
SELECT ROUND(SUM(data_length + index_length) / 1048576) AS total_mb
  FROM information_schema.tables WHERE table_schema = DATABASE();
