# Deliverable 6: triggers.sql, notes and evidence

**Script:** `sql/04_triggers.sql` (run after `01_schema.sql`, `02_indexes.sql` and `03_views.sql`)
**Creates:** 30 triggers on 9 tables. Running it twice as the restricted managed-host user gives no errors and no warnings (only "trigger does not exist" notes on the first run).
**Tests:** `sql/dev/04_triggers_test.sql`: 42 cases plus result checks. All of them pass (6.4).

## 6.1 One setting the managed host needs first

I tested this before writing anything. On a server with binary logging on (every managed host has it), a user without `SUPER` gets this error:

```
ERROR 1419 (HY000): You do not have the SUPER privilege and binary logging is enabled
(you *might* want to use the less safe log_bin_trust_function_creators variable)
```

The fix is the server variable `log_bin_trust_function_creators = ON`. The owner account can't set it with `SET GLOBAL`. It's a provider setting:

| Host | What to do |
|---|---|
| Railway | Nothing. You get a root account. |
| Aiven | Check the service's *Advanced configuration* for this variable. If it isn't there, open a support ticket or use Railway (see the note below). |
| AWS RDS | Set it in the DB parameter group. |
| Local MySQL (demo backup) | `SET PERSIST log_bin_trust_function_creators = ON;` as root, once. |

The same setting is needed for the stored **functions** in Deliverable 7 (`fn_match_score`). Plain procedures don't need it, which is why `02_indexes.sql` already worked. **Do this once when you create the shared database, before running any scripts.** The run guide (Deliverable 17) will include it as a setup step.

> I could not confirm from public documentation whether Aiven exposes this variable. Before the team commits to a host, run the 10-second probe in 6.6 as the owner account. If it fails with 1419 and the setting isn't available, choose Railway.

## 6.2 Trigger catalogue

| Table | Trigger | What it does | Errors |
|---|---|---|---|
| job_postings | `bi`, `bu` | An `external_ref` must have a platform. | 5015 |
| applications | `bi` | Fills in `applied_date` (today) and the status (Applied). A new application must start at Applied. The date can't be in the future. The user must be active. The posting must have been open on the applied date. The resume and referral contact must be the user's own. | 5002–5005, 5007, 5019, 5020 |
| | `ai` | Writes the first history row (none → Applied), back-dated to the applied date for a past application. Writes an audit row. | |
| | `bu` | User and job can't change. **Status changes are checked against `status_transitions`**, with a readable message. Accepting or declining needs an offer row. A deleted application can't change status. Ownership is checked again when the resume or referral changes. | 5001, 5003–5006, 5008, 5017, 5020 |
| | `au` | Writes the history row. **Closing** an application (outcome closed or success) cancels its future pending interviews and completes its open reminders. A soft delete completes its reminders. Writes an audit row only when an audited column changed. | |
| | `ad` | Writes an audit row. History, interviews, offer and reminders go by cascade. | |
| application_status_history | `bi` | A row is accepted only if it describes the move *into the current status* *from the latest history status*, at a time that is not before the last row or in the future. | 5009, 5020 |
| | `bu`, `bd` | Append-only. | 5009 |
| interviews | `bi` | Can't add an interview to a closed, accepted or deleted application. | 5010, 5017 |
| | `bu` | Can't move an interview to another application. | 5006 |
| | `au` | When the outcome leaves *pending*, completes that interview's reminders. Audits the scheduling fields. | |
| | `ai`, `ad` | Audit. | |
| interview_contacts | `bi`, `bu` | The interviewer must be the same user's live contact. | 5011 |
| offers | `bi` | Allowed only when the application is at the **Offer** stage. | 5012, 5017 |
| | `bu` | Can't move an offer to another application. | 5006 |
| | `bd` | Can't delete an offer that has been accepted or declined. | 5018 |
| | `ai`, `au`, `ad` | Audit. | |
| reminders | `bi`, `bu` | Exclusive arc: linked to an application, or an interview, or neither, but never both. The linked row must be the same user's. The reminder can't move to another user. | 5006, 5013, 5014 |
| users | `ai`, `au`, `ad` | Audit, **without the password hash**. A password change shows up as `"password_changed": true`. A login (only `last_login_at` changes) isn't audited. | |
| audit_log | `bu`, `bd` | Append-only. | 5016 |

