"""I. Autocomplete for skills, locations and companies (13.3 I1-I3).
Prefix searches only: skills and companies use their UNIQUE index on the name
(a range scan); locations is a small table (one row per city)."""
from flask import Blueprint, jsonify, request

import db
from core import login_required

bp = Blueprint("api", __name__, url_prefix="/api")


def _q() -> str:
    # Escape LIKE wildcards typed by the user, so "%" searches for a percent sign.
    q = request.args.get("q", "").strip()[:50]
    return q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


@bp.get("/skills")
@login_required
def skills():
    rows = db.query("SELECT skill_id AS id, name AS text FROM skills "
                    "WHERE name LIKE CONCAT(%s, '%%') ORDER BY name LIMIT 20", (_q(),))
    return jsonify(rows)


@bp.get("/locations")
@login_required
def locations():
    rows = db.query("SELECT l.location_id AS id, "
                    "CONCAT(l.city, IF(l.state_region IS NULL, '', CONCAT(', ', l.state_region)), "
                    "', ', c.name) AS text FROM locations l JOIN countries c ON c.country_code = l.country_code "
                    "WHERE l.city LIKE CONCAT(%s, '%%') ORDER BY l.city LIMIT 20", (_q(),))
    return jsonify(rows)


@bp.get("/companies")
@login_required
def companies():
    rows = db.query("SELECT company_id AS id, name AS text FROM companies "
                    "WHERE name_normalized LIKE CONCAT(LOWER(%s), '%%') ORDER BY name LIMIT 20", (_q(),))
    return jsonify(rows)
