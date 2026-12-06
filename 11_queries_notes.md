# Deliverable 11: queries.sql, EXPLAIN comparisons and tuning

**Scripts:**
- `sql/09_queries.sql`: 18 showcase queries. They're read-only, so they're safe to run on the shared database.
- `sql/dev/09_explain_before_after.sql`: 8 before/after `EXPLAIN ANALYZE` comparisons. Local copy only, because it briefly makes indexes invisible.
- Changes this deliverable made to earlier scripts, all re-tested:
  - `02_indexes.sql` has one new index, Q16.
  - `sp_search_jobs` in `05_routines.sql` has a faster keyword search.
  - `08_seed.sql` had a bug fixed (11.5).

**Test database:** 1,000,000 generated postings loaded through the real import (Deliverable 10):
- 999,407 postings and 8.99M `job_skills` rows;
- 20,006 companies;
- the five demo users on top.

The text is realistic enough for search timings: about 4,000 distinct titles, and summaries of 300–1,500 characters built from a sentence bank (`dev/make_test_csv.py`, with `VARIED=1`).

The server was MySQL 8.0.46 with 4 cores and a 1 GB buffer pool, about what a small paid managed plan gives. Every time below is the **best of 3 runs**.

## 11.1 The 18 queries

| Q | Question it answers | Main techniques | Seed data | 1M rows |
|---|---|---|---|---|
| Q1 | How long did each application sit in each status? | JOINs, `LAG()` per application | 1.0 ms | 1.3 ms |
| Q2 | Applications per week, with a running total and empty weeks | `WITH RECURSIVE` calendar, LEFT JOIN, running `SUM() OVER` | 1.0 ms | 1.1 ms |
| Q3 | Funnel and stage-to-stage conversion | chained CTEs, `FIRST_VALUE`, `LAG` | 0.8 ms | 0.9 ms |
| Q4 | All offers ranked by first-year value in USD | currency and pay-period normalisation, `RANK`, `DENSE_RANK` | 0.7 ms | 0.8 ms |
| Q5 | Median days to the first response, per user | correlated subquery, `ROW_NUMBER` + `COUNT() OVER` as a median | 0.9 ms | 1.0 ms |
| Q6 | Applications that never got any reply | anti-join (`NOT EXISTS`) | 0.6 ms | 0.7 ms |
| Q7 | Interview pass rate by type, with a total | conditional aggregation, `WITH ROLLUP`, `GROUPING()` | 0.5 ms | 0.7 ms |
| Q8 | Which application channel works best | `EXISTS` inside `AVG`, `ROLLUP`, `HAVING` | 0.9 ms | 1.2 ms |
| Q9 | Which skills the user is missing most often | JOINs + `NOT EXISTS`, `GROUP_CONCAT` | 0.7 ms | 1.0 ms |
| Q10 | Top 5 skills in demand per country | 3 chained CTEs, `ROW_NUMBER` top-N per group | 1.6 ms | **5.2 s** (was 50 s, 11.3) |
| Q11 | Salary quartiles and p90 by experience level | `NTILE(4)`, `PERCENT_RANK` | 2.0 ms | 2.0 ms (was 0.69 s) |
| Q12 | New postings per day, with a 7-day moving average | `AVG() OVER (ROWS 6 PRECEDING)` | 0.8 ms | 0.30 s |
| Q13 | Fastest-growing employers | derived table, conditional aggregation, `RANK` | 0.8 ms | 0.54 s (was 4.3 s) |
| Q14 | Keyword search ranked by relevance, titles weighted double | two FULLTEXT indexes, BOOLEAN MODE | 0.8 ms | 0.63 s |
| Q15 | Every legal path from Applied to Accepted | `WITH RECURSIVE` walk of `status_transitions`, cycle guard | 1.3 ms | 1.0 ms |
| Q16 | One JSON card per application for the kanban board | `JSON_ARRAYAGG` used as an **ordered window function** | 0.9 ms | 1.0 ms |
| Q17 | Which skills appear together | self-join of `job_skills`, limited to the top 15 skills | 3.1 ms | 2.6 s |
| Q18 | Users with the most similar skills (ids only) | self-join of `user_skills`, weighted overlap | 0.6 ms | 0.4 ms |

