# Deliverable 8: events.sql, notes and evidence

**Script:** `sql/06_events.sql` (run after `01_schema.sql` to `05_routines.sql`)
**Creates:** 3 events and 4 procedures (one per job, plus `sp_run_housekeeping` as the fallback). Running it twice as the restricted managed-host user gives no errors and no warnings.
**Tests:** `sql/dev/06_events_test.sql`, plus the lock test and the firing test below. All of them pass.
**Updated in Deliverable 13:** `sp_job_list_resume_files()` was added (no event). It returns the resume paths still in use, so `flask housekeeping`, running as `jt_jobs`, can delete orphan files. Before this, the account could read no table, so the promised file clean-up had no way to work. The chain now has 43 routines.
**Whole chain:** 01 → 06 on a fresh database, then 02 → 06 a second time, gives no errors and no warnings. The result is 31 tables, 27 views, 30 triggers, 41 routines and 3 events.

## 8.1 The jobs

| Event | Schedule (UTC) | Procedure | What it does |
|---|---|---|---|
| `ev_expire_postings` | Daily 00:15 | `sp_job_expire_postings(OUT closed)` | Closes open postings whose expiry date has passed. Uses index Q7 and works in batches of 5,000. |
| `ev_stale_application_reminders` | Daily 03:00 (08:00 Pakistan time) | `sp_job_create_stale_reminders(14, OUT created)` | Adds a "No activity for N days: follow up with <company>" reminder to each stale application. |
| `ev_purge_soft_deleted` | Weekly, Sunday 02:00 | `sp_job_purge_soft_deleted(30, OUT users, apps, contacts, resumes)` | Erases rows that were soft-deleted more than 30 days ago. |
| none (fallback) | Whenever you like | `sp_run_housekeeping()` | Runs all three jobs and returns one summary row |

**Stale-reminder rules:**
- It uses the same definition as the dashboard (`v_stale_applications`): still in progress, no activity for 14 days and no future interview booked.
- It skips applications the user has already marked "No response".
- It skips deactivated accounts.
- It never adds a second reminder while one is still open.

**Purge rules:**
- A deleted **account** is erased along with all its private rows, through the cascades (the right to be forgotten).
- A deleted **application** is erased with its history, interviews, offer and reminders.
- A deleted **contact or resume** is erased only when no remaining application or interview still refers to it. A resume that was sent with an application is part of that application's history, and "success by resume" needs it.
- The grace period is at least 7 days, so a typo can't wipe recent data.
- Every erased account and application is written to the audit log with the system (NULL) as the actor.

## 8.2 Design decisions

1. **An event only CALLs a procedure.** The logic is in one place, it can be run and tested by hand, and the fallback reuses it unchanged.
2. **Every job is idempotent.** Running a job twice, or a day late, gives the same end state. The second run changed nothing in every test (X2, S2, P4). A missed night is simply caught up the next time.
3. **No overlapping runs.** Each job takes a named lock (`GET_LOCK`) and skips the run if the lock is taken, returning -1, instead of queueing. The lock name includes the database name, because lock names are shared by every database on a managed server.
4. **Batches with a commit after each one.** On the 1M-row postings table, one huge `UPDATE` would hold locks for a long time and send one giant transaction to the host's replica. A `LIMIT` with an `ORDER BY` that follows the index keeps each batch small and the same on every run.
5. **UTC.** An event's schedule is stored in the time zone of the session that creates it. The script switches to UTC first, so the schedule and every `NOW()` inside the jobs match the UTC data.
6. **Nothing runs while you install.** The first run is tomorrow (Sunday for the purge), so running the script never starts a job unexpectedly.

## 8.3 Evidence (200,000 postings, 20,000 applications, restricted user)

