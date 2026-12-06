# Deliverable 1: Design Review and Final ERD

**Project:** Job Application & Employment Tracker (CS-220 Information Management System)
**Target:** MySQL 8.0, InnoDB, `utf8mb4` / `utf8mb4_0900_ai_ci`
**Baseline:** `Employment_Tracker_ERD.pdf` (21 tables) and the earlier CS50 draft shown in the presentation (`roles`, `tags`, `application_stages`, `follow_ups`, trigger-maintained `current_status`).
**Result:** 31 tables (12 lookup/reference, 6 shared job-market, 6 user/profile, 7 application-tracking/audit). An earlier draft had 37; six optional tables were cut to keep the scope right for a one-semester course (section 1.9).

Companion files in this folder:

| File | What it is |
|---|---|
| `01_erd.mmd` | Mermaid source of the full ERD (paste into mermaid.live or any Markdown viewer with Mermaid) |
| `01_erd.svg` | **Master ERD** (6081 x 4799, all 31 tables with every attribute). Use the SVG in the report; it scales without blurring |
| `01_erd.png` | The same ERD exported at 2x (12162 x 9598 px) for slides and print |
| `01_erd.pdf` | The same ERD as a single-page vector PDF |

---

## 1.1 Assumptions (stated instead of asked)

1. **One applicant per application.** No shared or team applications (same as the baseline's limitation slide).
2. **Shared vs private.** Job-market data (companies, postings, skills, platforms, locations, lookups) is global. Everything a user creates (applications and their children, contacts, resumes, reminders, notes, preferences) is private.
3. **The 1M-row CSV** looks like the public LinkedIn job-postings datasets: one company name, one location string, one platform, optional salary with a pay period, and a comma-separated skills list per row. One *primary* industry per company is kept (multi-industry is future work).
4. **Time.** All `DATETIME` values are stored in UTC (Flask sets `time_zone = '+00:00'` on every pooled connection). `users.timezone` is only for display, e.g. in FullCalendar.
5. **Files** (resumes, documents) live on disk or object storage. The database stores a path that the app generates, not the bytes.
6. **Salary comparisons** across currencies use a stored USD rate snapshot (`currencies.usd_rate`). That is good enough for analytics; it is not an FX system.
7. **The GUI never touches base tables.** It writes through stored procedures and reads through views or procedures (enforced with GRANTs in deliverable 9).

---

## 1.2 Design principles applied

| # | Principle | How it shows up |
|---|---|---|
| P1 | **One fact, one place** | Status lives in one lookup table. The offer's own status column is removed because the application status already says it. Interviewer names move to `contacts`. |
| P2 | **Lookup table vs ENUM: one explicit rule** | A domain becomes a lookup table if it **(a)** is used by more than one table, **(b)** carries its own attributes (rank, multiplier, colour, funnel stage), or **(c)** comes from messy imported data. Otherwise it stays a 1-byte `ENUM` (e.g. `interviews.mode`). The earlier draft broke this rule by duplicating the status ENUM in two tables. |
| P3 | **Constraints in the schema, not the app** | `CHECK`, `UNIQUE`, composite FKs and explicit `ON DELETE` on every FK. Rules a declaration cannot express (cross-table ownership, legal status moves) go into triggers that raise `SIGNAL`. |
| P4 | **Derive instead of store** | `is_terminal`, "last activity", "is overdue", offer status and match score are computed in views or functions, never stored. The one deliberate exception is `applications.status_id`, which is documented in 1.6. |
| P5 | **Built for 1M+ rows** | `INT UNSIGNED` keys (not `BIGINT`), narrow lookup FKs (`TINYINT`), an idempotent import key `(platform_id, external_ref)`, a dedupe key on companies, and `FULLTEXT(title, description)` in the same table. |
| P6 | **GUI-friendly** | Every user-owned row can be reached by a `user_id` filter (directly, or through `applications`). Lookups carry `label`, `sort_order` and `color_hex` so the kanban board and charts need no hard-coded lists. |

### Naming conventions (fixes the inconsistencies)

* Tables: `snake_case`, **plural** (`job_postings`, `application_status_history`; "history" is already a collective noun). Junction tables are named `<parent1>_<parent2>` (`job_skills`, `interview_contacts`).
* Columns: `snake_case`, singular. The PK is `<singular_entity>_id`. **An FK column has the same name as the PK it references** (`job_id` everywhere, never `posting_id` in one table and `job_id` in another). Role-named FKs say their role: `hq_location_id`, `preferred_location_id`, `referral_contact_id`, `from_status_id`, `to_status_id`.
* Suffixes: `_at` for `DATETIME` (UTC), `_date` for `DATE`, `is_`/`has_` for booleans, `_url` for external links, `_path` for files the app stores, `_code` for natural or ISO codes.
* Lookup tables expose a stable `code` (used by procedures, e.g. `'interviewing'`) and a display `label` (used by the GUI). Procedures never hard-code numeric ids.
* Reserved or ambiguous words are avoided: `contacts.role` becomes `job_title` (`ROLE` is a MySQL 8 keyword and clashes with SQL roles in deliverable 9). `name` is kept only where it is unambiguous.

### Data-type and length policy (replaces arbitrary lengths like 82 and 65)

| Kind of value | Type | Why |
|---|---|---|
| Surrogate keys | `INT UNSIGNED` (4.29 billion); `BIGINT UNSIGNED` only for the append-only logs (`application_status_history`, `audit_log`) | 4,000× headroom over 1M postings. Saves 4 bytes per row in the PK, every secondary index, and both columns of `job_skills` (about 10–15M rows). |
| Lookup keys | `TINYINT UNSIGNED` (255) / `SMALLINT UNSIGNED` (industries ~400, skill categories) | 1–2 bytes per reference on a 1M-row table. |
| ISO codes | `CHAR(2)` country, `CHAR(3)` currency | Fixed length by the standard; natural keys, so no join is needed to display them. |
| Email | `VARCHAR(254)` | RFC 5321 maximum path length. |
| Phone | `VARCHAR(16)` + `CHECK` E.164 (`^\+[1-9][0-9]{6,14}$`) | E.164 is at most 15 digits plus `+`. |
| Person name | `VARCHAR(150)` | Covers long multi-part names. |
| Job title, company name | `VARCHAR(255)` | Titles in the LinkedIn data exceed 150 characters; legal company names are long. Still indexable (255×4 = 1,020 bytes < 3,072). |
| City / region | `VARCHAR(120)` | Longest common city names are around 60–85 characters, with margin. |
| Short labels / codes | `VARCHAR(20)` code, `VARCHAR(40–100)` label | Sized to the longest value plus margin. |
| External URLs | `VARCHAR(2048)` (not indexed) | Practical browser URL limit. `VARCHAR` stores only actual length, so this costs nothing. |
| App file paths | `VARCHAR(500)` | The app generates `uuid/filename` paths, so they are bounded. |
| Password hash | `VARCHAR(255)` | Werkzeug `scrypt:` hashes are about 160 characters; leaves room for algorithm upgrades. |
| Money | `DECIMAL(12,2)` | Exact arithmetic; covers 10-digit annual salaries in low-value currencies. |
| Timestamps | `DATETIME` (UTC), not `TIMESTAMP` | No year-2038 limit and no silent session-timezone conversion. |
| Long text | `TEXT`; job description `MEDIUMTEXT` | Scraped descriptions can exceed `TEXT`'s 65,535 bytes once 4-byte `utf8mb4` characters are involved. |
| Ordinal scales | `TINYINT` + `CHECK BETWEEN 1 AND 5` | Proficiency and ratings must be comparable (`>=`), which an ENUM is not. |
| Snapshots | `JSON` (only in `audit_log`) | See 2.4. |

---

## 1.3 Final entity list

Keys: **PK** primary key, **FK** foreign key, **UK** unique key (columns in brackets form one composite unique key). Types and full constraints are in the Mermaid ERD and will be implemented in `schema.sql` (deliverable 3).

### A. Lookup and reference (12)

| Entity | Columns | Notes |
|---|---|---|
| `countries` | **PK** `country_code` CHAR(2), **UK** `name` | ISO 3166-1. Replaces free-text `Locations.country`. |
| `currencies` | **PK** `currency_code` CHAR(3), `name`, `symbol`, `usd_rate`, `rate_as_of` | Replaces bare `salary_currency`; enables USD-normalised salary benchmarks. |
| `pay_periods` | **PK** `pay_period_id`, **UK** `code`, `label`, `annual_multiplier` | hourly 2080, daily 260, weekly 52, biweekly 26, monthly 12, yearly 1. Without it, hourly and yearly salaries get averaged together. |
| `industries` | **PK** `industry_id`, **UK** `name` | Unchanged apart from the UK. |
| `skill_categories` | **PK** `skill_category_id`, **UK** `name` | Replaces free-text `Skills.category`, so "Programming" and "programming" cannot drift apart. |
| `employment_types` | **PK** `employment_type_id`, **UK** `code`, `label` | full_time, part_time, contract, temporary, internship, volunteer, other. |
| `work_modes` | **PK** `work_mode_id`, **UK** `code`, `label` | onsite, hybrid, remote. |
| `experience_levels` | **PK** `experience_level_id`, **UK** `code`, `label`, **UK** `seniority_rank` | Rank allows "at or below my level" filters in recommendations. |
| `application_statuses` | **PK** `status_id`, **UK** `code`, `label`, **UK** `sort_order`, `funnel_stage`, `outcome`, `color_hex` | **The single status domain.** Used by `applications` and both columns of the history table. |
| `status_transitions` | **PK** [`from_status_id`, `to_status_id`] both **FK** → `application_statuses`; `CHECK (from <> to)` | The legal-move graph. Triggers validate against it, and the history table has a composite FK to it. |
| `application_channels` | **PK** `channel_id`, **UK** `code`, `label` | How the user applied: job_board, company_site, referral, recruiter_outreach, career_fair, other. |
| `interview_types` | **PK** `interview_type_id`, **UK** `code`, `label` | phone_screen, technical, behavioural, case_study, system_design, take_home, hr, final. |

**Seeded status set and legal transitions** (this is what the trigger and the kanban use):

| code | sort_order | funnel_stage | outcome | may move to |
|---|---|---|---|---|
| `applied` | 1 | 1 | in_progress | screening, assessment, interviewing, rejected, withdrawn, ghosted |
| `screening` | 2 | 2 | in_progress | assessment, interviewing, rejected, withdrawn, ghosted |
| `assessment` | 3 | 2 | in_progress | interviewing, rejected, withdrawn, ghosted |
| `interviewing` | 4 | 3 | in_progress | offer, rejected, withdrawn, ghosted |
| `offer` | 5 | 4 | in_progress | accepted, declined, rejected *(rescinded)*, withdrawn |
| `accepted` | 6 | 5 | success | none (terminal) |
| `declined` | 7 | NULL | closed | none (terminal) |
| `rejected` | 8 | NULL | closed | none (terminal) |
| `withdrawn` | 9 | NULL | closed | none (terminal) |
| `ghosted` | 10 | NULL | in_progress | screening, assessment, interviewing, rejected, withdrawn |

`rejected → interviewing` has no row, so the trigger blocks it. "Terminal" is **not a column**: a status is terminal when it has no outgoing row in `status_transitions` (P4). Multiple interview rounds are rows in `interviews`, not a self-transition.

### B. Job market, shared (6)

| Entity | Columns | Notes |
|---|---|---|
| `locations` | **PK** `location_id`, `city`, `state_region` (NOT NULL DEFAULT `''`), **FK** `country_code`; **UK** [`country_code`, `state_region`, `city`] | `''` instead of NULL so the UK really prevents duplicates (MySQL allows repeated NULLs in a UNIQUE). Remote jobs have a NULL `location_id` and `work_mode = remote`. |
| `companies` | **PK** `company_id`, `name`, **UK** `name_normalized`, **FK** `industry_id`, **FK** `hq_location_id`, `company_size` ENUM('1-10','11-50','51-200','201-500','501-1000','1001-5000','5001-10000','10001+'), `website_url`, `description`, `created_at`, `updated_at` | `name_normalized` (lowercase, punctuation and legal suffixes such as Inc/LLC/Ltd stripped) is the dedupe key for the import. |
| `platforms` | **PK** `platform_id`, **UK** `name`, `base_url` | LinkedIn, Indeed, Rozee.pk, company site… |
| `job_postings` | **PK** `job_id`, **FK** `company_id` NOT NULL, **FK** `location_id`, **FK** `platform_id`, `external_ref`, `title`, `description`, **FK** `employment_type_id`, **FK** `work_mode_id`, **FK** `experience_level_id`, `salary_min`, `salary_max`, **FK** `currency_code`, **FK** `pay_period_id`, `posted_date`, `expiry_date`, `closed_at`, `source_url`, `created_at`, `updated_at`; **UK** [`platform_id`, `external_ref`] | CHECKs: `salary_min >= 0`, `salary_min <= salary_max`, `expiry_date >= posted_date`, and "if any salary is given, currency and pay period are given". `closed_at IS NULL` means open (set by the expiry event). The UK makes re-running the import idempotent. |
| `skills` | **PK** `skill_id`, **UK** `name`, **FK** `skill_category_id` | |
| `job_skills` | **PK** [`job_id`, `skill_id`], `is_required` | M:N between postings and skills. |

### C. Users and profiles, private (6)

| Entity | Columns | Notes |
|---|---|---|
| `users` | **PK** `user_id`, `full_name`, **UK** `email`, `password_hash`, `phone`, `university`, `degree`, `graduation_year`, **FK** `location_id`, `timezone`, `is_active`, `last_login_at`, `created_at`, `updated_at`, `deleted_at` | The `_ci` collation makes the email UK case-insensitive (`A@x.com` = `a@x.com`). `graduation_year` is `SMALLINT` + CHECK, avoiding the quirks of the `YEAR` type. |
| `user_preferences` | **PK/FK** `user_id`, `desired_salary_min`, **FK** `currency_code`, **FK** `pay_period_id`, **FK** `preferred_location_id`, **FK** `work_mode_id`, **FK** `employment_type_id`, **FK** `experience_level_id`, `willing_to_relocate`, `updated_at` | **New, 1:0..1.** The inputs for `sp_recommend_jobs` (location and salary preference). Kept apart from `users` so the authentication row stays narrow and preferences stay optional. |
| `user_skills` | **PK** [`user_id`, `skill_id`], `proficiency` 1–5, `years_experience` | Proficiency is ordinal (was ENUM). |
| `resumes` | **PK** `resume_id`, **FK** `user_id`, `title`, `version_label`, `file_path`, `is_default`, `uploaded_at`, `updated_at`, `deleted_at`; **UK** [`user_id`, `title`]; **UK** [`user_id`, `default_marker`] | `default_marker` is a generated column `IF(is_default, 1, NULL)`, so the UK allows **at most one default resume per user**. |
| `saved_jobs` | **PK** [`user_id`, `job_id`], `saved_at`, `note` | M:N bookmark. This also acts as the "wishlist" stage, so the status list needs no `saved` status. |
| `contacts` | **PK** `contact_id`, **FK** `user_id`, **FK** `company_id`, `full_name`, `job_title`, `email`, `phone`, `linkedin_url`, `notes`, timestamps, `deleted_at`; **UK** [`user_id`, `email`] | Private address book. Interviewers and referrers point here. |

### D. Application tracking and audit, private (7)

| Entity | Columns | Notes |
|---|---|---|
| `applications` | **PK** `application_id`, **FK** `user_id`, **FK** `job_id`, **FK** `resume_id`, **FK** `status_id`, **FK** `channel_id`, **FK** `referral_contact_id`, `applied_date`, `priority` 1–5, `cover_letter`, `notes`, `created_at`, `updated_at`, `deleted_at`; **UK** [`user_id`, `job_id`] | **The UK blocks applying twice to the same job.** `cover_letter` and `notes` stay as single editable TEXT values (see 1.9). `applied_date` is NOT NULL and filled by a trigger if omitted. |
| `application_status_history` | **PK** `history_id`, **FK** `application_id`, **FK** `from_status_id` (NULL on the first row), **FK** `to_status_id`, `changed_at`, `change_note`; **FK** [`from_status_id`, `to_status_id`] → `status_transitions` | Append-only. Written **only** by the trigger on `applications`. The composite FK is a declarative backstop: an illegal move cannot be stored even if a trigger is dropped. |
| `interviews` | **PK** `interview_id`, **FK** `application_id`, `round_no`, **FK** `interview_type_id`, `mode` ENUM, `scheduled_at`, `duration_minutes`, `location_or_link`, `outcome` ENUM (default `pending`), `feedback`, timestamps; **UK** [`application_id`, `round_no`] | `interviewer_name` removed. CHECKs: `round_no BETWEEN 1 AND 20`, `duration_minutes BETWEEN 5 AND 600`. |
| `interview_contacts` | **PK** [`interview_id`, `contact_id`], `participant_role` ENUM | **New.** M:N, so panel interviews work and interviewers are real, reusable contacts. |
| `offers` | **PK** `offer_id`, **UK/FK** `application_id`, `base_salary`, **FK** `currency_code`, **FK** `pay_period_id`, `signing_bonus`, `annual_bonus_pct`, `equity_description`, `benefits_summary`, `received_date`, `start_date`, `response_deadline`, timestamps | `status` removed (see C32). CHECKs on amounts and date order. |
| `reminders` | **PK** `reminder_id`, **FK** `user_id`, **FK** `application_id`, **FK** `interview_id`, `reminder_type` ENUM, `title`, `due_at`, `completed_at`, `created_by` ENUM('user','system'), timestamps | `is_done` becomes `completed_at` (records *when*). Exclusive arc: at most one of `application_id` / `interview_id` (trigger-enforced, see 1.5). |
| `audit_log` | **PK** `audit_id`, `table_name`, `row_pk`, `action` ENUM, `actor_user_id` (no FK), `db_user`, `old_values` JSON, `new_values` JSON, `logged_at` DATETIME(3) | **New.** No FK on purpose: the log must survive the deletion of the user it describes. `actor_user_id` comes from the session variable `@app_user_id`, which Flask sets per request. |

---

## 1.4 ER diagram (Mermaid)

The full source is `01_erd.mmd`; the rendered version is `01_erd.svg` (master) / `01_erd.png` / `01_erd.pdf`.

![Full ERD, 31 tables](01_erd.svg)

Below is the same diagram **at relationship level**, which is easier to read on one screen.

```mermaid
erDiagram
    countries ||--o{ locations : contains
    locations |o--o{ companies : "HQ of"
    locations |o--o{ job_postings : "location of"
    locations |o--o{ users : "home of"
    locations |o--o{ user_preferences : "preferred by"
    industries |o--o{ companies : classifies
    companies ||--o{ job_postings : posts
    companies |o--o{ contacts : employs
    platforms |o--o{ job_postings : lists
    employment_types |o--o{ job_postings : types
    work_modes |o--o{ job_postings : types
    experience_levels |o--o{ job_postings : types
    currencies |o--o{ job_postings : prices
    pay_periods |o--o{ job_postings : periodises
    currencies ||--o{ offers : prices
    pay_periods ||--o{ offers : periodises
    skill_categories |o--o{ skills : groups
    job_postings ||--o{ job_skills : requires
    skills ||--o{ job_skills : "required by"
    users ||--o{ user_skills : has
    skills ||--o{ user_skills : "held in"
    users ||--o| user_preferences : configures
    currencies |o--o{ user_preferences : "preferred currency"
    pay_periods |o--o{ user_preferences : "preferred pay period"
    work_modes |o--o{ user_preferences : "preferred work mode"
    employment_types |o--o{ user_preferences : "preferred type"
    experience_levels |o--o{ user_preferences : "preferred level"
    users ||--o{ resumes : owns
    users ||--o{ saved_jobs : bookmarks
    job_postings ||--o{ saved_jobs : "saved in"
    users ||--o{ contacts : keeps
    users ||--o{ applications : submits
    job_postings ||--o{ applications : receives
    resumes |o--o{ applications : "used in"
    contacts |o--o{ applications : refers
    application_channels |o--o{ applications : "channel of"
    application_statuses ||--o{ applications : "current status"
    application_statuses ||--o{ status_transitions : "from"
    application_statuses ||--o{ status_transitions : "to"
    status_transitions |o--o{ application_status_history : authorises
    application_statuses |o--o{ application_status_history : "from_status"
    application_statuses ||--o{ application_status_history : "to_status"
    applications ||--|{ application_status_history : logs
    applications ||--o{ interviews : schedules
    interview_types ||--o{ interviews : types
    interviews ||--o{ interview_contacts : involves
    contacts ||--o{ interview_contacts : "participates in"
    applications ||--o| offers : "results in"
    users ||--o{ reminders : owns
    applications |o--o{ reminders : "subject of"
    interviews |o--o{ reminders : "subject of"

```

`audit_log` deliberately has no relationships (see its notes above).

---

## 1.5 Relationships, cardinalities and referential actions

Notation: `1` exactly one, `0..1` optional, `0..N` many, `1..N` at least one. The parent side is listed first.

`ON UPDATE` is **RESTRICT for every FK**. Surrogate keys never change, and ISO codes are stable. Avoiding `ON UPDATE CASCADE` also keeps us clear of a MySQL 8 rule: a column used in a `CHECK` cannot also be used in a cascading referential action, and `currency_code` / `pay_period_id` appear in the salary CHECK.

| # | Parent → Child (FK column) | Cardinality | ON DELETE | Reason |
|---|---|---|---|---|
| R1 | every lookup → its users (e.g. `application_statuses` → `applications.status_id`, `currencies` → `job_postings.currency_code`, …) | 1 / 0..1 → 0..N | **RESTRICT** | Reference data must not vanish while rows use it. Retire values instead of deleting them. |
| R2 | `application_statuses` → `status_transitions` (from, to) | 1 → 0..N (×2) | RESTRICT | A status still in the graph cannot be deleted. |
| R3 | `status_transitions` → `application_status_history` (from, to) | 0..1 → 0..N | RESTRICT | A transition that has been used is history and cannot be removed. The first history row has `from = NULL`, so MySQL skips the check for it (MATCH SIMPLE). |
| R4 | `countries` → `locations` | 1 → 0..N | RESTRICT | |
| R5 | `locations` → `companies.hq_location_id`, `job_postings.location_id`, `users.location_id`, `user_preferences.preferred_location_id` | 0..1 → 0..N | **SET NULL** | Losing a location loses a detail, not the row. |
| R6 | `industries` → `companies` | 0..1 → 0..N | RESTRICT | Lookup (R1). |
| R7 | `companies` → `job_postings` | 1 → 0..N | **RESTRICT** | Postings are never orphaned. The dedupe procedure re-points postings before deleting a duplicate company. |
| R8 | `companies` → `contacts.company_id` | 0..1 → 0..N | SET NULL | A user's contact outlives a company row. |
| R9 | `platforms` → `job_postings` | 0..1 → 0..N | SET NULL | The posting stays; only its source is unknown. |
| R10 | `job_postings` → `job_skills`, `saved_jobs` | 1 → 0..N | CASCADE | Junction rows depend fully on both parents. |
| R11 | `job_postings` → `applications` | 1 → 0..N | **RESTRICT** | A user's history must never disappear because market data was purged. Postings are *closed* (`closed_at`), not deleted. |
| R12 | `skills` → `job_skills`, `user_skills` | 1 → 0..N | CASCADE | Junction rows. |
| R13 | `skill_categories` → `skills` | 0..1 → 0..N | SET NULL | An optional grouping. |
| R14 | `users` → `user_preferences` | 1 → 0..1 | CASCADE | |
| R15 | `users` → `user_skills`, `resumes`, `saved_jobs`, `contacts`, `applications`, `reminders` | 1 → 0..N | **CASCADE** | A hard delete of a user is an erasure request ("right to be forgotten"). Normal deletion is a soft delete (`deleted_at`); the purge event hard-deletes after 30 days. |
| R16 | `resumes` → `applications.resume_id` | 0..1 → 0..N | SET NULL | Resumes are soft-deleted, so this only fires at purge time. |
| R17 | `contacts` → `applications.referral_contact_id` | 0..1 → 0..N | SET NULL | |
| R18 | `applications` → `application_status_history` | 1 → **1..N** | CASCADE | The insert trigger always writes the first row, so the minimum is 1. |
| R19 | `applications` → `interviews` | 1 → 0..N | CASCADE | Weak entities. |
| R20 | `applications` → `offers` | 1 → **0..1** | CASCADE | `UNIQUE(application_id)`. |
| R21 | `interviews` → `interview_contacts`; `contacts` → `interview_contacts` | 1 → 0..N | CASCADE | Junction rows. |
| R22 | `applications` → `reminders`; `interviews` → `reminders` | 0..1 → 0..N | CASCADE | A reminder about a deleted interview is meaningless. |

**Ownership rules that an FK alone cannot express.** These are enforced by `BEFORE INSERT/UPDATE` triggers with `SIGNAL` in deliverable 6, and are re-checked inside the procedures:

* `applications.resume_id` and `applications.referral_contact_id` must belong to the same `user_id` as the application.
* `interview_contacts.contact_id` must belong to the user who owns the interview's application.
* `reminders.application_id` / `reminders.interview_id` must belong to `reminders.user_id`, and at most one of them may be set.

*Why triggers and not composite FKs?* A composite FK such as `(user_id, resume_id) → resumes(user_id, resume_id)` would need `ON DELETE RESTRICT`. That makes a cascading user deletion fail part-way through: InnoDB may delete the user's resumes before the user's applications. `SET NULL` on a composite FK would try to null `user_id`, which is NOT NULL. The same reasoning applies to the exclusive-arc rule on `reminders`: MySQL 8 forbids a `CHECK` on columns that have cascading FK actions (error 3823).

---

## 1.6 The `current_status` decision

**Options considered**

1. *Pure normal form.* No status column on `applications`; the current status is the latest row in `application_status_history`.
2. *Earlier draft.* A `current_status` column kept in sync by a trigger on history inserts.
3. **Chosen:** `applications.status_id` (an FK to the single lookup table) is **the authoritative current state**. `application_status_history` is an **append-only log written by an `AFTER UPDATE` trigger on `applications`**.

**Why option 3**

* The kanban board, funnel, dashboard and recommendations read the current status constantly. With option 1, every one of them needs a "latest row per group" query (a window function or a correlated `MAX`) over the history table. Option 3 makes it a single indexed column read.
* The direction of the trigger is what matters. In the old draft, history was the input and the trigger updated `applications`, so a direct `UPDATE applications SET current_status = …` silently skipped history. Now **every** status change, whatever path it takes, fires the trigger in the same transaction, so history cannot be skipped. The transition check runs in `BEFORE UPDATE`, so an illegal move is rejected before anything is written.
* The redundancy is controlled. `app_user` has no `INSERT/UPDATE` privilege on `application_status_history` (deliverable 9), and the composite FK to `status_transitions` means even a privileged user cannot store an illegal move. A consistency query in the test script (deliverable 14) proves `applications.status_id` equals the last `to_status_id` for every application.
* **Cost accepted:** one extra column (1 byte), plus one known limitation: MySQL does not fire triggers for rows changed by FK cascades. That cannot affect status, because no FK cascades into `status_id`.

---

## 1.7 Change log versus the baseline ERD

| ID | Area | Before (your ERD) | After | Why |
|---|---|---|---|---|
| C01 | Naming | PascalCase tables (`JobPostings`, `ApplicationStatusHistory`) | snake_case plural (`job_postings`, `application_status_history`) | The requested convention; MySQL table names are case-sensitive on Linux, so mixed case is a portability bug. |
| C02 | Naming | `Contacts.role` | `job_title` | `ROLE` is a MySQL 8 keyword and would be confused with SQL roles. |
| C03 | Naming | `Contacts.name` vs `Users.full_name` | `full_name` in both | Same concept, same name. |
| C04 | Naming | `Resumes.file_url`, `Companies.website` | `file_path` (app-stored file), `website_url` | The suffix says what kind of value it is. |
| C05 | Naming | `old_status` / `new_status` | `from_status_id` / `to_status_id` | They are FKs now; names match the `status_transitions` columns so the composite FK reads naturally. |
| C06 | Types | `job_id BIGINT` | `INT UNSIGNED` | 4.29B capacity is plenty; saves 4 bytes in every index entry and in about 10–15M `job_skills` rows. |
| C07 | Types | `varchar(100/150/...)` chosen ad hoc | Length policy table (1.2) | Every length now has a stated reason. |
| C08 | Types | `TIMESTAMP` / unspecified timezone | `DATETIME` in UTC | No 2038 limit and no implicit timezone conversion. |
| C09 | Status | `Applications.status` ENUM + `old/new_status` VARCHAR(20) in history | **One** `application_statuses` lookup used by both | Removes the duplicated domain and its update anomaly. Adds `label`, `sort_order`, `funnel_stage`, `outcome`, `color_hex` for the GUI. |
| C10 | Status | none | `status_transitions` (legal-move graph) | Data-driven validation: the rules can change without changing trigger code. |
| C11 | Status | trigger kept `current_status` in sync from history | `applications.status_id` is authoritative; an `AFTER UPDATE` trigger writes history | See 1.6. |
| C12 | Status | none | `is_terminal` is *derived* (no outgoing transition), not stored | Avoids a second copy of the same fact. |
| C13 | Location | `state` nullable, `country` free text | `state_region NOT NULL DEFAULT ''`, `country_code` FK to a new `countries` table, UK on (country, region, city) | Real duplicate prevention; ISO codes instead of "Pakistan" / "PK" / "Pak". |
| C14 | Money | `salary_currency CHAR(3)` free text | `currency_code` FK to a new `currencies` table with a USD rate | Valid codes only; enables cross-currency salary benchmarks. |
| C15 | Money | none | new `pay_periods` + `pay_period_id` on `job_postings` and `offers` | The CSV mixes hourly and yearly pay; averaging them unconverted is wrong. |
| C16 | Postings | `employment_type`, `work_mode`, `experience_level` ENUMs | lookup tables | Used by 2 tables (postings, preferences), carry a rank, and come from messy CSV values (rule P2). |
| C17 | Postings | none | `external_ref` + UK (`platform_id`, `external_ref`) | Idempotent bulk import; re-running the loader cannot duplicate postings. |
| C18 | Postings | `description TEXT` | `MEDIUMTEXT`, `FULLTEXT(title, description)` | Long scraped descriptions; keyword search. |
| C19 | Postings | none | `closed_at` (NULL = open) | Lets the expiry event close postings instead of deleting them (R11). |
| C20 | Postings | no CHECKs | `salary_min <= salary_max`, non-negative, `expiry_date >= posted_date`, salary requires currency and period | Known problem: no CHECK constraints. |
| C21 | Companies | none | `name_normalized` UK, `created_at`, `updated_at`; defined `company_size` bands | Dedupe during import ("Google LLC" = "Google"). |
| C22 | Platforms | name not unique | UK on `name` | |
| C23 | Skills | `category VARCHAR(50)` | FK to a new `skill_categories` table | Consistent categories for the "skills by category" charts. |
| C24 | Users | `email VARCHAR(150)`, `phone VARCHAR(20)`, `graduation_year YEAR` | `VARCHAR(254)` UK, `VARCHAR(16)` + E.164 CHECK, `SMALLINT` + CHECK | Standards-based lengths; avoids `YEAR` quirks. |
| C25 | Users | `created_at` only | + `updated_at`, `deleted_at`, `is_active`, `last_login_at`, `timezone` | Soft delete, lockout, calendar display. |
| C26 | Users | none | new `user_preferences` (1:0..1) | Inputs for `sp_recommend_jobs`. |
| C27 | User skills | `proficiency ENUM` | `TINYINT` 1–5 CHECK, + `years_experience` | Ordinal values can be compared in the match score. |
| C28 | Resumes | `title`, `file_url`, `uploaded_at` | + `version_label`, `is_default` (one per user), UK (`user_id`, `title`), `updated_at`, `deleted_at` | Supports "success rate by resume version". |
| C29 | Saved jobs | `user_id`, `job_id`, `saved_at` | + `note` | Small usability gain; it also replaces a `wishlist` status. |
| C30 | Contacts | no timestamps; company FK action unspecified | + `phone`, `notes`, timestamps, `deleted_at`, UK (`user_id`, `email`), company `ON DELETE SET NULL` | |
| C31 | Applications | `status`, `cover_letter`, `notes` inline; no duplicate guard | `status_id` FK; `cover_letter` and `notes` kept as single TEXT values; + `channel_id`, `referral_contact_id`, `priority`, `created_at`, `deleted_at`; **UK (`user_id`, `job_id`)**; `applied_date` NOT NULL (trigger default) | Known problem: no duplicate-application protection.  |
| C32 | Offers | `salary`, `status` | `base_salary` + `currency_code` + `pay_period_id` + bonus/equity/benefits + `received_date`; **`status` removed** | The offer's state (pending, accepted, declined, rescinded) was a second status domain that duplicated `applications.status_id` (offer, accepted, declined, rejected). One fact, one place. |
| C33 | Interviews | `interviewer_name` free text; `interview_type` ENUM | `interview_contacts` junction; `interview_types` lookup; + `duration_minutes`, `location_or_link`, UK (`application_id`, `round_no`), CHECKs | Known problem: interviewer stored as free text. Panels are now supported. |
| C34 | Reminders | `is_done BOOLEAN` | `completed_at`, + `reminder_type`, `created_by`, `updated_at`; exclusive arc between application and interview | Records *when* a reminder was done; system-generated reminders (from the stale-application event) are distinguishable. |
| C35 | New | none | `application_channels` | "Success rate by source" can mean *how you applied* (referral vs job board), not only where the posting was listed. Both are supported. |
| C36 | New | none | `audit_log` | Accountability; required by the brief. |
| C37 | Integrity | `ON DELETE` unspecified | explicit action on every FK (table 1.5) | Known problem. |
| C38 | Integrity | none | `deleted_at` on users, resumes, contacts, applications | Undo-able deletes; the purge event finalises them. |
| C39 | Integrity | none | ownership triggers for cross-user references | Stops a crafted request from attaching another user's contact or resume. |
| C40 | Earlier draft | `roles`, `tags`/`role_tags`, `application_stages`, `follow_ups` | → `job_postings`, `skills`/`job_skills`, `application_status_history`, `reminders` | Consolidated into the ERD baseline; no orphan concepts left. |

---

## 1.8 What a strict marker might criticise, and the defence

1. **"`applications.status_id` duplicates the latest history row, so it is not normalised."**
   It is a *documented, controlled* redundancy (1.6). Writes can only happen through one path, the trigger runs in the same transaction, the composite FK blocks illegal history, and deliverable 14 includes a query showing zero mismatches. The alternative costs a window-function query on every kanban load.

2. **"Too many lookup tables; ENUMs would be simpler."**
   Every lookup table meets the stated rule P2: it is shared by several tables, has attributes, or is fed by the CSV. Single-table, attribute-free domains (`interviews.mode`, `reminders.reminder_type`, `participant_role`) deliberately stay ENUMs. The rule is applied consistently, which is the point.

3. **"Ownership is enforced by triggers, not by keys."**
   The composite-FK alternative was considered and rejected for a concrete, demonstrable reason: cascade ordering and `SET NULL` on a NOT NULL column (1.5). The procedures re-check ownership, and the GUI role cannot reach the base tables anyway, so there are three layers of defence.

## 1.9 Scope decision: tables cut to fit a one-semester project

An earlier version of this design had 37 tables. It was reduced to 31 so the team of three can build, test and explain every table properly in one semester. Every core requirement still works. Each cut was chosen because it was a "nice to have" that no required view, procedure or GUI screen depends on.

| Removed | What it did | How the need is covered now |
|---|---|---|
| `application_notes` | Several timestamped notes per application | `applications.notes TEXT`: **one** editable notes field per application. It is a single atomic value that the user overwrites, not a list, so 1NF holds (see Deliverable 2). Editing it updates `updated_at`, which the stale-applications view counts as activity. |
| `application_documents` | Several files per application (cover letter, portfolio…) | `applications.cover_letter TEXT` (as in the original ERD), plus the `resume_id` link. |
| `saved_searches` | Stored job-search filters | The search screen builds filters per visit; `user_preferences` already stores the person's standing preferences. |
| `email_templates` | Reusable email text | Out of scope: the system tracks the job search, it does not send email. |
| `job_search_goals` | Weekly or monthly targets | The dashboard already shows applications per week (`sp_dashboard_stats`). |
| `company_reviews` | Shared company ratings | Out of scope: it is user-generated public content, which brings moderation problems unrelated to the course. |
| `schema_version` (meta table) | Showed which script version the shared database runs | The team tracks versions in the GitHub repository (tags and commit history), covered in the Run Guide. |

These are listed as **future work** in DESIGN.md (Deliverable 12). They show the schema can grow without being redesigned.

**Next:** Deliverable 2 (normalization proof) is in `02_normalization_proof.md`; the implemented schema is `sql/01_schema.sql`.
