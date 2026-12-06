"""
Test set-up. These are INTEGRATION tests: they run the real app against a real
database (the one named in .env), logged in as jt_app, the same as production.

* Run them against your LOCAL copy, never the shared database: they create a
  throw-away user per run (e-mail ...@tests.jobtracker.test) and deactivate it
  at the end. sql/10_tests.sql deletes such users the next time it runs.
* They need the demo seed (sql/08_seed.sql) for the read-only page tests.

    cd app && python -m pytest -q
"""
import uuid

import pytest

from app import create_app
from config import Config

DEMO_EMAIL, DEMO_PASSWORD = "ayesha@demo.jobtracker.test", "Demo#2026"


class TestConfig(Config):
    TESTING = True
    WTF_CSRF_ENABLED = False            # one test turns it back on to prove it works
    RATELIMIT_ENABLED = False


@pytest.fixture(scope="session")
def app():
    return create_app(TestConfig)


@pytest.fixture()
def client(app):
    return app.test_client()


def login(client, email=DEMO_EMAIL, password=DEMO_PASSWORD):
    return client.post("/login", data={"email": email, "password": password})


@pytest.fixture()
def demo(client):
    """A client logged in as the demo user Ayesha (read-only tests)."""
    assert login(client).status_code == 302
    return client


@pytest.fixture()
def fresh(app):
    """A client logged in as a brand-new user, deactivated after the test."""
    c = app.test_client()
    email = f"pytest-{uuid.uuid4().hex[:10]}@tests.jobtracker.test"
    r = c.post("/register", data={"full_name": "Py Test", "email": email,
                                  "password": "a-long-test-password", "confirm": "a-long-test-password"})
    assert r.status_code == 302, r.data
    yield c
    c.post("/profile/deactivate", data={"confirm_text": "DELETE", "password": "a-long-test-password"})
