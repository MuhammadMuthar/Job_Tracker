"""
Form SHAPE parsing: turn text from a form into the Python type a procedure
parameter expects (int, Decimal, date, UTC datetime, bool, JSON id list).

This is the only checking Flask does on input, and it is deliberately not
business logic: "is this a number?" is answered here, "is this number allowed?"
(priority 1-5, salary > 0, dates in order, ownership...) is answered by the
database. An empty field becomes None, i.e. SQL NULL (13.1 C7).
"""
from __future__ import annotations

import json
from datetime import date, datetime, timezone
from decimal import Decimal, InvalidOperation
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from flask import request, session


class BadInput(ValueError):
    """A field is not even the right shape. Shown to the user like a DB message."""


def _raw(name: str) -> str | None:
    value = request.form.get(name, "")
    value = value.strip() if isinstance(value, str) else value
    return value or None


def text(name: str) -> str | None:
    return _raw(name)


def integer(name: str) -> int | None:
    v = _raw(name)
    if v is None:
        return None
    try:
        return int(v)
    except ValueError:
        raise BadInput(f"“{_label(name)}” must be a whole number.") from None


def decimal(name: str) -> Decimal | None:
    v = _raw(name)
    if v is None:
        return None
    try:
        return Decimal(v.replace(",", ""))
    except InvalidOperation:
        raise BadInput(f"“{_label(name)}” must be a number.") from None


def boolean(name: str) -> bool:
    return request.form.get(name) in {"1", "on", "true", "yes"}


def day(name: str) -> date | None:
    v = _raw(name)
    if v is None:
        return None
    try:
        return date.fromisoformat(v)
    except ValueError:
        raise BadInput(f"“{_label(name)}” must be a date.") from None


def user_tz() -> ZoneInfo:
    try:
        return ZoneInfo(session.get("timezone") or "UTC")
    except ZoneInfoNotFoundError:
        return ZoneInfo("UTC")


def local_datetime(name: str) -> datetime | None:
    """<input type="datetime-local"> is in the user's zone; the database is UTC (C6)."""
    v = _raw(name)
    if v is None:
        return None
    try:
        local = datetime.fromisoformat(v).replace(tzinfo=user_tz())
    except ValueError:
        raise BadInput(f"“{_label(name)}” must be a date and time.") from None
    return local.astimezone(timezone.utc).replace(tzinfo=None)


def id_list_json(name: str) -> str:
    """Checkbox list of ids -> '[3, 7]' for the procedures' JSON parameters."""
    try:
        ids = [int(v) for v in request.form.getlist(name) if v.strip()]
    except ValueError:
        raise BadInput("Choose people from the list.") from None
    return json.dumps(ids)


def _label(name: str) -> str:
    return name.replace("_id", "").replace("_", " ")


# --- keeping what the user typed when a POST fails (13.1 C8) -----------------
_NEVER_KEEP = ("password", "confirm", "current", "csrf_token")


def remember_form() -> None:
    session["form_data"] = {k: v for k, v in request.form.items()
                            if not any(word in k for word in _NEVER_KEEP)}


def pop_form() -> dict:
    return session.pop("form_data", {})
