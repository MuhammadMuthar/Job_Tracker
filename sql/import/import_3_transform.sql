-- =============================================================================
--  Deliverable 10 · CSV import, step 3 of 3: clean, deduplicate and map the
--  staging rows onto the normalised tables
-- -----------------------------------------------------------------------------
--  Run after step 2 (LOAD DATA or import_csv.py), as the owner account:
--    mysql -h <host> -P <port> -u <owner> -p --ssl-mode=REQUIRED <db> < import_3_transform.sql
--
--  WHAT HAPPENS TO THE MESSY DATA
--    location   "Toronto, Ontario, Canada" / "New York, NY" / "United Kingdom"
--               -> city, state_region, country (from search_country) -> one row
--               per place in `locations` (UNIQUE country, region, city).
--    company    "Google LLC", "Google, Inc.", "google" -> ONE company through the
--               generated name_normalized key (Deliverable 2, D3).
--    skills     "SQL, Python, Excel" -> one `job_skills` row per skill (1NF).
--               Free-text skills are noisy (typos, sentences); only skills that
--               at least p_min_skill_postings postings list become `skills`.
--    job_level  "Mid senior" -> experience_levels 4, "Associate" -> 3 ...
--    job_type   "Onsite" / "Hybrid" / "Remote" -> work_modes 1 / 2 / 3.
--    salary     optional columns of other datasets: numbers only, currency and
--               pay period must be known, min <= max; otherwise left NULL.
--    rows       without a company, a job id, a title or a valid date are
--               SKIPPED and counted (the report shows how many and why).
--
--  IDEMPOTENT: postings are matched on UNIQUE (platform_id, external_ref), so a
--  second run, or a newer CSV, updates postings instead of duplicating them.
--  Work is done in batches of p_batch staging rows with a COMMIT after each,
--  so the 1.3M-row import never holds one giant transaction.
--
--  DATE SHIFT (p_shift_dates): the Kaggle snapshot is from January 2024, so
--  every posting would already be past its 30-day expiry and the job board
--  would be empty. With TRUE, all dates move forward by the same number of days
--  so the newest posting is dated today; the gaps between postings are kept.
--  This is a DEMO choice and the report prints the shift. Use FALSE for analysis
--  of the real dates.
-- =============================================================================

SET NAMES utf8mb4;

DROP PROCEDURE IF EXISTS sp_import_from_staging;

DELIMITER $$

CREATE PROCEDURE sp_import_from_staging(IN p_batch              INT UNSIGNED,
                                        IN p_min_skill_postings INT UNSIGNED,
                                        IN p_shift_dates        BOOLEAN)