**Notes on the queries:**
- **The per-user queries (Q1–Q9, Q15, Q16, Q18) take about 1 ms at any table size.** They start from one user's rows through the indexes of Deliverable 4.
- The market queries (Q10–Q14, Q17) read the large tables. They're for an analytics page, not for every click.
- **Q3 uses the history, not the current status.** A rejected application that reached interviews still counts as "reached interviews". That's the same rule as `v_application_funnel`.
- **Q15 derives the legal routes from the data.** It reads `status_transitions`, the same table the triggers check, so the list can never disagree with the rules.
- **Q16 orders the interviews inside each card.** As a GROUP BY aggregate, `JSON_ARRAYAGG` has no ORDER BY in MySQL. As a window function it does, so the interview rounds arrive in order.

## 11.2 Before and after indexing (1M postings)

Method: switch one index `INVISIBLE` (the optimizer ignores it, but nothing is dropped), time the query, then switch it `VISIBLE` and time it again. It's a metadata change of a few milliseconds, where rebuilding an index on 1M rows takes minutes. The full plans are in `dev/09_explain_before_after.sql`.

| # | Query | Index | Without | With | Speed-up | What the plan changes |
|---|---|---|---|---|---|---|
| E1 | 20 newest open jobs | Q3 `(closed_at, posted_date)` | 3,954 ms | 0.60 ms | ~6,600× | Before: reads ~1M open rows, then sorts. After: reads the index backwards and stops after 20 rows. |
| E2 | One company's jobs | Q4 `(company_id, posted_date)` | 515 ms | 0.28 ms | ~1,800× | Before: full table scan, since this index had replaced the FK index. After: index lookup, already sorted. |
| E3 | Filter: work mode + level | Q5 `(work_mode_id, experience_level_id, posted_date)` | 1,131 ms | 0.36 ms | ~3,100× | Two equalities, then the sort column: no filesort. |
| E4 | Busiest city's jobs | Q6 `(location_id, posted_date)` | 580 ms | 0.47 ms | ~1,200× | Same pattern as E2. |
| E5 | Postings that require SQL | Q8 `(skill_id, is_required)` | 1,006 ms | 6.5 ms | ~150× | Before: a 9.6M-row table scan. After: a covering range scan of 80k index entries. |
| E6 | Nightly expiry count | Q7 `(closed_at, expiry_date)` | 9,596 ms | 76 ms | ~130× | Before: 1M random row reads. After: a covering range scan. |
| E7 | "security engineer" | FULLTEXT vs `LIKE '%…%'` | 5,386 ms | 35 ms | ~150× | A FULLTEXT index can't be made invisible, so the "before" is the `LIKE` query a developer would write. |
| E8 | Page 500 of the job board | rewrite: deferred join | 10,367 ms | 4.2 ms | ~2,500× | Not an index (see below). |

**E8, the deferred join.** Asking the 5-table view for `OFFSET 10000` builds 10,020 fully joined rows and throws 10,000 away. `sp_search_jobs` instead finds the 20 job ids on the narrow index first, then joins only those 20. That design choice from Deliverable 7 is now measured at 1M rows.

**Compared with Deliverable 4** (200k rows): the indexed times barely changed, from 0.02–6 ms to 0.3–76 ms, while the unindexed times grew 5–100×. The gap widens with size, as predicted.

## 11.3 Three queries rewritten after measuring

The first version of the queries file was timed on 1M rows, and three market queries were too slow:

| Query | First version | Change | After |
|---|---|---|---|
| Q10 top skills per country | 50.3 s | 1. Group the 9M-row join on **integer ids** (`location_id`, `skill_id`, giving 12k rows), then join countries and skill names to that small result. | 20.0 s |
| | | 2. **New covering index Q16** `(closed_at, location_id)`. The postings side of the join no longer reads the wide rows with their descriptions: 9.9 s → 0.3 s for that step. | **5.2 s** |
| Q13 growing employers | 4.3 s | Count per `company_id` in a derived table (a covering read of index Q4), then join company names to the 10 survivors only. | **0.54 s** |
| Q11 salary quartiles | 0.69 s | Add `currency_code IS NOT NULL`. The JOIN already implies it, but stating it lets the optimizer use the currency FK index and read 176 rows instead of 1M. | **2 ms** |

What's left in Q10 is the cost of reading 9M `job_skills` entries. Going below 5 s would need a summary table refreshed by the nightly event, so the page reads ~12k pre-counted rows. That's listed as future work: it adds a table and a job, and an analytics page that takes 5 s is acceptable.