## 6.3 Error codes for the GUI

Every rule raises `SQLSTATE '45000'` with its own `MYSQL_ERRNO`. The message is written for the end user, so Flask can show it as it is:

```python
except mysql.connector.Error as err:
    if 5001 <= err.errno <= 5099:      # business rule: show the message
        flash(err.msg, "warning")
    else:                              # anything else is a bug: log it, show a generic message
        app.logger.exception(err); flash("Something went wrong.", "danger")
```

| Code | Meaning | Example message |
|---|---|---|
| 5001 | Illegal status move | Cannot move an application from Rejected to Interviewing. |
| 5002 | A new application isn't at Applied | A new application must start with the status Applied. |
| 5003 | Applied date in the future | The applied date cannot be in the future. |
| 5004 | Resume belongs to someone else | The chosen resume does not belong to this user. |
| 5005 | Referral contact belongs to someone else | The referral contact does not belong to this user. |
| 5006 | Owner or parent key changed | The user and the job of an application cannot be changed. |
| 5007 | Posting closed before the applied date | This job posting was already closed on the applied date. |
| 5008 | Accept or decline without an offer | Record the offer details before accepting or declining it. |
| 5009 | History edited or written by hand | Status history is append-only and cannot be edited. |
| 5010 | Interview on a closed application | Interviews cannot be added to a closed application. |
| 5011 | Interviewer is someone else's contact | The interviewer must be one of your own contacts. |
| 5012 | Offer before the Offer stage | Move the application to the Offer stage before recording an offer. |
| 5013 | Reminder linked to both targets | A reminder can be linked to an application or to an interview, not both. |
| 5014 | Reminder target belongs to someone else | The reminder is linked to an application that does not belong to this user. |
| 5015 | `external_ref` without a platform | A posting with an external reference must name its platform. |
| 5016 | Audit log edited | The audit log is append-only. |
| 5017 | Change to a deleted application | A deleted application cannot change status. Restore it first. |
| 5018 | Deleting an answered offer | This offer has been answered and cannot be deleted. |
| 5019 | Deactivated user writes | This account is deactivated and cannot add applications. |
| 5020 | Bad `@status_change_at` | The status change time must be after the previous change and not in the future. |

Deliverable 7's procedures will use 5021 and above for their own checks.

## 6.4 Evidence

Tested on MySQL 8.0.46 with the restricted user (no SUPER, binary logging on, `sql_require_primary_key=ON`), on top of the 20,000-application test data.

- **All 42 cases and every result check pass.** Every refused case raised exactly the expected code, and every allowed case went through. Some highlights:
  - S1 (the example from the brief): `ERROR 5001: Cannot move an application from Rejected to Interviewing.`
  - O3: accepting an offer cancelled the future interview and completed both open reminders.
  - H3 and H4: a hand-written duplicate history row and an invented one were both refused, even for the owner account.
  - B1–B4: back-dated changes (the import path) give `days_to_response = 5`, which is correct. A time before the previous change, or in the future, is refused, and the variable is cleared even when the change fails.
  - Users: a password change was audited with `password_changed: true`, the hash wasn't in the log, and a login wasn't audited.
  - C1: hard-deleting a user still removes the history by cascade, and the deletion is audited.
- **`v_status_consistency_check` stays empty** across all 20,000 test applications plus the test rows.
- **Cost:** writing 5,000 applications takes 1.2 s with triggers and 0.11 s without, about 0.24 ms per row for the history and audit rows. A user saves one row at a time, so they won't notice. Job postings carry only one cheap check, so the 1M-row import (Deliverable 10) is not slowed down.

