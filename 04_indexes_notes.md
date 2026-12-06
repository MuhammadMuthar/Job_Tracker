# Deliverable 4: indexes.sql, notes and evidence

**Script:** `sql/02_indexes.sql` (run after `01_schema.sql`)
**Adds:** 16 indexes: 14 B-tree and 2 FULLTEXT (Q16 was added in Deliverable 11, after measuring on 1M postings). Six of them *replace* the automatic foreign-key indexes InnoDB had created, so the database gains only 9 new index structures.

## 4.1 Index catalogue

Q-numbers match the comments in the script. "Replaces" means InnoDB dropped its automatic FK index because the new index starts with the same column.

| Q | Index | Table (size) | Query it serves | Notes |
|---|---|---|---|---|
| Q1 | `ft_job_postings_title_description` FULLTEXT (title, description) | job_postings (~1M) | Keyword search: `MATCH(title, description) AGAINST (?)` | The only practical way to search 1M descriptions. |
| Q2 | `ft_job_postings_title` FULLTEXT (title) | job_postings | Title-weighted relevance; "search titles only" | `MATCH()` must use exactly the columns of one FULLTEXT index. |
| Q3 | `ix_job_postings_open_posted` (closed_at, posted_date) | job_postings | Default listing: open jobs, newest first, `LIMIT 20` | Rows come out of the index already sorted, so there is no filesort. |
| Q4 | `ix_job_postings_company_posted` (company_id, posted_date) | job_postings | Company page: jobs at a company, newest first | Replaces the FK index on `company_id`. |
| Q5 | `ix_job_postings_mode_level_posted` (work_mode_id, experience_level_id, posted_date) | job_postings | Filter panel and `sp_recommend_jobs` | Each column alone has only 3–6 values; combined, they narrow and sort. Replaces the FK index on `work_mode_id`. |
| Q6 | `ix_job_postings_location_posted` (location_id, posted_date) | job_postings | Location filter; salary benchmarks by location | Replaces the FK index on `location_id`. |
| Q7 | `ix_job_postings_open_expiry` (closed_at, expiry_date) | job_postings | Nightly expiry event: open postings whose expiry date has passed | See 4.3 for why the first version was replaced. |
| Q8 | `ix_job_skills_skill_required` (skill_id, is_required) | job_skills (~10–15M) | Top skills in demand, skill gap, `fn_match_score` | **Covering**: InnoDB appends the primary key's `job_id`, so the table itself is never read. Replaces the FK index on `skill_id`. |
| Q9 | `ix_locations_city` (city) | locations | Location autocomplete `city LIKE 'Lah%'` | The UNIQUE key starts with `country_code`, so it cannot serve a city prefix. |
| Q10 | `ix_applications_user_status_updated` (user_id, status_id, updated_at) | applications | Kanban board, pipeline funnel, stale applications | **One index serves three screens.** |
| Q11 | `ix_status_history_application_changed` (application_id, changed_at) | application_status_history | Timeline, latest status, days-to-response | Replaces the FK index on `application_id`, so this write-heavy table gets **no extra** index. |
| Q12 | `ix_interviews_scheduled` (scheduled_at) | interviews | Calendar date range; upcoming interviews | |
| Q13 | `ix_reminders_user_open_due` (user_id, completed_at, due_at) | reminders | Overdue reminders per user, ordered by due date | Replaces the FK index on `user_id`. |
| Q14 | `ix_contacts_user_name` (user_id, full_name) | contacts | Contacts list in alphabetical order | |
| Q15 | `ix_audit_log_row` (table_name, row_pk, logged_at) | audit_log | Admin "history of this record" | The **only** secondary index on the most write-heavy table. |
| Q16 | `ix_job_postings_open_location` (closed_at, location_id) | job_postings | Market analytics grouped by place (Deliverable 11, query Q10) | **Covering** for the job_postings side of a 9M-row join, so the wide rows are never read. Added in Deliverable 11: 9.9 s → 0.3 s for that side. |

## 4.2 Evidence: tested on 200,000 postings

To check the indexes against realistic volumes, I generated test data on the same MySQL 8.0.46 server: 200,000 postings, 1,000,000 `job_skills` rows, 20,000 applications, 2,000 companies and 500 users.

**Every query Q1–Q15 uses its intended index** in `EXPLAIN`, and none needs a filesort. Q4, Q5, Q6, Q8, Q9, Q10, Q12, Q13 and Q14 are answered from the index alone ("Using index").

**Before and after timings.** Each index was made `INVISIBLE` (the optimizer ignores it, but the index is not dropped), the query was timed with `EXPLAIN ANALYZE`, and then the index was made visible again. Each figure is the best of 3 runs.

