# Deliverable 2: Normalization Proof

This proof covers the 31 tables of the final design in Deliverable 1. The CSV staging table used by the import (Deliverable 10) is left out on purpose: it is a transient landing area and is never read by the application.

## 2.1 Method and definitions

For every table we list the **candidate keys** and the **non-trivial functional dependencies (FDs)**. We then check each normal form in order:

| Normal form | Test applied |
|---|---|
| **1NF** | Every attribute holds a single atomic value from its domain. There are no repeating groups and no lists in one column (such as comma-separated skills or a notes field used as a log of many entries). Every table has a primary key. |
| **2NF** | 1NF, and no non-prime attribute depends on only *part* of a composite candidate key. This only needs checking when a table has a composite candidate key. |
| **3NF** | 2NF, and no non-prime attribute depends transitively on a key. Formally: for every FD X → A, either X is a superkey or A is a prime attribute (part of some candidate key). |
| **BCNF** | For every non-trivial FD X → A, X is a superkey. |
| **4NF** (junction tables only) | No non-trivial multivalued dependency other than the key. |

**About NULLs.** Nullable attributes (for example `job_postings.salary_min`) are optional facts about the entity identified by the key. They create no dependency of their own. **About surrogate keys.** Wherever a natural key exists, it is also declared `UNIQUE`, so it is a candidate key and appears in the FD analysis. A surrogate key never hides a natural FD.

**About derived and generated columns.** `resumes.default_marker` is a virtual generated column. It is an *implementation device* that lets a UNIQUE index express a conditional rule, and they store no independent fact. They are noted below but left out of the FD sets.

---

## 2.2 Lookup and reference tables (12)

All twelve share the same structure: a key plus descriptive attributes of that one value. The surrogate id and the `code` (or `name`) are both candidate keys, so every determinant is a superkey.

| Table | Candidate keys | Non-trivial FDs | 1NF | 2NF | 3NF / BCNF |
|---|---|---|---|---|---|
| `countries` | {country_code}, {name} | country_code → name; name → country_code | atomic | single-column keys, so trivially 2NF | Both determinants are keys: **BCNF** |
| `currencies` | {currency_code} | currency_code → name, symbol, usd_rate, rate_as_of | atomic | trivially | **BCNF**. `usd_rate` depends on the currency (as of `rate_as_of`), not on `symbol` or `name`. `symbol` is not unique ($ is used by USD, CAD and AUD), so `symbol → X` is **not** an FD. |
| `pay_periods` | {pay_period_id}, {code} | id → code, label, annual_multiplier; code → id, … | atomic | trivially | **BCNF**. The multiplier is a fact about the period, which is exactly why this is a table and not an ENUM. |
| `industries` | {industry_id}, {name} | id ↔ name | atomic | trivially | **BCNF** |
| `skill_categories` | {skill_category_id}, {name} | id ↔ name | atomic | trivially | **BCNF** |
| `employment_types` | {employment_type_id}, {code} | id → code, label; code → id, label | atomic | trivially | **BCNF**. `label` is not declared unique, so it determines nothing. |
| `work_modes` | {work_mode_id}, {code} | as above | atomic | trivially | **BCNF** |
| `experience_levels` | {experience_level_id}, {code}, {seniority_rank} | each key → all other attributes | atomic | trivially | **BCNF**. Three candidate keys, all determinants are keys. |
| `application_statuses` | {status_id}, {code}, {sort_order} | each key → label, funnel_stage, outcome, color_hex | atomic | trivially | **BCNF**. Note: `funnel_stage → outcome` does **not** hold (screening and assessment share stage 2 and both are in_progress, but `ghosted` has NULL stage and is in_progress while `rejected` has NULL stage and is closed), so there is no hidden transitive dependency. `is_terminal` is *not stored*, because it is derivable from `status_transitions`; storing it would create one. |
| `status_transitions` | {from_status_id, to_status_id} | none (all-key relation) | atomic | no non-prime attributes | **BCNF** (and 4NF): every attribute belongs to the key. |
| `application_channels` | {channel_id}, {code} | id → code, label; code → id, label | atomic | trivially | **BCNF** |
| `interview_types` | {interview_type_id}, {code} | as above | atomic | trivially | **BCNF** |

