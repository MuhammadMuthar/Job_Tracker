# Deliverable 9: security.sql, notes and evidence

**Script:** `sql/07_security.sql`. Run it **last**, as the database owner account. It also needs to be re-run after re-running `03_views.sql`, `05_routines.sql` or `06_events.sql` (see 9.5).
**Creates:** the 4 roles `app_user`, `analyst_readonly`, `admin` and `housekeeping`, 5 accounts, and one anonymised view, `v_anon_outcomes_by_industry`.
**Updated in Deliverable 13:** `app_user` also runs `sp_get_profile` (36 public routines), and `housekeeping` also runs `sp_job_list_resume_files`. The test has 3 more checks (41), and now picks a real user id from the database instead of assuming id 7. 41/41 pass on a fresh 01→08 build and on `seedtest` (direct-grant fallback mode, the managed-host case).
**Tests:** `sql/dev/07_security_test.sh` logs in **as each account** and tries what it should and shouldn't be able to do. All 38 checks pass, both on a host that lets the owner grant roles and on one that doesn't (9.4).

## 9.1 The model

| Role | Account | May do | May **not** do |
|---|---|---|---|
| `app_user` | `jt_app` (the Flask app) | Run the 35 public routines. Read 26 views and 18 shared tables (lookups, companies, skills, job postings). | Read or write **any** private table (users, applications, contacts…) directly. Read the audit log. Run the internal helpers or the housekeeping jobs. Run DDL. |
| `analyst_readonly` | `jt_analyst` | Read the market views, the shared tables, the anonymised view, and 4 columns of `users` (id, graduation year, active flag, sign-up date) | Read names, emails, phones or password hashes. Read any per-user view. Run any procedure or any write. |
| `admin` | `jt_dev2`, `jt_dev3` (teammates) | Full data access and DDL on **this database only**, so they can run scripts 01–06 and fix data | GRANT anything, create users, or touch any other schema. The audit log stays append-only through its trigger. |
| `housekeeping` | `jt_jobs` | `CALL sp_run_housekeeping()` | Anything else, including running a single job with its own parameters |
| (owner) | your host's owner account (`avnadmin` on Aiven) | Everything. Runs the scripts and manages the accounts. | Shouldn't be used by the app, and its password belongs only in your `.env` |

**Why the app has no table rights at all.** Every private write goes through a procedure that checks ownership (Deliverable 7), and every read goes through a view. If the Flask code had an SQL-injection bug, the attacker would get the app's rights. With these grants, that means calling the same procedures the GUI calls, with the same ownership checks. They couldn't dump `users`, read password hashes, edit the history or erase the audit log.

**Why the shared tables are readable.** Job postings, companies, skills and the lookup tables are public market data. The GUI needs them for dropdowns, autocomplete, and the job detail page, which shows the full description and closed postings that `v_job_search` leaves out.

**Account options:**
- Every account has `REQUIRE SSL`, because the shared database is on the internet.
- Connection limits: 30 for the app (a pool of 10 per running copy, so two teammates can run it at once), 2 for the jobs account, and 3–5 for people.
- People are locked out for a day after 5 wrong passwords (`FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1`).
- Service-account passwords never expire, so the app doesn't break at night. Rotate them by hand instead (9.3).

## 9.2 What a managed host allows: the automatic fallback

I tested this with an owner account that has `CREATE USER`, `CREATE ROLE` and `GRANT OPTION` on the database, but no `SUPER` and no `ROLE_ADMIN`. That's the typical managed-host owner.

| Step | Result |
|---|---|
| `CREATE ROLE`, `CREATE USER … IDENTIFIED BY RANDOM PASSWORD` | Works |
| `GRANT SELECT … TO role / user` | Works |
| **`GRANT role TO user`** | **Error 1227: needs `ROLE_ADMIN`** |

So the script always creates the 4 roles and fills them, because they document the design. Then it tries to give each account its role. If the host refuses, it grants the role's exact privilege list straight to the account. The last result set tells you which mode was used:

```
account     role_name         mode
jt_app      app_user          direct grants   <- Aiven-like owner
jt_app      app_user          role            <- Railway root / owner with ROLE_ADMIN
```

Both modes give the accounts exactly the same rights: the 38-check test passes in both. Before each run the script also removes the account's old privileges, so switching modes or re-running never leaves extra rights behind.

If a host doesn't even allow `CREATE USER` (some free tiers), every account step fails with a clear error. In that case, the app has to use the owner account. That works, but you lose everything in 9.1, so it's acceptable only for a demo, and the report should say so.

## 9.3 Passwords: none in the repository

