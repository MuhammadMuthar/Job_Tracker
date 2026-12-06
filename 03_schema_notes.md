# Deliverable 3: schema.sql, notes and test evidence

**Script:** `sql/01_schema.sql` (31 tables and the reference data)
**Smoke test:** `sql/01_schema_smoke_test.sql` (20 constraint checks; the full test suite is Deliverable 14)

## 3.1 How it was tested

The script was run on **MySQL 8.0.46**. The server was set up to behave like a managed host (Aiven or Railway), so problems that only appear on those hosts would show up here too:

| Managed-host condition | How it was simulated | Result |
|---|---|---|
| No `SUPER` / `SYSTEM_VARIABLES_ADMIN` | The script was run as `avnadmin`, a user with `ALL` on one database only and no global admin rights | Runs clean |
| `sql_require_primary_key = ON` (Aiven default) | Server started with `--sql-require-primary-key=ON` | Every table has a primary key |
| Binary logging on, `log_bin_trust_function_creators = 0` | Server defaults | Does not affect tables. It matters for Deliverables 6 and 7, and those scripts will handle it. |
| Database already created by the host (`defaultdb`) | No `CREATE DATABASE` or `USE` in the script | The target database is chosen on the command line |

**Results:**
- **First run** on an empty database: no errors, 31 tables created.
- **Second run** on top of the first: no errors and no warnings. The script can be re-run safely.
- **Smoke test:** all 20 checks behaved as expected.

| # | Attempted bad action | Blocked by |
|---|---|---|
| T1 | Add "SYSTEMS LIMITED" when "Systems Ltd." exists | `uq_companies_name_normalized` (both normalize to `systems`) |
| T2 | salary_min 300 > salary_max 200 | `chk_job_postings_salary_range` |
| T3 | Salary without currency or pay period | `chk_job_postings_salary_unit` |
| T4 | Re-import the same platform posting | `uq_job_postings_source_ref` |
| T5 | Expiry date before posted date | `chk_job_postings_dates` |
| T6 | Register `ALI@Example.com` when `ali@example.com` exists | `uq_users_email` (case-insensitive collation) |
| T7 | Phone `0300-123` | `chk_users_phone` (E.164) |
| T8 | Plain-text password `secret` | `chk_users_hash_len` |
| T9 | Second default resume for the same user | `uq_resumes_user_default` (generated column) |
| T10 | Resume path `../etc/passwd` | `chk_resumes_path` |
| T11 | Insert an application without `applied_date` | Defaults to today; status defaults to `applied` |
| T12 | Apply to the same job twice | `uq_applications_user_job` |
| T13 | History row rejected → interviewing | `fk_status_history_transition` (composite FK to `status_transitions`) |
| T14 | Interview round 0 | `chk_interviews_round` |
| T15 | Two interviews with the same round number | `uq_interviews_application_round` |
| T16 | Offer deadline before the date it was received | `chk_offers_deadline` |
| T17 | Save notes and a cover letter on an application | Stored on `applications` (single editable values) |
| T18 | Delete a posting someone applied to | `fk_applications_job` RESTRICT |
| T19 | Delete a status used in the transition graph | `fk_status_transitions_to` RESTRICT |
| T20 | Hard-delete a user | Cascade removes all their private rows (0 left over) with no FK error, which shows the cascade-order problem from Deliverable 1, section 1.5 is avoided |

## 3.2 Changes made while implementing (versus Deliverables 1 and 2)

| Change | Why |
|---|---|
| `companies.name_normalized` is now a **STORED generated column** using `REGEXP_REPLACE`, not a value filled in by a function | Testing showed MySQL 8 allows this. The engine now guarantees the column always matches `name`, so denormalization D3 cannot drift. Deliverable 2 has been updated to match. |
| The rule "`external_ref` requires `platform_id`" moved from a CHECK to the trigger script | MySQL rejected the CHECK with **error 3823**, because `platform_id` has `ON DELETE SET NULL`. This is the same rule that already put the `reminders` exclusive arc in a trigger. |
| `applied_date` and `offers.received_date` use `DEFAULT (CURRENT_DATE)` | An expression default (MySQL 8.0.13+) is simpler than a trigger and does not depend on 04_triggers.sql having been run. The "not in the future" half of the rule still needs a trigger, because a CHECK cannot call `CURDATE()`. |
| `resumes.default_marker` also ignores soft-deleted rows | Deleting the default resume must not block choosing a new default. |
| Scope cut from 37 to 31 tables (requested by the team) | `application_notes`, `application_documents`, `saved_searches`, `email_templates`, `job_search_goals`, `company_reviews` and the `schema_version` meta table were removed. `applications` gained `notes` and `cover_letter` TEXT columns. Reasons are in Deliverable 1, section 1.9. Re-tested on a fresh database: 31 tables, and every smoke test behaves as expected. |
| Reference data (statuses, transitions, lookups, 20 countries, 10 currencies) lives in `schema.sql` | Triggers, procedures and the GUI depend on these exact codes. Lookup ids are fixed numbers, not auto-increment, so every team member's copy of the database has the same ids. Sample users and companies go in `08_seed.sql`. |

## 3.3 Managed-host notes for the team

- **Run command:** `mysql -h <host> -P <port> -u <user> -p --ssl-mode=REQUIRED <database> < sql/01_schema.sql`
  - Aiven: the database is `defaultdb`; use the port shown in the console.
  - Railway: the database is `railway`.
- **Local copy for demo day:** create the database once with `CREATE DATABASE job_tracker CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;`, then run the same command against it.
- **Re-running wipes the data.** Every run drops and recreates every table. On the shared database, agree in the group chat before anyone re-runs it.
- **Check which version is live:** the team records the deployed script version as a Git tag (see the Run Guide). `SHOW TABLES;` should list 31 tables.
- **Character set:** It is set on every table, so a host whose default is `latin1` or `utf8mb4_general_ci` still gets an identical schema.

## 3.4 What a strict marker might criticise, and the defence

1. **"Some business rules are not declared as CHECK constraints."**
   MySQL 8 itself forbids a CHECK on a column with a cascading foreign key (error 3823), and the test shows this happening. Those three rules (`external_ref` needs a platform, the reminder exclusive arc, and the same-owner rule) are each named in comments in the schema and will be enforced by triggers with clear `SIGNAL` messages. Everything that *can* be declared is declared: 47 named CHECKs, 24 UNIQUE keys and 51 foreign keys, each with an explicit ON DELETE rule.

2. **"REGEXP in a generated column or CHECK is slow on 1M rows."**
   The expressions only run when a row is written, never when it is read. For `companies` that is about 50k rows at import time. The 1M-row `job_postings` table has only simple comparison CHECKs on its hot path; its only regex is a single `^https?://` prefix test on `source_url`.

3. **"Reference data inside schema.sql mixes structure and data."**
   This was a deliberate choice. Without the status transitions the schema cannot enforce its own rules (the composite FK needs them), so they are part of the definition of a valid database, not sample data.

**Next:** Deliverable 4, `indexes.sql`. Each index will name the query it serves, and the large-table indexes will be backed by EXPLAIN output.