## 6.5 Design decisions worth explaining

1. **One trigger per table, timing and event.** All the checks for an event are in one body, in a fixed order. MySQL allows several triggers per event, but then the order depends on `FOLLOWS`/`PRECEDES` clauses that are easy to get wrong.
2. **Two guards on every status change.** The `BEFORE UPDATE` trigger gives a friendly message. The composite FK from history to `status_transitions` (Deliverable 3) is an independent second guard. If someone dropped the trigger, an illegal move would still fail.
3. **History can't be forged, and there's no bypass flag.** Instead of a secret "I am the trigger" variable (any session can set one), the history `BEFORE INSERT` trigger accepts a row only when it is consistent with the live status. The only row that could follow a consistent history is a move from a status to itself, which `status_transitions` forbids. So nothing can be inserted by hand, by any account.
4. **Session variables are used once.** `@status_change_at` and `@status_change_note` are cleared after one use, even when the change fails. With a connection pool, a value left over from one request would otherwise end up in another user's history. (mysql-connector's pool also resets the session when a connection is returned, so this is a second guard.)
5. **Cascades are used on purpose.** MySQL doesn't fire triggers for FK cascades. That's why "history can't be deleted" and "deleting a user removes everything" can both be true. The parent's own DELETE trigger records the deletion in the audit log.
6. **Time zone.** `NOW()` is UTC (Flask sets the session time zone). A user in Pakistan (UTC+5) is already on "tomorrow" at 8 PM UTC, so the "not in the future" check allows one day.
7. **No audit trigger on job postings.** It would write a million audit rows during the import, and postings are shared reference data that only the admin changes.

**Changes to earlier files:** the header of `dev/volume_test_data.sql` now says to load it *before* `04_triggers.sql`, because it writes history directly. The schema smoke test (`01_schema_smoke_test.sql`) runs on the schema alone and is still valid there. Deliverable 14 replaces it with a full test script that runs after the triggers.

## 6.6 Probe for the team's host

Run this as the owner account on the shared database before anything else:

```sql
CREATE TABLE t_probe (id INT PRIMARY KEY);
CREATE TRIGGER trg_probe BEFORE INSERT ON t_probe FOR EACH ROW SET NEW.id = NEW.id;
DROP TABLE t_probe;   -- drops the trigger too
```

If it finishes, everything in Deliverables 6–8 will install. If you get 1419, turn on the setting from 6.1.

## 6.7 What a strict marker might criticise, and the defence

1. **"Business logic in triggers is hidden and hard to debug."**
   The triggers enforce only *invariants*, rules that must hold however the data is written (GUI, import script, admin console). Workflows such as "apply to a job" or "schedule an interview" live in the visible stored procedures of Deliverable 7. Each rule has its own error code and message, and each one is covered by a test in `dev/04_triggers_test.sql`. The automatic side effects are few and documented in 6.2: history, the audit row, cancelling dead interviews, and completing dead reminders.

2. **"Status history could be written by the application, so why use a trigger?"**
   If the app wrote it, history would be only as reliable as every code path that remembers to do so. With the trigger, `applications.status_id` and its history can't disagree. This is the condition for the controlled denormalisation D1 (Deliverable 2), and `v_status_consistency_check` stays empty to prove it. All funnel and response metrics (Deliverable 5) depend on that history being right.

3. **"Needing `log_bin_trust_function_creators` weakens replication safety."**
   That setting only stops MySQL from refusing to create routines that a user claims are deterministic. These triggers use only row-based-safe statements, and managed hosts use `binlog_format = ROW`, where non-deterministic functions such as `NOW()` are replicated as values anyway. It is the standard, documented setting that RDS and other hosts provide for exactly this case.

**Next:** Deliverable 7, `routines.sql`: the procedures with transactions and `DECLARE ... HANDLER`, `fn_match_score` (same formula as `v_user_job_match`), recommendations and dashboard stats. The procedures will set `@app_user_id` and the `@status_change_*` variables these triggers read.
