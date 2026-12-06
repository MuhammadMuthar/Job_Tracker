-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 10 · CSV import, step 1 of 3: staging tables
-- -----------------------------------------------------------------------------
--  SOURCE: Kaggle "1.3M LinkedIn Jobs & Skills (2024)", three CSV files joined
--  by job_link:
--    linkedin_job_postings.csv  job_link, last_processed_time, got_summary,
--                               got_ner, is_being_worked, job_title, company,
--                               job_location, first_seen, search_city,
--                               search_country, search_position, job_level, job_type
--    job_skills.csv             job_link, job_skills   ("SQL, Python, Excel, ...")
--    job_summary.csv            job_link, job_summary  (long, quoted, multi-line)
--  A different job CSV only needs a different column list in step 2 (or in
--  import_csv.py): the staging tables below are a CANONICAL shape that also has
--  the optional salary and employment-type columns other datasets carry.
--
--  ORDER (see 10_seed_and_import_notes.md):
--    01_schema -> import_1 -> import_2 (or import_csv.py) -> import_3
--    -> 02_indexes -> 03 ... 07 -> 08_seed
--  Loading BEFORE 02_indexes means the FULLTEXT and other secondary indexes are
--  built once over the loaded data instead of being updated on every row.
--  The import also works later on a fully built database (a re-import or a
--  newer CSV), just more slowly.
--
--  Staging tables are a landing area only: no FKs, no CHECKs, nothing the app
--  reads (that is why the normalisation proof leaves them out). Every staging
--  table has a primary key because managed hosts run sql_require_primary_key.
-- =============================================================================

SET NAMES utf8mb4;

DROP TABLE IF EXISTS stg_skill_counts;
DROP TABLE IF EXISTS stg_job_summary;
DROP TABLE IF EXISTS stg_job_skills;
DROP TABLE IF EXISTS stg_job_postings;

CREATE TABLE stg_job_postings (
    stg_id           INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    job_link         VARCHAR(1000) NULL,
    job_title        VARCHAR(1000) NULL,
    company          VARCHAR(1000) NULL,
    job_location     VARCHAR(500)  NULL,
    first_seen       VARCHAR(40)   NULL,     -- kept as text: bad dates are counted, not fatal
    search_city      VARCHAR(200)  NULL,
    search_country   VARCHAR(200)  NULL,
    job_level        VARCHAR(100)  NULL,
    job_type         VARCHAR(100)  NULL,     -- LinkedIn: Onsite / Hybrid / Remote
    -- optional columns of other job datasets (NULL for the LinkedIn 1.3M file)
    employment_type  VARCHAR(100)  NULL,
    salary_min       VARCHAR(40)   NULL,
    salary_max       VARCHAR(40)   NULL,
    currency         VARCHAR(10)   NULL,
    pay_period       VARCHAR(40)   NULL,
    -- the posting's id on LinkedIn: the digits at the end of the link
    external_ref     VARCHAR(30) GENERATED ALWAYS AS
                         (REGEXP_SUBSTR(job_link, '[0-9]+(?=/?(\\?.*)?$)')) STORED,
    -- EXACTLY the expression of companies.name_normalized, so a staging row
    -- finds its company through the same UNIQUE dedupe key
    company_norm     VARCHAR(255) GENERATED ALWAYS AS (
        TRIM(REGEXP_REPLACE(
            REGEXP_REPLACE(
                REGEXP_REPLACE(LOWER(LEFT(TRIM(company), 255)), '[[:punct:]]+', ' '),
                '\\b(inc|incorporated|llc|ltd|limited|corp|corporation|co|plc|gmbh|pvt|private|pte|sa|ag)\\b', ' '),
            '[[:space:]]+', ' '))
    ) STORED,
    -- filled by import_3
    loc_city         VARCHAR(120)  NULL,
    loc_state        VARCHAR(120)  NULL,
    loc_country      CHAR(2)       NULL,
    location_id      INT UNSIGNED  NULL,
    company_id       INT UNSIGNED  NULL,
    CONSTRAINT pk_stg_job_postings PRIMARY KEY (stg_id),
    INDEX ix_stg_job_postings_ref (external_ref),
    INDEX ix_stg_job_postings_company (company_norm)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE stg_job_skills (
    stg_id        INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    job_link      VARCHAR(1000) NULL,
    job_skills    TEXT          NULL,
    external_ref  VARCHAR(30) GENERATED ALWAYS AS
                      (REGEXP_SUBSTR(job_link, '[0-9]+(?=/?(\\?.*)?$)')) STORED,
    CONSTRAINT pk_stg_job_skills PRIMARY KEY (stg_id),
    INDEX ix_stg_job_skills_ref (external_ref)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE stg_job_summary (
    stg_id        INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    job_link      VARCHAR(1000) NULL,
    job_summary   MEDIUMTEXT    NULL,
    external_ref  VARCHAR(30) GENERATED ALWAYS AS
                      (REGEXP_SUBSTR(job_link, '[0-9]+(?=/?(\\?.*)?$)')) STORED,
    CONSTRAINT pk_stg_job_summary PRIMARY KEY (stg_id),
    INDEX ix_stg_job_summary_ref (external_ref)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Skill vocabulary with the number of postings that list each skill; import_3
-- keeps only skills listed by enough postings (free-text skills are very noisy).
CREATE TABLE stg_skill_counts (
    skill_name  VARCHAR(100) NOT NULL,
    postings    INT UNSIGNED NOT NULL,
    CONSTRAINT pk_stg_skill_counts PRIMARY KEY (skill_name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;
