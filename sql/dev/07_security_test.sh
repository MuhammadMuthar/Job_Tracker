#!/usr/bin/env bash
# =============================================================================
#  DEV TEST for 07_security.sql (evidence for Deliverable 9).
#  Logs in AS EACH ACCOUNT and tries what it should and should not be able to do.
#  For a LOCAL TEST SERVER ONLY: it first sets every jt_ password to a known
#  test value with the root account. Never run it against the shared database.
#    HOST=127.0.0.1 DB=defaultdb bash dev/07_security_test.sh
#  Each line prints PASS or FAIL. "expect DENIED" means MySQL must refuse
#  (error 1142, 1143, 1370, 1227, 1044 or 1045); "expect OK" means no error.
# =============================================================================
HOST=${HOST:-127.0.0.1}
DB=${DB:-defaultdb}
PW='Test#Pass123'
pass=0; fail=0

for u in jt_app jt_jobs jt_analyst jt_dev2 jt_dev3; do
  mysql -uroot -e "ALTER USER '$u'@'%' IDENTIFIED BY '$PW'" || exit 1
done

# A real, active user of THIS database (the fixture and the seed give different ids).
U=$(mysql -uroot "$DB" -N -e "SELECT MIN(user_id) FROM users WHERE is_active AND deleted_at IS NULL")
[ -n "$U" ] && [ "$U" != "NULL" ] || { echo "No active user in $DB: load the seed first."; exit 1; }

check() {   # check <account> <expect OK|DENIED|code> <label> <sql>
  local out rc
  out=$(mysql -h"$HOST" -u"$1" -p"$PW" "$DB" -N -e "$4" 2>&1 | grep -v "Using a password")
  rc=$?
  local err; err=$(echo "$out" | grep -o '^ERROR [0-9]*' | head -1 | cut -d' ' -f2)
  local ok=0
  case "$2" in
    OK)     [ -z "$err" ] && ok=1 ;;
    DENIED) [[ "$err" =~ ^(1142|1143|1370|1227|1044|1045)$ ]] && ok=1 ;;
    *)      [ "$err" = "$2" ] && ok=1 ;;
  esac
  if [ $ok = 1 ]; then pass=$((pass+1)); echo "PASS  $1  expect $2  $3";
  else fail=$((fail+1)); echo "FAIL  $1  expect $2  $3  -> ${out:0:160}"; fi
}

echo "--- jt_app (the Flask app)"
check jt_app OK     "read a view"                         "SELECT COUNT(*) FROM v_job_search"
check jt_app OK     "read shared lookup table"            "SELECT COUNT(*) FROM skills"
check jt_app OK     "call dashboard procedure"            "CALL sp_dashboard_stats($U, 14)"
check jt_app OK     "read own profile (D13)"              "CALL sp_get_profile($U)"
check jt_app OK     "keyword search (prepared stmt inside definer procedure)" \
                                                          "CALL sp_search_jobs($U, 'database', NULL, NULL, NULL, NULL, NULL, 1, 5)"
check jt_app OK     "call fn_match_score"                 "SELECT fn_match_score($U, 1)"
check jt_app OK     "full write workflow through procedures" \
  "CALL sp_register_user('Sec Test', 'sec9@test.dev', 'scrypt:32768:8:1\$ssssssssssssssssssssss', @u); CALL sp_apply_to_job(@u, (SELECT MIN(job_id) FROM job_postings WHERE closed_at IS NULL), NULL, NULL, NULL, NULL, NULL, NULL, NULL, @a); SELECT @a"