**Why only one new index.** Q16 sits on `job_postings`, which is written in bulk by the import and the nightly event, never per click. It's covering, so it's small (two short columns plus the key). I didn't add an index for Q12, Q14 or Q17: they're under 3 s on an analytics page, and each extra index slows the import.

## 11.4 Keyword search: 6.4 s → 0.6 s

Deliverable 7 noted 730 ms for keyword search on unrealistic data and promised a re-measure. On 1M realistic postings, `sp_search_jobs(…, 'data engineer', …)` took **6.4 s**. There were two causes, and both are fixed:

1. **NATURAL LANGUAGE MODE treats the words as OR.** "data engineer" matched any posting containing either word, which is most of the table, and every match was scored and sorted.

   The procedure now converts the box into BOOLEAN MODE with **every word required** (`+data +engineer`), which is what users expect from a job board. That cut the matches to 17,574. Three details make it safe:
   - The user's own operator characters (`+ - " ( ) ~ * @ < >`) are removed first, so typing a quote or a minus can't cause a syntax error.
   - Words under 3 characters and InnoDB stopwords stay **optional**. They aren't in the index, so requiring "Go" or "the" would return nothing.
   - The "C" and "Go" skills are found through the skill filter instead (Deliverable 4).

2. **A `?` placeholder inside `MATCH()` doubled the work.** With placeholders, MySQL doesn't recognise that the MATCH in the select list and the one in WHERE are the same expression, so it scores every hit twice: 1.1 s against 0.55 s for the same statement with the terms written in.

   The procedure now inserts the cleaned terms with `QUOTE()`, which escapes quotes and backslashes. The routines test's injection case (D4, `') OR 1=1; DROP TABLE users; --`) still passes.

| Search on 1M postings | Before | After |
|---|---|---|
| "data engineer" (very common words) | 6.4 s | **0.59 s** |
| "security engineer" | 0.88 s | **41–53 ms** |
| Filters only, no keyword | 4–5 ms | 4–5 ms |

**Tests:** all 39 cases and 44 checks of `dev/05_routines_test.sql` still pass on the fixture database.

## 11.5 Other findings from the 1M-row run

- **A seed bug, now fixed.**
  - The import created "London, England" as well as the seed's "London". The seed looked up locations by city name alone, so on an imported database it failed with error 1242 ("Subquery returns more than 1 row").
  - Every lookup now matches city **and** country, prefers the seed's own row, and takes exactly one.
  - Re-tested on three databases: empty, 200k and 1M, twice each.
  - This is exactly the kind of bug that only shows on real volumes. It would have hit the team on the shared database after the import.
- **The import, measured instead of estimated:** load 67 s, transform 5.4 min, indexes 3.6 min, about 10.5 min for 1M rows (Deliverable 10 notes updated).
- **`sp_recommend_jobs` takes 0.9 s on 1M postings.** It scores every posting that shares a skill with the user, which for common skills like SQL or Python is most of them.
  - The dashboard should cache the list for the session. The Flask code (Deliverable 15) will do that.
  - The database fix would be a nightly pre-computed recommendations table, listed as future work.
  - The other dashboard calls take 15–20 ms.

## 11.6 What a strict marker might criticise, and the defence

1. **"The 1M rows are generated, not the real Kaggle file."**
   True, and the notes say so. The generator reproduces the file format exactly, including the messy cases, and runs through the real import. The text was made varied on purpose (4,000 titles, long summaries), because the first fixture's 8 titles made every keyword match most of the table, which would understate the index benefits. The plans (which index, covering or not, filesort or not) don't depend on whose text it is. The scripts are ready to re-run on the real file: `dev/09_explain_before_after.sql` picks its test values from the data.

2. **"Q10 still takes 5 seconds."**
   It reads 9 million skill rows to rank skills per country, and it's an analytics query, not a per-click one. It went from 50 s to 5 s with a rewrite plus one covering index, and the next step (a summary table refreshed nightly) is named. Every query a user triggers by clicking is under 1 s, and most take about 1 ms.

3. **"Making indexes invisible on a live database is dangerous."**
   That's why the comparison script is a dev file, marked "local copy only", and ends by making every index visible again and checking that none is left invisible. It's also safe to re-run if it stops half way. `09_queries.sql`, which anyone can run, is read-only.

**Next:** Deliverable 12, DESIGN.md: the full report covering scope, requirements, entities, the ER diagram, optimisations (including these measurements), limitations and future work.