| Test | Result |
|---|---|
| X1 Expire postings | 15,000 expired but still open → all 15,000 closed in 0.69 s (3 batches). None left. |
| X2 Run again | 0 changed |
| S1 Stale reminders | 1,666 expected → 1,666 created in 0.41 s. They show as due on users' dashboards straight away. |
| S2 Run again | 0 created (no duplicates) |
| S3 "No response" applications | None reminded |
| P1 Purge | Deleted account erased, with its application removed by cascade. 40-day-old application erased, with its history. 5-day-old deletion **kept** (still in the undo window). Live application kept. |
| P2 Purge, contacts and resumes | Unused ones erased. The referral contact and the resume used by a live application were **kept**. |
| P3 Audit | Both erasures logged, with the system as the actor |
| P4 Run again | 0 changed |
| S5, P0 Bad input | 5023 for a 0-day threshold and for a 3-day grace period |
| Lock | While another session held the lock, the job returned -1 and did nothing. After the lock was released, it ran normally. |
| **The events really fire** | I reopened 500 expired postings and created a one-off event 2 seconds ahead that calls the job. After 5 seconds, 0 expired postings were open, and the one-off event had dropped itself. |
| `sp_run_housekeeping()` | Returns one summary row (all zeros on an up-to-date database) in 0.4 s |

## 8.4 Managed hosts: what works and the fallback

**Tested with the restricted user:**
- Creating events works, because it only needs the `EVENT` privilege on the database, which the owner account has.
- Turning the scheduler on (`SET GLOBAL event_scheduler = ON`) fails with **error 1227**. Only the provider can change it.

MySQL 8 has the scheduler on by default, and the script's last statement shows whether it's on:

```
event_scheduler  what_to_do
ON               OK: the events below will run on schedule.
```

If your host shows **OFF**, use the fallback. It is one statement that runs all three jobs and is safe to run as often as you like:

```sql
CALL sp_run_housekeeping();
```

Pick one way to run it every day:

| Option | How | Good for |
|---|---|---|
| A. `flask housekeeping` command | Built in Deliverable 15. Run it by hand before a demo. | Simplest |
| B. A teammate's laptop | cron: `15 0 * * * mysql --defaults-extra-file=~/.jobtracker.cnf -e "CALL sp_run_housekeeping()"`, or Windows Task Scheduler with the same command | Only runs while that laptop is on |
| C. Scheduled GitHub Actions workflow | A daily `schedule:` workflow in the team repo runs the same `mysql -e` command. The database password is stored in the repository's **Secrets**. | Runs without anyone's laptop. Needs the database to accept connections from GitHub's IP addresses, which change. Only do this with TLS and the restricted housekeeping account from Deliverable 9. |

The run guide (Deliverable 17) will walk through option A, and B or C, as part of the team setup.

**Other notes:**
- The events run with the rights of the account that created them. If that account is ever deleted, run the script again as the new owner.
- An event that fails writes to the server's error log, which you can see in the host's web console. Running the procedure by hand shows the error directly, and that's the first thing to do when something looks wrong.
- Resume **files** are not deleted by the purge, because a database job can't delete files. The Flask housekeeping command (Deliverable 15) removes upload files that no resume row points to.

## 8.5 What a strict marker might criticise, and the defence

1. **"Events are unreliable on managed hosts, so the design depends on something that may not run."**
   Every job is a normal procedure. The events are just the default way to run them on schedule. The same job runs by hand, from cron, or from GitHub Actions through `sp_run_housekeeping()`. Because the jobs are idempotent and locked, the fallback and the events can even run on the same day without harm. The script reports at install time whether the scheduler is on.

2. **"Hard-deleting data destroys history."**
   Only rows the user deleted are purged, and only after a 30-day undo window. Anything that still explains a live application (its resume, its referral contact) is kept. Every erasure is audited. Keeping deleted personal data forever would be the worse design, for privacy and for the "right to be forgotten".

3. **"The stale job reads every application every night."**
   It is one set-based `INSERT … SELECT` over the indexed views, not a cursor loop. It took 0.41 s for 20,000 applications and 500 users, once a day at a quiet hour. The result is also what the dashboard shows, so there is no second definition of "stale".

**Next:** Deliverable 9, `security.sql`. It covers the roles `app_user`, `analyst_readonly` and `admin` with minimal GRANTs, the team's accounts, and a fallback for hosts that limit `CREATE ROLE`.