check jt_app DENIED "read private table applications"     "SELECT COUNT(*) FROM applications"
check jt_app DENIED "read users (password hashes)"        "SELECT password_hash FROM users LIMIT 1"
check jt_app DENIED "write a private table directly"      "UPDATE applications SET status_id = 6 WHERE application_id = 1"
check jt_app DENIED "write a shared table"                "UPDATE job_postings SET title = 'x' WHERE job_id = 1"
check jt_app DENIED "read the audit log"                  "SELECT COUNT(*) FROM audit_log"
check jt_app DENIED "admin integrity view"                "SELECT COUNT(*) FROM v_status_consistency_check"
check jt_app DENIED "internal helper procedure"           "CALL sp_assert_active_user($U)"
check jt_app DENIED "housekeeping purge procedure"        "CALL sp_job_purge_soft_deleted(7, @a, @b, @c, @d)"
check jt_app DENIED "list every resume path (D13)"        "CALL sp_job_list_resume_files()"
check jt_app DENIED "drop a table"                        "DROP TABLE audit_log"
check jt_app DENIED "create a user"                       "CREATE USER x@'%' IDENTIFIED BY 'Abcdef#123456'"
check jt_app DENIED "read another schema"                 "SELECT COUNT(*) FROM mysql.user"
out=$(mysql -h"$HOST" -ujt_app -p"$PW" --ssl-mode=DISABLED "$DB" -N -e "SELECT 1" 2>&1 | grep -o 'ERROR [0-9]*')
if [ "$out" = "ERROR 1045" ]; then pass=$((pass+1)); echo "PASS  jt_app  expect DENIED  connect with --ssl-mode=DISABLED";
else fail=$((fail+1)); echo "FAIL  jt_app  connect without TLS -> $out"; fi

echo "--- jt_analyst"
check jt_analyst OK     "anonymised industry view"        "SELECT * FROM v_anon_outcomes_by_industry LIMIT 3"
check jt_analyst OK     "market view"                     "SELECT COUNT(*) FROM v_top_skills_by_industry"
check jt_analyst OK     "allowed columns of users"        "SELECT graduation_year, COUNT(*) FROM users GROUP BY graduation_year"
check jt_analyst DENIED "user email (column not granted)" "SELECT email FROM users LIMIT 1"
check jt_analyst DENIED "SELECT * on users"               "SELECT * FROM users LIMIT 1"
check jt_analyst DENIED "per-user view"                   "SELECT COUNT(*) FROM v_application_overview"
check jt_analyst DENIED "private table"                   "SELECT COUNT(*) FROM contacts"
check jt_analyst DENIED "any procedure"                   "CALL sp_dashboard_stats($U, 14)"
check jt_analyst DENIED "any write"                       "INSERT INTO skills (name) VALUES ('hack')"

echo "--- jt_jobs (housekeeping)"
check jt_jobs OK     "run housekeeping"                   "CALL sp_run_housekeeping()"
check jt_jobs OK     "list resume paths (D13)"            "CALL sp_job_list_resume_files()"
check jt_jobs DENIED "anything else: read a view"         "SELECT COUNT(*) FROM v_job_search"
check jt_jobs DENIED "anything else: a single job"        "CALL sp_job_purge_soft_deleted(7, @a, @b, @c, @d)"

echo "--- jt_dev2 (teammate, admin)"
check jt_dev2 OK     "read and write data"                "SELECT COUNT(*) FROM applications; UPDATE job_postings SET title = title WHERE job_id = 1"
check jt_dev2 OK     "DDL on the project database"        "CREATE TABLE sec_probe (id INT PRIMARY KEY); DROP TABLE sec_probe"
check jt_dev2 OK     "create a view and a procedure"      "CREATE OR REPLACE VIEW v_sec_probe AS SELECT 1 AS x; DROP VIEW v_sec_probe; CREATE PROCEDURE sp_sec_probe() SELECT 1; DROP PROCEDURE sp_sec_probe"
check jt_dev2 5016   "audit log stays append-only (trigger)" "DELETE FROM audit_log ORDER BY audit_id LIMIT 1"
check jt_dev2 DENIED "grant rights to someone"            "GRANT SELECT ON $DB.users TO jt_app@'%'"
check jt_dev2 DENIED "create a user"                      "CREATE USER x@'%' IDENTIFIED BY 'Abcdef#123456'"
check jt_dev2 DENIED "read another schema"                "SELECT COUNT(*) FROM mysql.user"

echo "--- audit trail names the database account"
who=$(mysql -uroot "$DB" -N -e "SELECT db_user FROM audit_log WHERE table_name='applications' AND action='INSERT' ORDER BY audit_id DESC LIMIT 1")
if [[ "$who" == jt_app@* ]]; then pass=$((pass+1)); echo "PASS  audit_log.db_user = $who";
else fail=$((fail+1)); echo "FAIL  audit_log.db_user = $who"; fi

# clean up the account created by the workflow test
mysql -uroot "$DB" -e "DELETE FROM users WHERE email = 'sec9@test.dev'"
echo "=== $pass passed, $fail failed"
