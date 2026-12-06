"""F3. Offer comparison. Recording and answering offers is on the application page (F1, F2)."""
from flask import Blueprint, render_template

import db
from core import login_required, uid

bp = Blueprint("offers", __name__)


@bp.get("/offers")
@login_required
def index():
    rows = db.query("SELECT * FROM v_offer_comparison WHERE user_id = %s ORDER BY rank_by_total", (uid(),))
    return render_template("offers.html", offers=rows)
