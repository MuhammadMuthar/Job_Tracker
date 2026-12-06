-- =============================================================================
--  Deliverable 10 · CSV import, step 2 of 3: load the CSV files into staging
-- -----------------------------------------------------------------------------
--  Run it FROM THE FOLDER THAT HOLDS THE THREE CSV FILES, with local_infile on
--  the client:
--    cd ~/Downloads/linkedin-jobs
--    mysql --local-infile=1 -h <host> -P <port> -u <owner> -p --ssl-mode=REQUIRED <db> \
--          < /path/to/sql/import/import_2_load_local.sql
--
--  LOAD DATA LOCAL INFILE (the client reads the file and streams it to the
--  server) is the only form a managed host allows: the server-side form
--  (LOAD DATA INFILE '/server/path') needs the FILE privilege, which no
--  managed host gives.
--  It also needs the SERVER variable local_infile = ON. If the host has it OFF
--  (error 3948 "Loading local data is disabled"), use the Python fallback,
--  which fills the same staging tables with batched INSERTs:
--    python import_csv.py --folder ~/Downloads/linkedin-jobs
--
--  CSV rules of these files: comma-separated, fields in double quotes when
--  they contain a comma, quote or line break, "" for a quote inside a field,
--  one header line. Line endings may be \n or \r\n: the \r is trimmed below.
-- =============================================================================

SET NAMES utf8mb4;

LOAD DATA LOCAL INFILE 'linkedin_job_postings.csv'
INTO TABLE stg_job_postings
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY ''
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(job_link, @last_processed_time, @got_summary, @got_ner, @is_being_worked,
 job_title, company, job_location, first_seen, search_city, search_country,
 @search_position, job_level, @job_type)
SET job_type = TRIM(TRAILING '\r' FROM @job_type);

LOAD DATA LOCAL INFILE 'job_skills.csv'
INTO TABLE stg_job_skills
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY ''
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(job_link, @job_skills)
SET job_skills = TRIM(TRAILING '\r' FROM @job_skills);

LOAD DATA LOCAL INFILE 'job_summary.csv'
INTO TABLE stg_job_summary
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"' ESCAPED BY ''
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(job_link, @job_summary)
SET job_summary = TRIM(TRAILING '\r' FROM @job_summary);

-- CHECK THE LINE ENDINGS. A file saved with Windows line endings (\r\n) makes
-- MySQL glue the lines after a quoted last field together: far fewer rows
-- load, and a field contains the next row's link. If either check below is
-- not 0, change LINES TERMINATED BY '\n' to '\r\n' for that file, re-run
-- import_1_staging.sql and this file. (import_csv.py handles both endings.)
SELECT (SELECT COUNT(*) FROM stg_job_postings) AS postings_loaded,
       (SELECT COUNT(*) FROM stg_job_skills)   AS skill_lists_loaded,
       (SELECT COUNT(*) FROM stg_job_summary)  AS summaries_loaded,
       (SELECT COUNT(*) FROM stg_job_skills
         WHERE job_skills LIKE '%linkedin.com/jobs/view/%')  AS skills_rows_glued_together,
       (SELECT COUNT(*) FROM stg_job_summary
         WHERE job_summary LIKE '%\nhttp%linkedin.com/jobs/view/%') AS summary_rows_glued_together;