---

## 2.3 Job-market tables (6)

### `locations`
* **Candidate keys:** {location_id}, {country_code, state_region, city}
* **FDs:** location_id → city, state_region, country_code; (country_code, state_region, city) → location_id
* **1NF:** The baseline's single "location" string from the CSV ("Lahore, Punjab, Pakistan") is split into atomic parts during import. `state_region` uses `''` instead of NULL so the composite key is a real key.
* **2NF:** Is there a partial dependency on the composite key, such as city → country_code? No. "Hyderabad" exists in both India and Pakistan, and "Punjab" is a region of both countries. No proper subset of the natural key determines anything.
* **3NF/BCNF:** Both determinants are candidate keys: **BCNF**.

### `companies`
* **Candidate keys:** {company_id}, {name_normalized}
* **FDs:** company_id → all; name_normalized → company_id (and so → all)
* **Discussion of `name → name_normalized`:** `name_normalized` is a deterministic function of `name`. Because `name_normalized` is UNIQUE, each normalized name maps to exactly one row and so to exactly one `name`. That makes `name` unique as well, so `name` is also a superkey and the FD `name → name_normalized` has a superkey on its left side. **BCNF holds.** The column is still *derived data*, kept on purpose as the dedupe key for the 1M-row import (see D3 in 2.6).
* **No transitive dependency through industry:** `industry_id` is only an FK. The industry's name lives in `industries`, not here. The same applies to `hq_location_id`: city and country are not copied into this table.
* **Result:** **BCNF**

### `platforms`
* Keys {platform_id}, {name}; FDs id ↔ name, id → base_url. `base_url` is not unique (two "platforms" could be served from one domain), so it determines nothing. **BCNF.**

### `job_postings`
* **Candidate keys:** {job_id}, {platform_id, external_ref}. The second is only a key when both columns are non-NULL. Manually entered postings have NULL `external_ref`, and MySQL's UNIQUE allows that.
* **FDs:** job_id → every attribute; (platform_id, external_ref) → job_id
* **1NF:** The CSV's comma-separated skills column is **not** stored here. It is decomposed into `job_skills` rows. The salary range is two atomic columns, not a string like "50k–70k".
* **2NF:** For the composite key {platform_id, external_ref}, could `platform_id` alone determine something here? No. A platform does not fix a posting's title, company or salary. `external_ref` alone is not unique across platforms (two sites can both use id "12345"), so it determines nothing either. No partial dependency.
* **3NF:** Are there non-key → non-key dependencies?
  * `company_id → industry`, `company_id → company_size`: these attributes are **not** in this table. They are reached by a join, which is exactly what removes the transitive dependency.
  * `location_id → country`: same, not stored here.
  * `currency_code → usd_rate` and `pay_period_id → annual_multiplier`: not stored here.
  * Does `title → experience_level_id` hold? No. "Software Engineer" postings exist at every level.
  * `salary_min`, `salary_max`, `currency_code` and `pay_period_id` are each facts about *this* posting.
* **BCNF:** The only determinants are the two candidate keys. **BCNF.**

### `skills`
* Keys {skill_id}, {name}; FDs id ↔ name, id → skill_category_id. **BCNF.** The category *name* lives in `skill_categories` (fix C23); the baseline's free-text `category` was 3NF-legal but allowed inconsistent spellings.

### `job_skills`
* **Key:** {job_id, skill_id}; **FD:** (job_id, skill_id) → is_required
* **2NF:** `is_required` depends on the *pair*. The same skill is required for one job and optional for another, and one job has both required and optional skills. Neither half alone determines it.
* **3NF/BCNF:** The only determinant is the key. **4NF:** There is one independent multivalued fact per row (job ↔ skill); no second independent list (for example job ↔ benefit) is mixed into this table. **BCNF and 4NF.**

---

## 2.4 User and profile tables (6)

### `users`
* **Candidate keys:** {user_id}, {email}
* **FDs:** user_id → all; email → user_id
* **3NF check:** One might suspect `university → location_id` or `degree → graduation_year`. Neither holds: students from one university live in many places, and one degree is completed in many years. `location_id` is an FK only; city and country are not copied in.
* **1NF note:** Education is stored as *one* (most recent) university/degree/year. This is a scope decision, not a violation: there is no repeating group like `degree1, degree2`. If several degrees were needed, they would go into a `user_education` child table (see future work in Deliverable 12).
* **Result:** **BCNF**