MODIFIES SQL DATA
BEGIN
    DECLARE v_platform    SMALLINT UNSIGNED;
    DECLARE v_from        INT UNSIGNED;
    DECLARE v_max         INT UNSIGNED;
    DECLARE v_shift       INT DEFAULT 0;
    DECLARE v_started     DATETIME(3) DEFAULT NOW(3);
    DECLARE v_locations   INT DEFAULT 0;
    DECLARE v_companies   INT DEFAULT 0;
    DECLARE v_skills      INT DEFAULT 0;
    DECLARE v_affected    INT DEFAULT 0;     -- ON DUPLICATE KEY: 1 per insert, 2 per update
    DECLARE v_job_skills  INT DEFAULT 0;
    DECLARE v_before      INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_batch = COALESCE(NULLIF(p_batch, 0), 50000);
    SET p_min_skill_postings = COALESCE(p_min_skill_postings, 20);

    -- ---------------------------------------------------------------- platform
    INSERT IGNORE INTO platforms (name, base_url) VALUES ('LinkedIn', 'https://www.linkedin.com');
    SET v_platform = (SELECT platform_id FROM platforms WHERE name = 'LinkedIn');

    IF p_shift_dates THEN
        SET v_shift = COALESCE((SELECT DATEDIFF(CURRENT_DATE, MAX(CAST(LEFT(first_seen, 10) AS DATE)))
                                  FROM stg_job_postings
                                 WHERE REGEXP_LIKE(first_seen, '^[0-9]{4}-[0-9]{2}-[0-9]{2}')), 0);
    END IF;

    SELECT MIN(stg_id), MAX(stg_id) INTO v_from, v_max FROM stg_job_postings;

    -- ---------------------------------------------------------------- 1. locations
    -- Parse each staging row in batches, then insert the distinct places once.
    WHILE v_from <= v_max DO
        START TRANSACTION;
            UPDATE stg_job_postings p
              JOIN countries c ON c.name = TRIM(p.search_country)
               SET p.loc_country = c.country_code,
                   p.loc_city = LEFT(CASE
                       WHEN TRIM(SUBSTRING_INDEX(p.job_location, ',', 1)) IN ('', c.name)
                           THEN TRIM(p.search_city)
                       ELSE TRIM(SUBSTRING_INDEX(p.job_location, ',', 1)) END, 120),
                   p.loc_state = LEFT(CASE
                       WHEN CHAR_LENGTH(p.job_location) - CHAR_LENGTH(REPLACE(p.job_location, ',', '')) >= 2
                           THEN TRIM(SUBSTRING_INDEX(SUBSTRING_INDEX(p.job_location, ',', 2), ',', -1))
                       WHEN CHAR_LENGTH(p.job_location) - CHAR_LENGTH(REPLACE(p.job_location, ',', '')) = 1
                            AND TRIM(SUBSTRING_INDEX(p.job_location, ',', -1)) <> c.name
                           THEN TRIM(SUBSTRING_INDEX(p.job_location, ',', -1))
                       ELSE '' END, 120)
             WHERE p.stg_id BETWEEN v_from AND v_from + p_batch - 1;
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;

    SET v_before = (SELECT COUNT(*) FROM locations);
    INSERT IGNORE INTO locations (city, state_region, country_code)
    SELECT DISTINCT loc_city, loc_state, loc_country
      FROM stg_job_postings
     WHERE loc_country IS NOT NULL AND COALESCE(loc_city, '') <> '';
    SET v_locations = (SELECT COUNT(*) FROM locations) - v_before;

    -- ---------------------------------------------------------------- 2. companies
    -- One row per normalised name. "Acme Inc.", "ACME, Inc" and "acme" are one
    -- company; its display name is the spelling most postings use.
    SET v_before = (SELECT COUNT(*) FROM companies);
    INSERT IGNORE INTO companies (name)
    SELECT spelling
      FROM (SELECT company_norm,
                   LEFT(TRIM(company), 255) AS spelling,
                   ROW_NUMBER() OVER (PARTITION BY company_norm
                                      ORDER BY COUNT(*) DESC, LEFT(TRIM(company), 255)) AS rn
              FROM stg_job_postings
             WHERE company_norm <> ''
             GROUP BY company_norm, LEFT(TRIM(company), 255)) AS ranked
     WHERE rn = 1;
    SET v_companies = (SELECT COUNT(*) FROM companies) - v_before;

    SELECT MIN(stg_id) INTO v_from FROM stg_job_postings;
    WHILE v_from <= v_max DO
        START TRANSACTION;
            UPDATE stg_job_postings p
              JOIN companies co ON co.name_normalized = p.company_norm
              LEFT JOIN locations l ON l.country_code = p.loc_country
                                   AND l.state_region = p.loc_state
                                   AND l.city         = p.loc_city
               SET p.company_id  = co.company_id,
                   p.location_id = l.location_id
             WHERE p.stg_id BETWEEN v_from AND v_from + p_batch - 1;
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;

    -- ---------------------------------------------------------------- 3. skill vocabulary
    -- "SQL, Python" -> ["SQL","Python"]: control characters become spaces and
    -- backslashes and quotes are escaped first, so the JSON is always valid.
    TRUNCATE TABLE stg_skill_counts;
    SELECT MIN(stg_id), MAX(stg_id) INTO v_from, v_max FROM stg_job_skills;
    WHILE v_from <= v_max DO
        START TRANSACTION;
            INSERT INTO stg_skill_counts (skill_name, postings)
            SELECT x.skill, x.n
              FROM (SELECT TRIM(jt.skill) AS skill, COUNT(*) AS n
                      FROM stg_job_skills s,
                           JSON_TABLE(
                               CONCAT('["', REPLACE(REPLACE(REPLACE(
                                   REGEXP_REPLACE(COALESCE(s.job_skills, ''), '[[:cntrl:]]', ' '),
                                   '\\', '\\\\'), '"', '\\"'), ',', '","'), '"]'),
                               '$[*]' COLUMNS (skill VARCHAR(1000) PATH '$')) AS jt
                     WHERE s.stg_id BETWEEN v_from AND v_from + p_batch - 1
                       AND CHAR_LENGTH(TRIM(jt.skill)) BETWEEN 1 AND 100
                     GROUP BY TRIM(jt.skill)) AS x
            ON DUPLICATE KEY UPDATE postings = stg_skill_counts.postings + x.n;
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;

    SET v_before = (SELECT COUNT(*) FROM skills);
    INSERT IGNORE INTO skills (name)
    SELECT skill_name FROM stg_skill_counts WHERE postings >= p_min_skill_postings;
    SET v_skills = (SELECT COUNT(*) FROM skills) - v_before;

    -- ---------------------------------------------------------------- 4. postings
    SELECT MIN(stg_id), MAX(stg_id) INTO v_from, v_max FROM stg_job_postings;
    WHILE v_from <= v_max DO
        START TRANSACTION;
            INSERT INTO job_postings
                   (company_id, location_id, platform_id, external_ref, title, description,
                    employment_type_id, work_mode_id, experience_level_id,
                    salary_min, salary_max, currency_code, pay_period_id,
                    posted_date, expiry_date, source_url)
            -- MySQL allows a row alias after INSERT ... SELECT only on a derived table
            SELECT * FROM (
            SELECT p.company_id AS company_id,
                   p.location_id AS location_id,
                   v_platform AS platform_id,
                   p.external_ref AS external_ref,
                   LEFT(TRIM(p.job_title), 255) AS title,
                   sm.job_summary AS description,
                   et.employment_type_id AS employment_type_id,
                   CASE LOWER(TRIM(p.job_type))
                       WHEN 'onsite'  THEN 1 WHEN 'on-site' THEN 1
                       WHEN 'hybrid'  THEN 2
                       WHEN 'remote'  THEN 3 END AS work_mode_id,
                   CASE LOWER(TRIM(p.job_level))
                       WHEN 'internship' THEN 1
                       WHEN 'entry level' THEN 2 WHEN 'entry' THEN 2
                       WHEN 'associate' THEN 3
                       WHEN 'mid senior' THEN 4 WHEN 'mid-senior level' THEN 4
                       WHEN 'director' THEN 5
                       WHEN 'executive' THEN 6 END AS experience_level_id,
                   IF(cur.currency_code IS NOT NULL AND pp.pay_period_id IS NOT NULL,
                      LEAST(x.smin, COALESCE(x.smax, x.smin)), NULL) AS salary_min,
                   IF(cur.currency_code IS NOT NULL AND pp.pay_period_id IS NOT NULL,
                      GREATEST(COALESCE(x.smin, x.smax), x.smax), NULL) AS salary_max,
                   IF(cur.currency_code IS NOT NULL AND pp.pay_period_id IS NOT NULL
                      AND (x.smin IS NOT NULL OR x.smax IS NOT NULL), cur.currency_code, NULL) AS currency_code,
                   IF(cur.currency_code IS NOT NULL AND pp.pay_period_id IS NOT NULL
                      AND (x.smin IS NOT NULL OR x.smax IS NOT NULL), pp.pay_period_id, NULL) AS pay_period_id,
                   x.posted + INTERVAL v_shift DAY AS posted_date,
                   x.posted + INTERVAL v_shift + 30 DAY AS expiry_date,
                   IF(p.job_link REGEXP '^https?://', LEFT(p.job_link, 2048), NULL) AS source_url
              FROM stg_job_postings p
              JOIN LATERAL (
                   SELECT CASE WHEN REGEXP_LIKE(p.first_seen, '^[0-9]{4}-[0-9]{2}-[0-9]{2}')
                               THEN CAST(LEFT(p.first_seen, 10) AS DATE) END       AS posted,
                          CASE WHEN REGEXP_LIKE(TRIM(p.salary_min), '^[0-9]{1,10}(\\.[0-9]{1,2})?$')
                               THEN CAST(TRIM(p.salary_min) AS DECIMAL(12,2)) END  AS smin,
                          CASE WHEN REGEXP_LIKE(TRIM(p.salary_max), '^[0-9]{1,10}(\\.[0-9]{1,2})?$')
                               THEN CAST(TRIM(p.salary_max) AS DECIMAL(12,2)) END  AS smax
                   ) AS x ON TRUE
              LEFT JOIN stg_job_summary  sm  ON sm.external_ref = p.external_ref
              LEFT JOIN currencies       cur ON cur.currency_code = UPPER(TRIM(p.currency))
              LEFT JOIN pay_periods      pp  ON pp.code = LOWER(TRIM(p.pay_period))
              LEFT JOIN employment_types et  ON et.label = TRIM(p.employment_type)
                                             OR et.code  = LOWER(REPLACE(TRIM(p.employment_type), '-', '_'))
             WHERE p.stg_id BETWEEN v_from AND v_from + p_batch - 1
               AND p.company_id IS NOT NULL
               AND p.external_ref IS NOT NULL
               AND CHAR_LENGTH(TRIM(p.job_title)) > 0
               AND x.posted IS NOT NULL
            ) AS new_row
            ON DUPLICATE KEY UPDATE
                   company_id          = new_row.company_id,
                   location_id         = new_row.location_id,
                   title               = new_row.title,
                   description         = COALESCE(new_row.description, job_postings.description),
                   work_mode_id        = new_row.work_mode_id,
                   experience_level_id = new_row.experience_level_id,
                   posted_date         = new_row.posted_date,
                   expiry_date         = new_row.expiry_date,
                   source_url          = new_row.source_url;
            SET v_affected = v_affected + ROW_COUNT();
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;

    -- ---------------------------------------------------------------- 5. job_skills
    -- Every listed skill is stored as REQUIRED: the dataset does not say which
    -- are optional (see the notes, 10.4).
    SET v_before = (SELECT COUNT(*) FROM job_skills);
    SELECT MIN(stg_id), MAX(stg_id) INTO v_from, v_max FROM stg_job_skills;
    WHILE v_from <= v_max DO
        START TRANSACTION;
            INSERT IGNORE INTO job_skills (job_id, skill_id, is_required)
            SELECT jp.job_id, sk.skill_id, TRUE
              FROM stg_job_skills s
              JOIN job_postings jp ON jp.platform_id  = v_platform
                                  AND jp.external_ref = s.external_ref,
                   JSON_TABLE(
                       CONCAT('["', REPLACE(REPLACE(REPLACE(
                           REGEXP_REPLACE(COALESCE(s.job_skills, ''), '[[:cntrl:]]', ' '),
                           '\\', '\\\\'), '"', '\\"'), ',', '","'), '"]'),
                       '$[*]' COLUMNS (skill VARCHAR(1000) PATH '$')) AS jt
              JOIN skills sk ON sk.name = TRIM(jt.skill)
             WHERE s.stg_id BETWEEN v_from AND v_from + p_batch - 1
               AND CHAR_LENGTH(TRIM(jt.skill)) BETWEEN 1 AND 100;
        COMMIT;
        SET v_from = v_from + p_batch;
    END WHILE;
    SET v_job_skills = (SELECT COUNT(*) FROM job_skills) - v_before;

    -- ---------------------------------------------------------------- report
    SELECT (SELECT COUNT(*) FROM stg_job_postings)                         AS staging_rows,
           (SELECT COUNT(*) FROM stg_job_postings WHERE company_id IS NULL) AS skipped_no_company,
           (SELECT COUNT(*) FROM stg_job_postings WHERE external_ref IS NULL) AS skipped_no_job_id,
           (SELECT COUNT(*) FROM stg_job_postings
             WHERE first_seen IS NULL
                OR NOT REGEXP_LIKE(first_seen, '^[0-9]{4}-[0-9]{2}-[0-9]{2}'))  AS skipped_bad_date,
           (SELECT COUNT(*) FROM stg_job_postings WHERE loc_country IS NULL) AS rows_unknown_country,
           (SELECT COUNT(*) FROM job_postings WHERE platform_id = v_platform) AS linkedin_postings_now,
           v_affected                                                      AS rows_inserted_or_updated_x,
           v_locations                                                     AS new_locations,
           v_companies                                                     AS new_companies,
           (SELECT COUNT(*) FROM stg_skill_counts)                         AS distinct_skill_texts,
           v_skills                                                        AS new_skills_kept,
           v_job_skills                                                    AS new_job_skill_rows,
           v_shift                                                         AS dates_shifted_by_days,
           ROUND(TIMESTAMPDIFF(MICROSECOND, v_started, NOW(3)) / 1000000, 1) AS seconds;
END$$

DELIMITER ;

-- Batch size 50,000 staging rows; keep skills listed by 20+ postings; shift
-- dates for the demo (set the last argument to FALSE to keep the real dates).
CALL sp_import_from_staging(50000, 20, TRUE);

-- New statistics for the optimizer after a bulk change.
ANALYZE TABLE locations, companies, skills, job_postings, job_skills;

DROP PROCEDURE sp_import_from_staging;

-- When the report looks right, free the space (about 1-2 GB for the full file):
--   DROP TABLE stg_skill_counts, stg_job_summary, stg_job_skills, stg_job_postings;