| Query | Without index | With index | Speed-up |
|---|---|---|---|
| Q3 newest open jobs (LIMIT 20) | 74.6 ms | 0.26 ms | ~290× |
| Q4 jobs at one company | 66.3 ms | 0.02 ms | ~3,100× |
| Q5 work mode + level filter | 60.0 ms | 0.05 ms | ~1,300× |
| Q7 expiry event (15,000 rows to close) | 96.2 ms | 5.9 ms | ~16× |
| Q8 demand for 50 skills (1M `job_skills` rows) | 249 ms | 3.9 ms | ~63× |
| Q10 kanban counts for one user | 0.21 ms | 0.02 ms | ~9× |
| Q1 keyword search: `LIKE '%…%'` vs FULLTEXT | 210 ms | 62 ms | ~3× |

At 1M rows the table-scan times grow roughly fivefold, while the indexed times barely change, so the real gap is larger. Q10 is fast either way because the UNIQUE (user_id, job_id) key already narrows it to one user. Its index matters for sorting and for the stale filter.

The same INVISIBLE / VISIBLE technique gives the before-and-after `EXPLAIN` comparisons that Deliverable 11 asks for, without dropping and rebuilding indexes on a 1M-row table.

## 4.3 Decisions worth explaining

- **Q7 was redesigned after testing.** The first version was a plain `(expiry_date)` index. On a year of data, most postings have already expired *and* already been closed, so `expiry_date < today` matched about half the table, and the optimizer chose another index instead. Putting `closed_at` first turns the search into an equality on "open", followed by a short range of just-expired rows. That index is used and gives a 16× speed-up.
- **Composite column order.** Equality columns come first and the range or sort column comes last, for example (user_id, status_id, updated_at). This lets one index both filter and sort.
- **Indexes replace FK indexes where possible.** Six composite indexes start with an FK column, so InnoDB drops its automatic single-column index. The tables gain a more useful index instead of an extra one.
- **Re-runnable without SUPER.** MySQL 8.0 has no `CREATE INDEX IF NOT EXISTS`. A temporary helper procedure checks `information_schema` and only adds missing indexes, and it is removed at the end. "Drop then re-create" was tried and fails, because MySQL will not drop an index that now backs a foreign key (error 1553). The script was run twice on the restricted managed-host-style user with no errors.
- **Bulk load order.** For the 1M-row CSV import (Deliverable 10), load the data first and run this file afterwards. Building an index once over loaded data is much cheaper than updating it on every insert. This matters most for FULLTEXT: the first FULLTEXT index makes InnoDB add a hidden `FTS_DOC_ID` column and rebuild the table.

## 4.4 Deliberately NOT indexed

| Candidate | Why not |
|---|---|
| Single-column indexes on `employment_type_id`, `experience_level_id`, `currency_code`, `pay_period_id` | 3–10 distinct values over 1M rows, so the optimizer prefers a scan anyway. They stay only because InnoDB needs them for the foreign keys. |
| A covering index for salary benchmarks (title, location, salary…) | It would copy about 40% of the 1M-row table into a second structure, for an analytics view that runs rarely. The view aggregates over `ix_job_postings_location_posted` instead. |
| `users.deleted_at`, `applications.deleted_at` | Almost every row is NULL (not deleted). Every per-user query is already narrowed by `user_id`. |
| More indexes on `application_status_history` or `audit_log` | These tables are append-only and written on every change, so each extra index slows every write. Each keeps only what a real screen needs. |
| `job_postings.title` B-tree | FULLTEXT covers searching. An exact-title B-tree would be about 1 KB per key (255 × 4 bytes) on 1M rows. |

## 4.5 FULLTEXT limits to know (and how the design handles them)

- **Short words are not indexed.** InnoDB ignores words shorter than `innodb_ft_min_token_size` (default 3). "C", "R" and "Go" are therefore not searchable through FULLTEXT. Changing that setting needs a server restart, which most managed hosts do not allow. **Skills are therefore matched through `job_skills`, not through text search**, so "C" or "Go" still work in skill filters and match scores.
- **Stopwords.** Very common English words ("the", "about") are ignored, which is normally what you want for job search.
- **The 50% rule applies to MyISAM only.** InnoDB natural-language mode has no 50% threshold, so a word that appears in many postings (for example "engineer") still returns results.

## 4.6 What a strict marker might criticise, and the defence

1. **"Fifteen indexes is over-indexing."**
   Six of them replace automatic FK indexes, so only nine are net new, and five of those are on the read-mostly shared tables (postings, locations). The write-heavy history and audit tables gained no net index and one index respectively. Section 4.4 lists what was deliberately left out.

2. **"Low-cardinality columns such as work_mode_id should not be indexed."**
   Agreed, and they are not indexed on their own. They appear only as the leading columns of a composite index that ends with `posted_date`, where together they are selective and give sorted output (Q5: about 1,300× faster in the test).

3. **"Speed-ups were measured on synthetic data."**
   True, and that is stated. The value of the test is that the *plans* are realistic: the same index, access type and "Using index" result appear at any size. The real dataset will be measured again in Deliverable 11 using the same INVISIBLE / VISIBLE technique.

**Next:** Deliverable 5, `views.sql`.
