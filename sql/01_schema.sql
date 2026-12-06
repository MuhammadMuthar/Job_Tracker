-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220 Information Management System
--  Deliverable 3 · schema.sql  ·  MySQL 8.0 (InnoDB, utf8mb4)
-- -----------------------------------------------------------------------------
--  Run order:  01_schema.sql -> 02_indexes.sql -> 03_views.sql -> 04_triggers.sql
--              -> 05_routines.sql -> 06_events.sql -> 07_security.sql -> 08_seed.sql
--
--  HOW TO RUN (works on a local server AND on managed hosts such as Aiven/Railway)
--    mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < 01_schema.sql
--
--  The script deliberately does NOT contain CREATE DATABASE / USE:
--    * Managed hosts hand you a pre-created database (Aiven: `defaultdb`,
--      Railway: `railway`) and the default admin user may not be allowed to
--      create new ones. The target database is chosen on the command line.
--    * Locally, create it once first:
--        CREATE DATABASE job_tracker CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
--
--  MANAGED-HOST COMPATIBILITY (checked for every statement in this file)
--    * No SUPER-only statements: no SET GLOBAL, no DEFINER, no server-side files.
--    * Every table has a PRIMARY KEY, so it runs with sql_require_primary_key=ON
--      (Aiven enables this by default).
--    * Only session-level variables are touched (FOREIGN_KEY_CHECKS, time_zone).
--    * Character set / collation are set PER TABLE, so the result is identical
--      even if the host's database default is latin1 or utf8mb4_general_ci.
--
--  CONVENTIONS (justified in Deliverable 1, section 1.2)
--    * snake_case, plural table names; FK column = referenced PK name.
--    * *_at = DATETIME in UTC, *_date = DATE, is_* = BOOLEAN (TINYINT(1)).
--    * Constraint names: pk_ implicit, uq_<table>_<cols>, fk_<child>_<parent/role>,
--      chk_<table>_<rule>. Named constraints give readable error messages, which
--      the GUI shows to the user.
--    * ON UPDATE is RESTRICT everywhere (surrogate keys never change, and MySQL
--      forbids CHECK constraints on columns that have cascading FK actions).
--    * FK columns get their supporting index automatically from InnoDB; the
--      purpose-built composite / covering / FULLTEXT indexes are in 02_indexes.sql.
-- =============================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';                 -- all DATETIME defaults are stored as UTC
SET @OLD_FOREIGN_KEY_CHECKS = @@FOREIGN_KEY_CHECKS;
SET FOREIGN_KEY_CHECKS = 0;               -- allows the DROPs below in any order

-- -----------------------------------------------------------------------------
-- 0. Clean slate (re-runnable). Children first for readability, although with
--    FOREIGN_KEY_CHECKS = 0 the order does not matter.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS audit_log;
DROP TABLE IF EXISTS reminders;
DROP TABLE IF EXISTS offers;
DROP TABLE IF EXISTS interview_contacts;
DROP TABLE IF EXISTS interviews;
DROP TABLE IF EXISTS application_status_history;
DROP TABLE IF EXISTS applications;
DROP TABLE IF EXISTS contacts;
DROP TABLE IF EXISTS saved_jobs;
DROP TABLE IF EXISTS resumes;
DROP TABLE IF EXISTS user_skills;
DROP TABLE IF EXISTS user_preferences;
DROP TABLE IF EXISTS users;
DROP TABLE IF EXISTS job_skills;
DROP TABLE IF EXISTS skills;
DROP TABLE IF EXISTS job_postings;
DROP TABLE IF EXISTS platforms;
DROP TABLE IF EXISTS companies;
DROP TABLE IF EXISTS locations;
DROP TABLE IF EXISTS interview_types;
DROP TABLE IF EXISTS application_channels;
DROP TABLE IF EXISTS status_transitions;
DROP TABLE IF EXISTS application_statuses;
DROP TABLE IF EXISTS experience_levels;
DROP TABLE IF EXISTS work_modes;
DROP TABLE IF EXISTS employment_types;
DROP TABLE IF EXISTS skill_categories;
DROP TABLE IF EXISTS industries;
DROP TABLE IF EXISTS pay_periods;
DROP TABLE IF EXISTS currencies;
DROP TABLE IF EXISTS countries;

SET FOREIGN_KEY_CHECKS = 1;               -- every CREATE below is checked for real

-- =============================================================================
-- A. LOOKUP / REFERENCE TABLES (12)
--    Rule P2: a domain is a lookup table when it is shared by >1 table, has its
--    own attributes, or arrives from messy imported data; otherwise an ENUM.
-- =============================================================================

