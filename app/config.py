"""
Settings, read from the environment (.env in development).

Nothing secret has a default: if DB_PASSWORD or SECRET_KEY is missing, the app
refuses to start instead of running with a guessable value.
"""
import os
from datetime import timedelta
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent
load_dotenv(BASE_DIR / ".env")


def _required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise RuntimeError(f"{name} is not set. Copy .env.example to .env and fill it in.")
    return value


def _flag(name: str, default: str = "0") -> bool:
    return os.environ.get(name, default).strip().lower() in {"1", "true", "yes", "on"}


class Config:
    SECRET_KEY = _required("SECRET_KEY")

    # --- database (13.1 C1)
    DB = {
        "host": os.environ.get("DB_HOST", "127.0.0.1"),
        "port": int(os.environ.get("DB_PORT", "3306")),
        "database": _required("DB_NAME"),
        "user": _required("DB_USER"),
        "password": _required("DB_PASSWORD"),
        "ssl_ca": os.environ.get("DB_SSL_CA", "").strip() or None,
    }
    DB_POOL_SIZE = int(os.environ.get("DB_POOL_SIZE", "5"))
    JOBS_DB_USER = os.environ.get("JOBS_DB_USER", "jt_jobs")
    JOBS_DB_PASSWORD = os.environ.get("JOBS_DB_PASSWORD", "")

    # --- sessions (13.7 item 4)
    SESSION_COOKIE_HTTPONLY = True
    SESSION_COOKIE_SAMESITE = "Lax"
    SESSION_COOKIE_SECURE = _flag("SESSION_COOKIE_SECURE")
    PERMANENT_SESSION_LIFETIME = timedelta(hours=8)

    # --- uploads (13.7 item 3)
    UPLOAD_FOLDER = BASE_DIR / os.environ.get("UPLOAD_FOLDER", "uploads")
    MAX_CONTENT_LENGTH = 2 * 1024 * 1024            # 2 MB, enforced by Werkzeug before our code runs

    # --- behaviour
    STALE_DAYS = int(os.environ.get("STALE_DAYS", "14"))
    PAGE_SIZE = 20                                  # 13.1 C12
    RECOMMEND_CACHE_SECONDS = 600                   # 13.3 C2
    RATELIMIT_STORAGE_URI = os.environ.get("RATELIMIT_STORAGE_URI", "memory://")
    TRUST_PROXY = _flag("TRUST_PROXY")              # 1 behind Railway/any reverse proxy
    RATELIMIT_HEADERS_ENABLED = True