`07_security.sql` lives in Git, so it contains no passwords. A new account gets a **random password that MySQL shows once**, in the first result sets of the run:

```
user     host  generated password       auth_factor
jt_app   %     An:amRCVn:(_)UYOmqHf     1
```

**The owner copies each one straight into the right place:**
- `jt_app`: the `DB_PASSWORD` line in each teammate's `.env` file.
- `jt_jobs`: the GitHub Actions secret, or the cron machine's `~/.jobtracker.cnf`.
- `jt_dev2`, `jt_dev3`, `jt_analyst`: sent to that person privately, not in the group chat.

A re-run keeps existing passwords (MySQL only prints a note). The `.env` files are in `.gitignore` (Deliverable 15). If a password leaks, or a teammate leaves, rotate it without downtime:

```sql
ALTER USER 'jt_app'@'%' IDENTIFIED BY RANDOM PASSWORD RETAIN CURRENT PASSWORD;  -- old and new both work
-- update every .env, restart the apps, then:
ALTER USER 'jt_app'@'%' DISCARD OLD PASSWORD;
```

To lock out a teammate straight away: `ALTER USER 'jt_dev3'@'%' ACCOUNT LOCK;`

## 9.4 Evidence

`dev/07_security_test.sh` was run on the test server. It first sets known test passwords as root, so **it's for a local test server only**. All checks were run twice: with the Aiven-like owner, where the script fell back to direct grants, and with `ROLE_ADMIN` added, where real roles were used. **38 of 38 passed both times.**

| Account | Allowed, and it worked | Refused, as it should be |
|---|---|---|
| `jt_app` | Views, lookup tables, the dashboard, keyword search (a prepared statement inside a procedure, which still runs with the procedure's rights), `fn_match_score`, and a full register → apply workflow | Reading `applications`, `users.password_hash` or `audit_log`. Updating `applications` or `job_postings` directly. The integrity view. The helper and purge procedures. `DROP TABLE`, `CREATE USER`, `mysql.user`. **Connecting without TLS.** |
| `jt_analyst` | The anonymised view, market views, and `graduation_year` from `users` | `users.email`, `SELECT *` on users (column-level grant), per-user views, private tables, procedures, writes |
| `jt_jobs` | `sp_run_housekeeping()` | Any view, or a single job with its own parameters |
| `jt_dev2` | Reading and writing data, creating and dropping a table, a view and a procedure | `DELETE FROM audit_log` (blocked by the trigger, 5016), `GRANT`, `CREATE USER`, `mysql.user` |
| Audit | `audit_log.db_user` = `jt_app@localhost` for the app's insert, so the database records *which account* made a change as well as which app user made it | |

**Grants are lost when routines are dropped.** Re-running `05_routines.sql` took `jt_app`'s routine grants from 35 to 0, because MySQL deletes the grant with the routine. Re-running `07_security.sql` brought them back to 35. That's why the script must be run last, every time (9.5).

## 9.5 Script order (for the run guide)

```
01_schema → 02_indexes → 03_views → 04_triggers → 05_routines → 06_events → 07_security
                                                              (08_seed: Deliverable 10)
```

**Rule:** after re-running any of 03, 05 or 06, re-run **07** as well. It's idempotent and takes about a second.

## 9.6 What a strict marker might criticise, and the defence

1. **"The app account can read every user's rows through the views. That's not row-level security."**
   MySQL has no row-level security. The standard pattern is views plus a mandatory filter, and that's what the design uses (Deliverable 5). Two things limit the risk:
   - **Writes are fully row-secured.** Every write goes through a procedure that checks `p_user_id` against each id it receives.
   - **Even a compromised app can't reach the most sensitive data.** It can't read `users` (password hashes, emails), the audit log, or the base tables.
   For full read isolation, the next step would be one database account per user, which doesn't work with a connection pool. The report should state this trade-off.

2. **"Roles were created but not used on this host."**
   The roles are created and filled on every host, so they are the single definition of each privilege set. Whether an account receives the role or its contents depends on the host's `ROLE_ADMIN` policy. The script detects that and reports it, and the test proves both paths give identical rights.

3. **"Teammates have DROP. That's too much."**
   They need it to run scripts 01–06, which drop and re-create objects. Their rights stop at this database: no GRANT, no user management, no other schemas. The audit log stays append-only through its trigger. Each person has their own account, so `audit_log.db_user` shows who did what, and any one account can be locked without affecting the others.

**Next:** Deliverable 10, `seed.sql` and the import plan for the 1M-row Kaggle CSV. It uses `LOAD DATA LOCAL INFILE` into a staging table, cleans the data, maps it onto the normalised tables, and loads demo users through the procedures so the triggers fill the history and audit.