-- ISO 3166-1 alpha-2. Natural key: fixed-length standard code, no join needed to display.
CREATE TABLE countries (
    country_code  CHAR(2)      NOT NULL,
    name          VARCHAR(100) NOT NULL,
    CONSTRAINT pk_countries        PRIMARY KEY (country_code),
    CONSTRAINT uq_countries_name   UNIQUE (name),
    CONSTRAINT chk_countries_code  CHECK (REGEXP_LIKE(country_code, '^[A-Z]{2}$', 'c'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- ISO 4217. usd_rate = how many USD one unit is worth (snapshot; see D6).
CREATE TABLE currencies (
    currency_code  CHAR(3)        NOT NULL,
    name           VARCHAR(60)    NOT NULL,
    symbol         VARCHAR(8)     NULL,
    usd_rate       DECIMAL(18,8)  NULL,
    rate_as_of     DATE           NULL,
    CONSTRAINT pk_currencies       PRIMARY KEY (currency_code),
    CONSTRAINT chk_currencies_code CHECK (REGEXP_LIKE(currency_code, '^[A-Z]{3}$', 'c')),
    CONSTRAINT chk_currencies_rate CHECK (usd_rate IS NULL OR usd_rate > 0),
    -- a rate without a date would be unverifiable
    CONSTRAINT chk_currencies_rate_dated CHECK ((usd_rate IS NULL) = (rate_as_of IS NULL))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- annual_multiplier converts any pay figure to a yearly figure for fair comparison.
CREATE TABLE pay_periods (
    pay_period_id      TINYINT UNSIGNED NOT NULL,
    code               VARCHAR(20)      NOT NULL,
    label              VARCHAR(40)      NOT NULL,
    annual_multiplier  DECIMAL(8,2)     NOT NULL,
    CONSTRAINT pk_pay_periods            PRIMARY KEY (pay_period_id),
    CONSTRAINT uq_pay_periods_code       UNIQUE (code),
    CONSTRAINT chk_pay_periods_multiplier CHECK (annual_multiplier > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- SMALLINT: LinkedIn uses ~400 industries, more than TINYINT's 255.
CREATE TABLE industries (
    industry_id  SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name         VARCHAR(150)      NOT NULL,
    CONSTRAINT pk_industries      PRIMARY KEY (industry_id),
    CONSTRAINT uq_industries_name UNIQUE (name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE skill_categories (
    skill_category_id  SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name               VARCHAR(60)       NOT NULL,
    CONSTRAINT pk_skill_categories      PRIMARY KEY (skill_category_id),
    CONSTRAINT uq_skill_categories_name UNIQUE (name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE employment_types (
    employment_type_id  TINYINT UNSIGNED NOT NULL,
    code                VARCHAR(20)      NOT NULL,
    label               VARCHAR(40)      NOT NULL,
    CONSTRAINT pk_employment_types      PRIMARY KEY (employment_type_id),
    CONSTRAINT uq_employment_types_code UNIQUE (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE work_modes (
    work_mode_id  TINYINT UNSIGNED NOT NULL,
    code          VARCHAR(20)      NOT NULL,
    label         VARCHAR(40)      NOT NULL,
    CONSTRAINT pk_work_modes      PRIMARY KEY (work_mode_id),
    CONSTRAINT uq_work_modes_code UNIQUE (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- seniority_rank lets the recommender say "at or below my level".
CREATE TABLE experience_levels (
    experience_level_id  TINYINT UNSIGNED NOT NULL,
    code                 VARCHAR(20)      NOT NULL,
    label                VARCHAR(40)      NOT NULL,
    seniority_rank       TINYINT UNSIGNED NOT NULL,
    CONSTRAINT pk_experience_levels      PRIMARY KEY (experience_level_id),
    CONSTRAINT uq_experience_levels_code UNIQUE (code),
    CONSTRAINT uq_experience_levels_rank UNIQUE (seniority_rank)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- THE single status domain (fixes "status stored as duplicated ENUMs").
--   sort_order   : kanban column order
--   funnel_stage : 1 applied, 2 screened, 3 interviewed, 4 offered, 5 hired; NULL = not a funnel step
--   outcome      : in_progress / success / closed  (is_terminal is DERIVED from status_transitions)
CREATE TABLE application_statuses (
    status_id     TINYINT UNSIGNED NOT NULL,
    code          VARCHAR(20)      NOT NULL,
    label         VARCHAR(40)      NOT NULL,
    sort_order    TINYINT UNSIGNED NOT NULL,
    funnel_stage  TINYINT UNSIGNED NULL,
    outcome       ENUM('in_progress','success','closed') NOT NULL,
    color_hex     CHAR(7)          NOT NULL DEFAULT '#6c757d',
    CONSTRAINT pk_application_statuses        PRIMARY KEY (status_id),
    CONSTRAINT uq_application_statuses_code   UNIQUE (code),
    CONSTRAINT uq_application_statuses_order  UNIQUE (sort_order),
    CONSTRAINT chk_application_statuses_funnel CHECK (funnel_stage IS NULL OR funnel_stage BETWEEN 1 AND 5),
    CONSTRAINT chk_application_statuses_color  CHECK (REGEXP_LIKE(color_hex, '^#[0-9A-Fa-f]{6}$'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- The legal-move graph. A pair that is absent is an illegal move.
CREATE TABLE status_transitions (
    from_status_id  TINYINT UNSIGNED NOT NULL,
    to_status_id    TINYINT UNSIGNED NOT NULL,
    CONSTRAINT pk_status_transitions PRIMARY KEY (from_status_id, to_status_id),
    CONSTRAINT fk_status_transitions_from FOREIGN KEY (from_status_id)
        REFERENCES application_statuses (status_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_status_transitions_to   FOREIGN KEY (to_status_id)
        REFERENCES application_statuses (status_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    -- staying in the same status is not a transition (several interview rounds are rows in `interviews`)
    CONSTRAINT chk_status_transitions_not_self CHECK (from_status_id <> to_status_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- HOW the user applied (referral, job board...), distinct from WHERE the posting was listed.
CREATE TABLE application_channels (
    channel_id  TINYINT UNSIGNED NOT NULL,
    code        VARCHAR(20)      NOT NULL,
    label       VARCHAR(40)      NOT NULL,
    CONSTRAINT pk_application_channels      PRIMARY KEY (channel_id),
    CONSTRAINT uq_application_channels_code UNIQUE (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE interview_types (
    interview_type_id  TINYINT UNSIGNED NOT NULL,
    code               VARCHAR(20)      NOT NULL,
    label              VARCHAR(40)      NOT NULL,
    CONSTRAINT pk_interview_types      PRIMARY KEY (interview_type_id),
    CONSTRAINT uq_interview_types_code UNIQUE (code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- =============================================================================
-- B. JOB MARKET (shared by all users) (6)
-- =============================================================================

-- state_region is NOT NULL DEFAULT '' (not NULL) so that the composite UNIQUE
-- key really prevents duplicates: MySQL lets repeated NULLs through a UNIQUE index.
CREATE TABLE locations (
    location_id   INT UNSIGNED NOT NULL AUTO_INCREMENT,
    city          VARCHAR(120) NOT NULL,
    state_region  VARCHAR(120) NOT NULL DEFAULT '',
    country_code  CHAR(2)      NOT NULL,
    CONSTRAINT pk_locations PRIMARY KEY (location_id),
    CONSTRAINT uq_locations_place UNIQUE (country_code, state_region, city),
    CONSTRAINT fk_locations_country FOREIGN KEY (country_code)
        REFERENCES countries (country_code) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_locations_city_not_blank CHECK (CHAR_LENGTH(TRIM(city)) > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- name_normalized is a STORED GENERATED column, so the engine itself guarantees it
-- always matches `name` (denormalization D3 cannot drift). It lower-cases, turns
-- punctuation into spaces, strips legal suffixes and collapses whitespace, so
-- "Google LLC", "Google, Inc." and "google" all become "google" and the UNIQUE
-- key stops the 1M-row import from creating duplicate companies.
CREATE TABLE companies (
    company_id       INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    name             VARCHAR(255)      NOT NULL,
    name_normalized  VARCHAR(255) GENERATED ALWAYS AS (
        TRIM(REGEXP_REPLACE(
            REGEXP_REPLACE(
                REGEXP_REPLACE(LOWER(name), '[[:punct:]]+', ' '),
                '\\b(inc|incorporated|llc|ltd|limited|corp|corporation|co|plc|gmbh|pvt|private|pte|sa|ag)\\b', ' '),
            '[[:space:]]+', ' '))
    ) STORED NOT NULL,
    industry_id      SMALLINT UNSIGNED NULL,
    hq_location_id   INT UNSIGNED      NULL,
    company_size     ENUM('1-10','11-50','51-200','201-500','501-1000',
                          '1001-5000','5001-10000','10001+') NULL,
    website_url      VARCHAR(2048)     NULL,
    description      TEXT              NULL,
    created_at       DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_companies PRIMARY KEY (company_id),
    CONSTRAINT uq_companies_name_normalized UNIQUE (name_normalized),
    CONSTRAINT fk_companies_industry FOREIGN KEY (industry_id)
        REFERENCES industries (industry_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_companies_hq_location FOREIGN KEY (hq_location_id)
        REFERENCES locations (location_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT chk_companies_name_not_blank CHECK (CHAR_LENGTH(TRIM(name)) > 0),
    CONSTRAINT chk_companies_website CHECK (website_url IS NULL OR REGEXP_LIKE(website_url, '^https?://'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE platforms (
    platform_id  SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name         VARCHAR(100)      NOT NULL,
    base_url     VARCHAR(255)      NULL,
    CONSTRAINT pk_platforms      PRIMARY KEY (platform_id),
    CONSTRAINT uq_platforms_name UNIQUE (name),
    CONSTRAINT chk_platforms_url CHECK (base_url IS NULL OR REGEXP_LIKE(base_url, '^https?://'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- The 1M+ row table.
--   * INT UNSIGNED key (4.29 billion) instead of BIGINT: 4 bytes saved in the PK,
--     in every secondary index entry and in both columns of job_skills.
--   * (platform_id, external_ref) makes the bulk import idempotent: re-running it
--     cannot duplicate a posting.
--   * closed_at IS NULL means "open"; postings are closed, never deleted, because
--     applications reference them with ON DELETE RESTRICT.
--   * MEDIUMTEXT: scraped descriptions can exceed TEXT's 65,535 bytes in utf8mb4.
--   * currency_code / pay_period_id have RESTRICT FKs, which is what allows them
--     to appear in a CHECK (MySQL rejects CHECKs on columns with cascading FKs).
CREATE TABLE job_postings (
    job_id               INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    company_id           INT UNSIGNED      NOT NULL,
    location_id          INT UNSIGNED      NULL,
    platform_id          SMALLINT UNSIGNED NULL,
    external_ref         VARCHAR(100)      NULL,
    title                VARCHAR(255)      NOT NULL,
    description          MEDIUMTEXT        NULL,
    employment_type_id   TINYINT UNSIGNED  NULL,
    work_mode_id         TINYINT UNSIGNED  NULL,
    experience_level_id  TINYINT UNSIGNED  NULL,
    salary_min           DECIMAL(12,2)     NULL,
    salary_max           DECIMAL(12,2)     NULL,
    currency_code        CHAR(3)           NULL,
    pay_period_id        TINYINT UNSIGNED  NULL,
    posted_date          DATE              NOT NULL,
    expiry_date          DATE              NULL,
    closed_at            DATETIME          NULL,
    source_url           VARCHAR(2048)     NULL,
    created_at           DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at           DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_job_postings PRIMARY KEY (job_id),
    CONSTRAINT uq_job_postings_source_ref UNIQUE (platform_id, external_ref),
    CONSTRAINT fk_job_postings_company FOREIGN KEY (company_id)
        REFERENCES companies (company_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_location FOREIGN KEY (location_id)
        REFERENCES locations (location_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_platform FOREIGN KEY (platform_id)
        REFERENCES platforms (platform_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_employment_type FOREIGN KEY (employment_type_id)
        REFERENCES employment_types (employment_type_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_work_mode FOREIGN KEY (work_mode_id)
        REFERENCES work_modes (work_mode_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_experience_level FOREIGN KEY (experience_level_id)
        REFERENCES experience_levels (experience_level_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_currency FOREIGN KEY (currency_code)
        REFERENCES currencies (currency_code) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_job_postings_pay_period FOREIGN KEY (pay_period_id)
        REFERENCES pay_periods (pay_period_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_job_postings_title_not_blank CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_job_postings_salary_non_negative
        CHECK ((salary_min IS NULL OR salary_min >= 0) AND (salary_max IS NULL OR salary_max >= 0)),
    CONSTRAINT chk_job_postings_salary_range
        CHECK (salary_min IS NULL OR salary_max IS NULL OR salary_min <= salary_max),
    -- a salary figure is meaningless without its currency and pay period
    CONSTRAINT chk_job_postings_salary_unit
        CHECK ((salary_min IS NULL AND salary_max IS NULL)
               OR (currency_code IS NOT NULL AND pay_period_id IS NOT NULL)),
    CONSTRAINT chk_job_postings_dates
        CHECK (expiry_date IS NULL OR expiry_date >= posted_date),
    -- NOTE: "external_ref requires platform_id" cannot be a CHECK: platform_id has
    -- ON DELETE SET NULL, and MySQL raises error 3823 for a CHECK on such a column.
    -- It is enforced by the BEFORE INSERT/UPDATE trigger in 04_triggers.sql.
    CONSTRAINT chk_job_postings_source_url
        CHECK (source_url IS NULL OR REGEXP_LIKE(source_url, '^https?://'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- INT UNSIGNED: the free-text skills column in large CSVs yields tens of thousands of skills.
CREATE TABLE skills (
    skill_id           INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    name               VARCHAR(100)      NOT NULL,
    skill_category_id  SMALLINT UNSIGNED NULL,
    CONSTRAINT pk_skills      PRIMARY KEY (skill_id),
    CONSTRAINT uq_skills_name UNIQUE (name),
    CONSTRAINT fk_skills_category FOREIGN KEY (skill_category_id)
        REFERENCES skill_categories (skill_category_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT chk_skills_name_not_blank CHECK (CHAR_LENGTH(TRIM(name)) > 0)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- M:N postings <-> skills. PK order (job_id, skill_id) serves "skills of a job";
-- the reverse index (skill_id, job_id) for "jobs needing a skill" is in 02_indexes.sql.
CREATE TABLE job_skills (
    job_id       INT UNSIGNED NOT NULL,
    skill_id     INT UNSIGNED NOT NULL,
    is_required  BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_job_skills PRIMARY KEY (job_id, skill_id),
    CONSTRAINT fk_job_skills_job FOREIGN KEY (job_id)
        REFERENCES job_postings (job_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_job_skills_skill FOREIGN KEY (skill_id)
        REFERENCES skills (skill_id) ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- =============================================================================
-- C. USERS & PROFILES (private per user) (6)
-- =============================================================================

-- * email: VARCHAR(254) = RFC 5321 limit. The _ci collation makes the UNIQUE key
--   case-insensitive, so 'Ali@x.com' and 'ali@x.com' cannot both register.
-- * phone: E.164 (+ and up to 15 digits).
-- * graduation_year: SMALLINT + CHECK instead of the quirky YEAR type.
CREATE TABLE users (
    user_id          INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    full_name        VARCHAR(150)      NOT NULL,
    email            VARCHAR(254)      NOT NULL,
    password_hash    VARCHAR(255)      NOT NULL,
    phone            VARCHAR(16)       NULL,
    university       VARCHAR(150)      NULL,
    degree           VARCHAR(100)      NULL,
    graduation_year  SMALLINT UNSIGNED NULL,
    location_id      INT UNSIGNED      NULL,
    timezone         VARCHAR(64)       NOT NULL DEFAULT 'UTC',     -- IANA name, display only
    is_active        BOOLEAN           NOT NULL DEFAULT TRUE,
    last_login_at    DATETIME          NULL,
    created_at       DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at       DATETIME          NULL,
    CONSTRAINT pk_users PRIMARY KEY (user_id),
    CONSTRAINT uq_users_email UNIQUE (email),
    CONSTRAINT fk_users_location FOREIGN KEY (location_id)
        REFERENCES locations (location_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT chk_users_name_not_blank CHECK (CHAR_LENGTH(TRIM(full_name)) > 0),
    CONSTRAINT chk_users_email  CHECK (REGEXP_LIKE(email, '^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$')),
    CONSTRAINT chk_users_phone  CHECK (phone IS NULL OR REGEXP_LIKE(phone, '^\\+[1-9][0-9]{6,14}$')),
    CONSTRAINT chk_users_grad_year CHECK (graduation_year IS NULL OR graduation_year BETWEEN 1950 AND 2100),
    CONSTRAINT chk_users_hash_len  CHECK (CHAR_LENGTH(password_hash) >= 20)   -- rejects plain-text passwords
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- 1:0..1 with users; inputs to sp_recommend_jobs.
CREATE TABLE user_preferences (
    user_id                INT UNSIGNED     NOT NULL,
    desired_salary_min     DECIMAL(12,2)    NULL,
    currency_code          CHAR(3)          NULL,
    pay_period_id          TINYINT UNSIGNED NULL,
    preferred_location_id  INT UNSIGNED     NULL,
    work_mode_id           TINYINT UNSIGNED NULL,
    employment_type_id     TINYINT UNSIGNED NULL,
    experience_level_id    TINYINT UNSIGNED NULL,
    willing_to_relocate    BOOLEAN          NOT NULL DEFAULT FALSE,
    updated_at             DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_user_preferences PRIMARY KEY (user_id),
    CONSTRAINT fk_user_preferences_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_currency FOREIGN KEY (currency_code)
        REFERENCES currencies (currency_code) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_pay_period FOREIGN KEY (pay_period_id)
        REFERENCES pay_periods (pay_period_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_location FOREIGN KEY (preferred_location_id)
        REFERENCES locations (location_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_work_mode FOREIGN KEY (work_mode_id)
        REFERENCES work_modes (work_mode_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_employment_type FOREIGN KEY (employment_type_id)
        REFERENCES employment_types (employment_type_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_user_preferences_experience_level FOREIGN KEY (experience_level_id)
        REFERENCES experience_levels (experience_level_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_user_preferences_salary CHECK (desired_salary_min IS NULL OR desired_salary_min > 0),
    CONSTRAINT chk_user_preferences_salary_unit
        CHECK (desired_salary_min IS NULL OR (currency_code IS NOT NULL AND pay_period_id IS NOT NULL))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- proficiency is ordinal 1-5 (comparable with >=), not an ENUM.
CREATE TABLE user_skills (
    user_id           INT UNSIGNED     NOT NULL,
    skill_id          INT UNSIGNED     NOT NULL,
    proficiency       TINYINT UNSIGNED NOT NULL DEFAULT 3,
    years_experience  DECIMAL(3,1)     NULL,
    CONSTRAINT pk_user_skills PRIMARY KEY (user_id, skill_id),
    CONSTRAINT fk_user_skills_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_user_skills_skill FOREIGN KEY (skill_id)
        REFERENCES skills (skill_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT chk_user_skills_proficiency CHECK (proficiency BETWEEN 1 AND 5),
    CONSTRAINT chk_user_skills_years CHECK (years_experience IS NULL OR years_experience BETWEEN 0 AND 60)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- default_marker is a VIRTUAL generated column: 1 for the user's live default
-- resume, otherwise NULL. UNIQUE (user_id, default_marker) therefore allows at
-- most ONE live default per user while any number of NULLs are allowed.
CREATE TABLE resumes (
    resume_id       INT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id         INT UNSIGNED NOT NULL,
    title           VARCHAR(100) NOT NULL,
    version_label   VARCHAR(30)  NULL,
    file_path       VARCHAR(500) NOT NULL,
    is_default      BOOLEAN      NOT NULL DEFAULT FALSE,
    default_marker  TINYINT UNSIGNED GENERATED ALWAYS AS
                        (IF(is_default AND deleted_at IS NULL, 1, NULL)) VIRTUAL,
    uploaded_at     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at      DATETIME     NULL,
    CONSTRAINT pk_resumes PRIMARY KEY (resume_id),
    CONSTRAINT uq_resumes_user_title   UNIQUE (user_id, title),
    CONSTRAINT uq_resumes_user_default UNIQUE (user_id, default_marker),
    CONSTRAINT fk_resumes_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT chk_resumes_title_not_blank CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    -- the app stores relative paths it generated itself; this blocks path traversal
    CONSTRAINT chk_resumes_path CHECK (file_path NOT LIKE '%..%' AND file_path NOT LIKE '/%')
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

CREATE TABLE saved_jobs (
    user_id   INT UNSIGNED NOT NULL,
    job_id    INT UNSIGNED NOT NULL,
    saved_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    note      VARCHAR(255) NULL,
    CONSTRAINT pk_saved_jobs PRIMARY KEY (user_id, job_id),
    CONSTRAINT fk_saved_jobs_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_saved_jobs_job FOREIGN KEY (job_id)
        REFERENCES job_postings (job_id) ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Private address book. Interviewers (interview_contacts) and referrers
-- (applications.referral_contact_id) point here instead of free text.
CREATE TABLE contacts (
    contact_id    INT UNSIGNED  NOT NULL AUTO_INCREMENT,
    user_id       INT UNSIGNED  NOT NULL,
    company_id    INT UNSIGNED  NULL,
    full_name     VARCHAR(150)  NOT NULL,
    job_title     VARCHAR(150)  NULL,            -- was `role`: a MySQL 8 keyword
    email         VARCHAR(254)  NULL,
    phone         VARCHAR(16)   NULL,
    linkedin_url  VARCHAR(255)  NULL,
    notes         TEXT          NULL,
    created_at    DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at    DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at    DATETIME      NULL,
    CONSTRAINT pk_contacts PRIMARY KEY (contact_id),
    CONSTRAINT uq_contacts_user_email UNIQUE (user_id, email),
    CONSTRAINT fk_contacts_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_contacts_company FOREIGN KEY (company_id)
        REFERENCES companies (company_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT chk_contacts_name_not_blank CHECK (CHAR_LENGTH(TRIM(full_name)) > 0),
    CONSTRAINT chk_contacts_email CHECK (email IS NULL OR REGEXP_LIKE(email, '^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$')),
    CONSTRAINT chk_contacts_phone CHECK (phone IS NULL OR REGEXP_LIKE(phone, '^\\+[1-9][0-9]{6,14}$')),
    CONSTRAINT chk_contacts_linkedin CHECK (linkedin_url IS NULL OR REGEXP_LIKE(linkedin_url, '^https?://([a-z]+\\.)?linkedin\\.com/'))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- =============================================================================
-- D. APPLICATION TRACKING (private per user) (6) + audit_log (1)
-- =============================================================================

-- * uq_applications_user_job: the same user cannot apply to the same job twice.
--   (Soft-deleted rows still hold the key; sp_apply_to_job restores them instead.)
-- * status_id is the authoritative CURRENT status (controlled redundancy D1);
--   04_triggers.sql validates each change against status_transitions and writes
--   application_status_history in the same transaction.
-- * cover_letter / notes are single editable values per application (no separate
--   documents/notes tables, to keep the scope right for a semester project).
--   Editing them bumps updated_at, which the "stale applications" view counts as activity.
-- * applied_date defaults to today through an expression default (MySQL 8.0.13+),
--   so it is NOT NULL without depending on a trigger.
-- * resume_id / referral_contact_id: single-column FKs with SET NULL. The rule
--   "must belong to the same user" is enforced by triggers (composite FKs would
--   break cascading user deletion; see Deliverable 1, section 1.5).
CREATE TABLE applications (
    application_id       INT UNSIGNED     NOT NULL AUTO_INCREMENT,
    user_id              INT UNSIGNED     NOT NULL,
    job_id               INT UNSIGNED     NOT NULL,
    resume_id            INT UNSIGNED     NULL,
    status_id            TINYINT UNSIGNED NOT NULL DEFAULT 1,          -- 1 = applied
    channel_id           TINYINT UNSIGNED NULL,
    referral_contact_id  INT UNSIGNED     NULL,
    applied_date         DATE             NOT NULL DEFAULT (CURRENT_DATE),
    priority             TINYINT UNSIGNED NOT NULL DEFAULT 3,
    cover_letter         TEXT             NULL,     -- one letter per application: a single value
    notes                TEXT             NULL,     -- the user's working notes: ONE editable value (see Deliverable 2)
    created_at           DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at           DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    deleted_at           DATETIME         NULL,
    CONSTRAINT pk_applications PRIMARY KEY (application_id),
    CONSTRAINT uq_applications_user_job UNIQUE (user_id, job_id),
    CONSTRAINT fk_applications_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_applications_job FOREIGN KEY (job_id)
        REFERENCES job_postings (job_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_applications_resume FOREIGN KEY (resume_id)
        REFERENCES resumes (resume_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT fk_applications_status FOREIGN KEY (status_id)
        REFERENCES application_statuses (status_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_applications_channel FOREIGN KEY (channel_id)
        REFERENCES application_channels (channel_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_applications_referral_contact FOREIGN KEY (referral_contact_id)
        REFERENCES contacts (contact_id) ON DELETE SET NULL ON UPDATE RESTRICT,
    CONSTRAINT chk_applications_priority CHECK (priority BETWEEN 1 AND 5),
    -- sanity window; "not in the future" needs CURDATE(), which CHECK cannot use,
    -- so that half of the rule lives in the BEFORE INSERT/UPDATE trigger.
    CONSTRAINT chk_applications_applied_date CHECK (applied_date >= '2000-01-01')
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Append-only log, written ONLY by the trigger on applications.
-- The composite FK (from_status_id, to_status_id) -> status_transitions is a
-- declarative backstop: an illegal move cannot be stored even if a trigger is
-- dropped. The first row has from_status_id = NULL, which MySQL does not check
-- against the composite FK (MATCH SIMPLE), so "created as applied" is allowed.
CREATE TABLE application_status_history (
    history_id      BIGINT UNSIGNED  NOT NULL AUTO_INCREMENT,
    application_id  INT UNSIGNED     NOT NULL,
    from_status_id  TINYINT UNSIGNED NULL,
    to_status_id    TINYINT UNSIGNED NOT NULL,
    changed_at      DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
    change_note     VARCHAR(255)     NULL,
    CONSTRAINT pk_application_status_history PRIMARY KEY (history_id),
    CONSTRAINT fk_status_history_application FOREIGN KEY (application_id)
        REFERENCES applications (application_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_status_history_from FOREIGN KEY (from_status_id)
        REFERENCES application_statuses (status_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_status_history_to FOREIGN KEY (to_status_id)
        REFERENCES application_statuses (status_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_status_history_transition FOREIGN KEY (from_status_id, to_status_id)
        REFERENCES status_transitions (from_status_id, to_status_id) ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Interviewer is no longer free text: see interview_contacts.
CREATE TABLE interviews (
    interview_id       INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    application_id     INT UNSIGNED      NOT NULL,
    round_no           TINYINT UNSIGNED  NOT NULL,
    interview_type_id  TINYINT UNSIGNED  NOT NULL,
    mode               ENUM('onsite','video','phone') NOT NULL,
    scheduled_at       DATETIME          NOT NULL,
    duration_minutes   SMALLINT UNSIGNED NOT NULL DEFAULT 60,
    location_or_link   VARCHAR(500)      NULL,
    outcome            ENUM('pending','passed','failed','cancelled','no_show') NOT NULL DEFAULT 'pending',
    feedback           TEXT              NULL,
    created_at         DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at         DATETIME          NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_interviews PRIMARY KEY (interview_id),
    CONSTRAINT uq_interviews_application_round UNIQUE (application_id, round_no),
    CONSTRAINT fk_interviews_application FOREIGN KEY (application_id)
        REFERENCES applications (application_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_interviews_type FOREIGN KEY (interview_type_id)
        REFERENCES interview_types (interview_type_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_interviews_round    CHECK (round_no BETWEEN 1 AND 20),
    CONSTRAINT chk_interviews_duration CHECK (duration_minutes BETWEEN 5 AND 600),
    CONSTRAINT chk_interviews_scheduled CHECK (scheduled_at >= '2000-01-01')
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- M:N interviews <-> contacts (panel interviews). Same-owner rule is enforced by trigger.
CREATE TABLE interview_contacts (
    interview_id      INT UNSIGNED NOT NULL,
    contact_id        INT UNSIGNED NOT NULL,
    participant_role  ENUM('interviewer','panelist','recruiter','coordinator') NOT NULL DEFAULT 'interviewer',
    CONSTRAINT pk_interview_contacts PRIMARY KEY (interview_id, contact_id),
    CONSTRAINT fk_interview_contacts_interview FOREIGN KEY (interview_id)
        REFERENCES interviews (interview_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_interview_contacts_contact FOREIGN KEY (contact_id)
        REFERENCES contacts (contact_id) ON DELETE CASCADE ON UPDATE RESTRICT
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- 1:0..1 with applications. There is deliberately NO status column: the offer's
-- state is the application's status (offer / accepted / declined / rejected).
-- currency_code / pay_period_id are NOT NULL here: an offer always has a unit.
CREATE TABLE offers (
    offer_id            INT UNSIGNED     NOT NULL AUTO_INCREMENT,
    application_id      INT UNSIGNED     NOT NULL,
    base_salary         DECIMAL(12,2)    NOT NULL,
    currency_code       CHAR(3)          NOT NULL,
    pay_period_id       TINYINT UNSIGNED NOT NULL,
    signing_bonus       DECIMAL(12,2)    NULL,
    annual_bonus_pct    DECIMAL(5,2)     NULL,
    equity_description  VARCHAR(255)     NULL,
    benefits_summary    TEXT             NULL,
    received_date       DATE             NOT NULL DEFAULT (CURRENT_DATE),
    start_date          DATE             NULL,
    response_deadline   DATE             NULL,
    created_at          DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          DATETIME         NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_offers PRIMARY KEY (offer_id),
    CONSTRAINT uq_offers_application UNIQUE (application_id),
    CONSTRAINT fk_offers_application FOREIGN KEY (application_id)
        REFERENCES applications (application_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_offers_currency FOREIGN KEY (currency_code)
        REFERENCES currencies (currency_code) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_offers_pay_period FOREIGN KEY (pay_period_id)
        REFERENCES pay_periods (pay_period_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT chk_offers_salary   CHECK (base_salary > 0),
    CONSTRAINT chk_offers_bonus    CHECK (signing_bonus IS NULL OR signing_bonus >= 0),
    CONSTRAINT chk_offers_bonus_pct CHECK (annual_bonus_pct IS NULL OR annual_bonus_pct BETWEEN 0 AND 100),
    CONSTRAINT chk_offers_start    CHECK (start_date IS NULL OR start_date >= received_date),
    CONSTRAINT chk_offers_deadline CHECK (response_deadline IS NULL OR response_deadline >= received_date)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- * completed_at replaces is_done (records WHEN; "done" = completed_at IS NOT NULL).
-- * user_id is kept even when application_id / interview_id is set: documented
--   denormalization D2 (single-column privacy filter and index).
-- * Exclusive arc (at most one of application_id / interview_id) and the
--   same-owner rule are enforced by triggers: MySQL error 3823 forbids a CHECK
--   on columns that have ON DELETE CASCADE foreign keys.
CREATE TABLE reminders (
    reminder_id     INT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id         INT UNSIGNED NOT NULL,
    application_id  INT UNSIGNED NULL,
    interview_id    INT UNSIGNED NULL,
    reminder_type   ENUM('follow_up','interview_prep','deadline','networking','custom') NOT NULL DEFAULT 'custom',
    title           VARCHAR(150) NOT NULL,
    due_at          DATETIME     NOT NULL,
    completed_at    DATETIME     NULL,
    created_by      ENUM('user','system') NOT NULL DEFAULT 'user',
    created_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT pk_reminders PRIMARY KEY (reminder_id),
    CONSTRAINT fk_reminders_user FOREIGN KEY (user_id)
        REFERENCES users (user_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_reminders_application FOREIGN KEY (application_id)
        REFERENCES applications (application_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_reminders_interview FOREIGN KEY (interview_id)
        REFERENCES interviews (interview_id) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT chk_reminders_title_not_blank CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_reminders_completed CHECK (completed_at IS NULL OR completed_at >= '2000-01-01')
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- Write-once accountability log, filled by triggers (04_triggers.sql).
-- * No FK on actor_user_id on purpose: the log must outlive the user it describes.
-- * actor_user_id comes from @app_user_id, which Flask sets on each pooled
--   connection per request; db_user is CURRENT_USER() (fits user@host = 288 chars).
-- * row_pk is VARCHAR so composite keys can be logged as e.g. '42:7'.
-- * JSON snapshots: documented 1NF exception D4 (append-only, never queried by key).
CREATE TABLE audit_log (
    audit_id       BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    table_name     VARCHAR(64)     NOT NULL,                  -- MySQL identifier limit
    row_pk         VARCHAR(100)    NOT NULL,
    action         ENUM('INSERT','UPDATE','DELETE') NOT NULL,
    actor_user_id  INT UNSIGNED    NULL,
    db_user        VARCHAR(288)    NOT NULL,
    old_values     JSON            NULL,
    new_values     JSON            NULL,
    logged_at      DATETIME(3)     NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT pk_audit_log PRIMARY KEY (audit_id),
    CONSTRAINT chk_audit_log_payload CHECK (
        (action = 'INSERT' AND old_values IS NULL     AND new_values IS NOT NULL) OR
        (action = 'UPDATE' AND old_values IS NOT NULL AND new_values IS NOT NULL) OR
        (action = 'DELETE' AND old_values IS NOT NULL AND new_values IS NULL))
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_ai_ci;

-- =============================================================================
-- E. REFERENCE DATA
--    Part of the schema, not sample data: triggers, procedures and the GUI depend
--    on these exact codes. Sample users/companies/postings are in 08_seed.sql.
--    Lookup ids are explicit (not AUTO_INCREMENT) so every team member's copy of
--    the database has identical ids.
-- =============================================================================

INSERT INTO countries (country_code, name) VALUES
    ('AE','United Arab Emirates'), ('AU','Australia'),      ('BD','Bangladesh'),
    ('CA','Canada'),               ('CN','China'),          ('DE','Germany'),
    ('FR','France'),               ('GB','United Kingdom'), ('IE','Ireland'),
    ('IN','India'),                ('JP','Japan'),          ('MY','Malaysia'),
    ('NL','Netherlands'),          ('PK','Pakistan'),       ('QA','Qatar'),
    ('SA','Saudi Arabia'),         ('SE','Sweden'),         ('SG','Singapore'),
    ('TR','Turkey'),               ('US','United States');

-- Approximate rates (USD per 1 unit); refresh rate_as_of when updating.
INSERT INTO currencies (currency_code, name, symbol, usd_rate, rate_as_of) VALUES
    ('USD','US Dollar',          '$',    1.00000000, '2026-11-01'),
    ('EUR','Euro',               '€',    1.08000000, '2026-11-01'),
    ('GBP','Pound Sterling',     '£',    1.27000000, '2026-11-01'),
    ('PKR','Pakistani Rupee',    'Rs',   0.00359000, '2026-11-01'),
    ('INR','Indian Rupee',       '₹',    0.01190000, '2026-11-01'),
    ('AED','UAE Dirham',         'AED',  0.27230000, '2026-11-01'),
    ('SAR','Saudi Riyal',        'SAR',  0.26670000, '2026-11-01'),
    ('CAD','Canadian Dollar',    'C$',   0.73000000, '2026-11-01'),
    ('AUD','Australian Dollar',  'A$',   0.66000000, '2026-11-01'),
    ('SGD','Singapore Dollar',   'S$',   0.75000000, '2026-11-01');

INSERT INTO pay_periods (pay_period_id, code, label, annual_multiplier) VALUES
    (1,'hourly',   'Per hour',      2080.00),     -- 40 h x 52 weeks
    (2,'daily',    'Per day',        260.00),     -- 5 days x 52 weeks
    (3,'weekly',   'Per week',        52.00),
    (4,'biweekly', 'Every 2 weeks',   26.00),
    (5,'monthly',  'Per month',       12.00),
    (6,'yearly',   'Per year',         1.00);

INSERT INTO employment_types (employment_type_id, code, label) VALUES
    (1,'full_time','Full-time'), (2,'part_time','Part-time'), (3,'contract','Contract'),
    (4,'temporary','Temporary'), (5,'internship','Internship'), (6,'volunteer','Volunteer'),
    (7,'other','Other');

INSERT INTO work_modes (work_mode_id, code, label) VALUES
    (1,'onsite','On-site'), (2,'hybrid','Hybrid'), (3,'remote','Remote');

INSERT INTO experience_levels (experience_level_id, code, label, seniority_rank) VALUES
    (1,'internship','Internship',       1),
    (2,'entry',     'Entry level',      2),
    (3,'associate', 'Associate',        3),
    (4,'mid_senior','Mid-Senior level', 4),
    (5,'director',  'Director',         5),
    (6,'executive', 'Executive',        6);

INSERT INTO skill_categories (skill_category_id, name) VALUES
    (1,'Programming Language'), (2,'Framework / Library'), (3,'Database'),
    (4,'Cloud / DevOps'),       (5,'Data / AI'),           (6,'Design'),
    (7,'Soft Skill'),           (8,'Business / Domain'),   (9,'Tool'),
    (10,'Other');

-- Kanban colours are Bootstrap 5 palette values.
INSERT INTO application_statuses (status_id, code, label, sort_order, funnel_stage, outcome, color_hex) VALUES
    (1, 'applied',      'Applied',       1, 1,    'in_progress', '#0d6efd'),
    (2, 'screening',    'Screening',     2, 2,    'in_progress', '#6610f2'),
    (3, 'assessment',   'Assessment',    3, 2,    'in_progress', '#6f42c1'),
    (4, 'interviewing', 'Interviewing',  4, 3,    'in_progress', '#fd7e14'),
    (5, 'offer',        'Offer',         5, 4,    'in_progress', '#20c997'),
    (6, 'accepted',     'Accepted',      6, 5,    'success',     '#198754'),
    (7, 'declined',     'Declined',      7, NULL, 'closed',      '#adb5bd'),
    (8, 'rejected',     'Rejected',      8, NULL, 'closed',      '#dc3545'),
    (9, 'withdrawn',    'Withdrawn',     9, NULL, 'closed',      '#6c757d'),
    (10,'ghosted',      'No response',  10, NULL, 'in_progress', '#ffc107');

-- Legal moves. Anything not listed (e.g. rejected -> interviewing) is blocked.
-- accepted / declined / rejected / withdrawn have no outgoing rows = terminal.
INSERT INTO status_transitions (from_status_id, to_status_id) VALUES
    -- applied ->
    (1,2), (1,3), (1,4), (1,8), (1,9), (1,10),
    -- screening ->
    (2,3), (2,4), (2,8), (2,9), (2,10),
    -- assessment ->
    (3,4), (3,8), (3,9), (3,10),
    -- interviewing ->
    (4,5), (4,8), (4,9), (4,10),
    -- offer -> accepted / declined / rejected (rescinded) / withdrawn
    (5,6), (5,7), (5,8), (5,9),
    -- ghosted -> the company came back, or it is finally closed
    (10,2), (10,3), (10,4), (10,8), (10,9);

INSERT INTO application_channels (channel_id, code, label) VALUES
    (1,'job_board',          'Job board'),
    (2,'company_site',       'Company website'),
    (3,'referral',           'Referral'),
    (4,'recruiter_outreach', 'Recruiter reached out'),
    (5,'career_fair',        'Career fair'),
    (6,'other',              'Other');

INSERT INTO interview_types (interview_type_id, code, label) VALUES
    (1,'phone_screen', 'Phone screen'),
    (2,'technical',    'Technical'),
    (3,'behavioural',  'Behavioural'),
    (4,'case_study',   'Case study'),
    (5,'system_design','System design'),
    (6,'take_home',    'Take-home task'),
    (7,'hr',           'HR'),
    (8,'final',        'Final round');

SET FOREIGN_KEY_CHECKS = @OLD_FOREIGN_KEY_CHECKS;

-- =============================================================================
-- Quick self-check (run manually):
--   SELECT COUNT(*) FROM information_schema.tables
--    WHERE table_schema = DATABASE();                                       -- 31
-- =============================================================================