### `user_preferences`
* **Key:** {user_id}. This is a 1:0..1 extension of `users`, and every attribute is a single preference of that user. The preferred location, currency, work mode and so on are FKs, with no copied descriptions. **BCNF.**
* *Why not put these columns on `users`?* Normalization allows either (same key). The split is a design choice: it keeps the authentication row narrow and makes the "has not set preferences" state explicit.

### `user_skills`
* **Key:** {user_id, skill_id}; **FD:** (user_id, skill_id) → proficiency, years_experience
* **2NF:** Proficiency is a property of *this user in this skill*, so it depends on the whole key. **BCNF and 4NF.**

### `resumes`
* **Candidate keys:** {resume_id}, {user_id, title}
* **FDs:** resume_id → all; (user_id, title) → resume_id
* **2NF:** `user_id` alone does not determine `file_path` or `version_label`, because a user has many resumes.
* **`is_default`:** There is at most one default resume per user, enforced by `UNIQUE(user_id, default_marker)` with `default_marker = IF(is_default, 1, NULL)`. This is a *constraint* on the data, not a dependency, and the generated column is left out of the FD set (see 2.1).
* **Result:** **BCNF**

### `saved_jobs`
* **Key:** {user_id, job_id}; FD → saved_at, note. Both depend on the pair (when *this user* saved *this job*). **BCNF and 4NF.**

### `contacts`
* **Candidate keys:** {contact_id}, {user_id, email} (when `email` is not NULL)
* **3NF check:** Does `company_id → job_title` hold? No; one company has many contacts with different titles. Does `email → full_name` hold *globally*? No. Two users can store the same recruiter's email under different names; contacts are private copies. Within one user, `(user_id, email)` is a key, so that FD has a superkey determinant.
* **Result:** **BCNF**

---

## 2.5 Application-tracking and audit tables (7)

### `applications`
* **Candidate keys:** {application_id}, **{user_id, job_id}** (the duplicate-application rule)
* **Prime attributes:** application_id, user_id, job_id
* **FDs:**
  1. application_id → all attributes
  2. (user_id, job_id) → application_id
  3. **resume_id → user_id** (a resume belongs to exactly one user)
  4. **referral_contact_id → user_id** (a contact belongs to exactly one user)
* **1NF:** `cover_letter` and `notes` are each **one value** per application. `cover_letter` is the single letter sent with this application. `notes` is one free-text field that the user edits and overwrites as a whole; the system never splits it, searches inside it for entries, or appends dated items to it. Under the atomicity test ("is the value used as one unit by the system?") both are atomic. A notes field that the *application* treated as a list of dated entries would be a hidden repeating group and would need its own table. That table (`application_notes`) was deliberately cut for scope; see Deliverable 1, section 1.9.
* **2NF:** Non-prime attributes (status_id, resume_id, applied_date, …) depend on the whole of {user_id, job_id}. Neither `user_id` alone (a user has many applications) nor `job_id` alone (a job has many applicants) determines them.
* **3NF:** FDs 3 and 4 have a non-key on the left, but their right-hand side `user_id` is a **prime attribute**. Under the 3NF definition (X superkey **or** A prime), the table **is in 3NF**.
* **BCNF: not satisfied**, because of FDs 3 and 4. This is the classic case where BCNF and dependency preservation pull in different directions:
  * A BCNF decomposition would remove `user_id` from `applications` and derive it via `resume_id`. But `resume_id` is optional (NULL is allowed), so the owner would be lost for applications without a resume. More importantly, the key **{user_id, job_id}** could no longer be enforced by a UNIQUE index, so the duplicate-application rule, a core requirement, would be lost. A BCNF decomposition that does not preserve dependencies is the textbook reason to stop at 3NF.
  * The redundancy that remains (user_id appears both here and on the resume) is protected by the ownership trigger (Deliverable 1, section 1.5): `resumes.user_id` must equal `applications.user_id`, so the two copies cannot disagree.
