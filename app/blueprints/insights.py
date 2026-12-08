"""H. Insights (my own numbers), the CSV export, and the job market (13.3 H1-H3)."""
import csv
import io

from flask import Blueprint, Response, render_template, request

from blueprints.dashboard import _stats

import db
from core import login_required, lookups, uid

bp = Blueprint("insights", __name__)

# Every per-user analytics view of 13.3 H1, filtered by the session's user.
_INSIGHT_VIEWS = {
    "rates": "SELECT * FROM v_conversion_rates WHERE user_id = %s",
    "funnel": "SELECT * FROM v_application_funnel WHERE user_id = %s ORDER BY funnel_stage",
    "speed": "SELECT * FROM v_avg_days_to_response WHERE user_id = %s",
    "pipeline": "SELECT * FROM v_pipeline_by_status WHERE user_id = %s ORDER BY sort_order",
    "by_resume": "SELECT * FROM v_success_by_resume WHERE user_id = %s ORDER BY applications DESC",
    "by_channel": "SELECT * FROM v_success_by_channel WHERE user_id = %s ORDER BY applications DESC",
    "by_platform": "SELECT * FROM v_success_by_platform WHERE user_id = %s ORDER BY applications DESC",
    "roles": "SELECT * FROM v_user_role_summary WHERE user_id = %s ORDER BY applications DESC LIMIT 15",
    "skill_gaps": "SELECT * FROM v_user_skill_summary WHERE user_id = %s AND NOT i_have_it "
                  "ORDER BY times_required DESC, skill_name LIMIT 15",
}


@bp.get("/insights")
@login_required
def index():
    user = uid()
    data = {key: db.query(sql, (user,)) for key, sql in _INSIGHT_VIEWS.items()}
    data["rates"] = data["rates"][0] if data["rates"] else {}
    data["speed"] = data["speed"][0] if data["speed"] else {}
    return render_template("insights.html", stats=_stats(), by_channel_overview=data["by_channel"], **data)


@bp.get("/insights/export.csv")
@login_required
def export_csv():
    """'Download my data': one row per application, so every % can be checked by hand."""
    rows = db.query("SELECT o.application_id, a.title, a.company_name, a.status_label, o.applied_date, "
                    "o.max_stage, o.got_response, o.first_response_at, o.days_to_response, "
                    "a.resume_title, a.channel "
                    "FROM v_application_outcomes o JOIN v_application_overview a "
                    "ON a.application_id = o.application_id AND a.user_id = o.user_id "
                    "WHERE o.user_id = %s ORDER BY o.applied_date", (uid(),))
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["application_id", "job_title", "company", "status", "applied_date", "stage_reached",
                     "got_response", "first_response_at", "days_to_response", "resume", "channel"])
    for r in rows:
        writer.writerow(r.values())
    return Response(buf.getvalue(), mimetype="text/csv",
                    headers={"Content-Disposition": "attachment; filename=my_applications.csv"})


@bp.get("/market")
@login_required
def market():
    industries = lookups()["industries"]
    industry = request.args.get("industry", "")
    industry_id = int(industry) if industry.isdigit() else None
    if industry_id is None and industries:
        # The first industry in the list. (Not "the busiest one": finding that
        # would aggregate the whole ranking view, ~9M job_skills rows on 1M postings.)
        industry_id = industries[0]["id"]
    skills = db.query("SELECT skill_name, skill_category, open_postings, required_in, demand_rank "
                      "FROM v_top_skills_by_industry WHERE industry_id = %s AND demand_rank <= 15 "
                      "ORDER BY demand_rank", (industry_id,))
    role = request.args.get("role", "").strip()
    country = request.args.get("country", "").strip().upper()
    salaries = db.query("SELECT * FROM v_salary_benchmarks WHERE (%s = '' OR role_key LIKE CONCAT('%%', %s, '%%')) "
                        "AND (%s = '' OR country_code = %s) ORDER BY postings DESC LIMIT 50",
                        (role.lower(), role.lower(), country, country))
    return render_template("market.html", industries=industries, industry_id=industry_id, skills=skills,
                           salaries=salaries, role=role, country=country)