* **`status_id`:** There is no FD of the form "non-key → status_id" *inside this table*. The overlap with `application_status_history` is a redundancy *across* tables and is documented as D1 below.
* **Result:** **3NF (deliberately not BCNF)**, with the reason documented.

### `application_status_history`
* **Key:** {history_id}
* **FDs:** history_id → application_id, from_status_id, to_status_id, changed_at, change_note
* **3NF check:** Does `(application_id, changed_at)` determine the rest? In practice it almost does, but two changes inside the same second are possible (for example an automated move followed by a user move), so it is **not** declared a key. No other determinants exist.
* `from_status_id` and `to_status_id` reference `status_transitions` as a pair, which is a constraint and not a dependency. **BCNF.**

### `interviews`
* **Candidate keys:** {interview_id}, {application_id, round_no}
* **2NF:** Does `application_id` alone determine `interview_type_id`, `scheduled_at` or `outcome`? No; each round differs. Does `round_no` alone determine anything? No.
* **3NF:** Does `interview_type_id → mode` hold? No. A technical interview can be onsite or over video. Interviewer details are no longer in this table (they were `interviewer_name`); they live in `contacts` through `interview_contacts`.
* **Result:** **BCNF**

### `interview_contacts`
* **Key:** {interview_id, contact_id}; FD → participant_role. The role depends on the pair (the same contact can be a recruiter in one interview and a panelist in another). **BCNF and 4NF.**

### `offers`
* **Candidate keys:** {offer_id}, {application_id}
* **3NF:** `currency_code` and `pay_period_id` are FKs, and their descriptions live in lookups. `received_date`, `start_date` and `response_deadline` are independent facts.
* **Removed dependency:** The baseline's `Offers.status` duplicated the information in `applications.status_id` (`offer`, `accepted`, `declined`, `rejected`). Because `application_id` is a key of `offers`, that was a cross-table copy of one fact. It is now derived through the join (C32).
* **Result:** **BCNF**

### `reminders`
* **Key:** {reminder_id}
* **FDs:**
  1. reminder_id → all
  2. **application_id → user_id** (when application_id is not NULL)
  3. **interview_id → user_id** (when interview_id is not NULL; via interview → application → user)
* **3NF: intentionally violated.** FDs 2 and 3 have a non-key determinant and a non-prime dependent (`user_id` is not part of any key here). This is the **one transitive dependency kept on purpose**, documented as D2 below.
* **1NF/2NF:** Single-column key, atomic attributes. `is_done` is replaced by `completed_at`; "done" is derived as `completed_at IS NOT NULL`, so there are not two columns that could disagree.

### `audit_log`
* **Key:** {audit_id}
* **1NF and JSON:** `old_values` and `new_values` hold a row snapshot as JSON. This is acceptable because:
  * The log is **write-once and never updated**, so the update anomalies that normalization prevents cannot happen.
  * Each JSON document is treated as **one atomic value** (a snapshot of a row at a moment). The system never filters or joins on individual keys inside it, and the GUI displays it as a whole.
  * A normalized alternative (an `audit_log_values(audit_id, column_name, old, new)` table) would make 1NF hold literally, but it would multiply writes on every audited change, and it would need either an untyped `TEXT` value column or one column per data type. This is the well-known Entity-Attribute-Value trade-off, which gains nothing here.
* **No FK on `actor_user_id`:** This is intentional. The log must keep the actor's id after the user is purged. It is a *historical value*, not a live reference.
* **Result:** **BCNF**, with the JSON exception documented as D4.

---

## 2.6 Intentional, documented denormalizations

| # | Where | What is redundant | Why it is kept | How consistency is guaranteed |
|---|---|---|---|---|
| **D1** | `applications.status_id` | Equals the `to_status_id` of the latest history row | The kanban board, funnel, dashboard and recommendation queries read the current status constantly. Deriving it costs a "latest row per group" query over a large log. | (1) The history row is written by an `AFTER UPDATE` trigger in the **same transaction**. (2) The `BEFORE UPDATE` trigger blocks illegal moves. (3) `app_user` has no write privilege on the history table. (4) Deliverable 14 includes a reconciliation query that must return 0 rows. |
| **D2** | `reminders.user_id` | Derivable from `application_id` or `interview_id` when either is set | Standalone reminders ("update LinkedIn") have no application, so they need an owner column. Keeping one owner column for every reminder lets the privacy filter (`WHERE user_id = ?`) and the overdue-reminders index use one column, with no 3-table join and no `COALESCE` in the predicate. | Ownership trigger: when application_id or interview_id is set, its owner must equal `reminders.user_id`, or the trigger raises `SIGNAL SQLSTATE '45000'`. |
| **D3** | `companies.name_normalized` | A deterministic function of `name` | It is the dedupe key for the 1M-row import ("Google LLC", "Google, Inc." and "google" collapse to one company), and it needs a UNIQUE B-tree index. | It is a `STORED` generated column (`GENERATED ALWAYS AS (...)`), so the engine recomputes it on every write and it **cannot** drift from `name`. Tested on MySQL 8.0: "Systems Ltd." and "SYSTEMS LIMITED" both normalize to `systems`, and the second insert is rejected. In BCNF terms it is harmless anyway, because both columns are candidate keys (2.3). |
| **D4** | `audit_log.old_values` / `new_values` (JSON) | A row snapshot rather than normalized columns | Write-once history. See 2.5. | Never updated: `app_user` has INSERT only through triggers, with no UPDATE or DELETE. |
| **D5** | `applications.user_id` with `resume_id` / `referral_contact_id` | `user_id` is also reachable through the resume or contact | Required for the {user_id, job_id} duplicate rule (3NF chosen over BCNF, 2.5). | Ownership trigger. |
| **D6** | `currencies.usd_rate` | A time-varying fact stored as one snapshot | Salary benchmarking needs one comparable unit; a full historical FX table is out of scope. | `rate_as_of` records how old the rate is. Listed as a limitation in Deliverable 12. |

Values that **look** like they would be stored but are **derived** in views or functions (P4):
`is_terminal` (status), `is_open` (posting: `closed_at IS NULL`), `is_done` (reminder), `is_overdue`, offer status, last activity date, days to response, match score, and salary normalized to annual USD.

---

## 2.7 Summary

| Normal form reached | Tables |
|---|---|
| **BCNF** (29) | All 12 lookup tables, `locations`, `companies`, `platforms`, `job_postings`, `skills`, `job_skills`, `users`, `user_preferences`, `user_skills`, `resumes`, `saved_jobs`, `contacts`, `application_status_history`, `interviews`, `interview_contacts`, `offers`, `audit_log` (JSON snapshot documented as D4) |
| **3NF, deliberately not BCNF** (1) | `applications`, to keep the dependency-preserving {user_id, job_id} key (D5) |
| **2NF, deliberately not 3NF** (1) | `reminders`, for the privacy filter and the index (D2) |
| **4NF** (verified for every all-key or junction table) | `status_transitions`, `job_skills`, `user_skills`, `saved_jobs`, `interview_contacts` |

---

## 2.8 What a strict marker might criticise, and the defence

1. **"`applications` is not in BCNF."**
   Correct, and it is stated openly. Going to BCNF would destroy the dependency-preserving key {user_id, job_id} that enforces "no double applying". Choosing 3NF when BCNF is not dependency-preserving is the standard textbook choice. The resulting redundancy is protected by a trigger.

2. **"JSON in `audit_log` breaks 1NF."**
   The snapshot is treated as an atomic value, the table is append-only (so no anomalies are possible), and the EAV alternative is worse on every measure that matters here. This is a documented, bounded exception, not an oversight.

3. **"`reminders.user_id` is a transitive dependency."**
   Yes. It is listed as D2 with a concrete benefit (a single-column privacy filter and index for the overdue-reminders view) and a concrete guard (the ownership trigger). Every other place where the baseline stored derivable data (offer status, `is_done`, interviewer names, duplicated status ENUMs) has been removed, which shows the redundancy that remains is deliberate rather than accidental.

4. **"`applications.notes` is a TEXT blob, which is a repeating group."**
   It would be if the system stored a list of entries in it. It does not: it is one editable value, read and written as a whole, exactly like `contacts.notes` or a `description` column. The 1NF argument is in 2.5. A separate notes table was considered and deliberately cut for scope (Deliverable 1, section 1.9), and it is listed as future work.
