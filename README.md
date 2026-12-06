# Job Tracker

A job application and employment tracker built on a **MySQL 8** database with a **Flask** front end. Search real job postings, track each application from *saved* to *offer*, and see how your search is going.

![Dashboard](screenshots/01_dashboard.png)

## Features

- **Job search** over 100k postings (Kaggle "1.3M LinkedIn Jobs & Skills"), with skill-based match scores
- **Kanban board** for applications; illegal status moves are rejected by the database
- **Interviews, offers, contacts and reminders**, with a calendar view
- **Insights**: response rates, funnel and market trends
- Light and dark theme

## How it works

All business rules live in the database: 31 tables, 27 views, triggers, stored procedures and nightly events. Flask only calls procedures and reads views, with a restricted `jt_app` account that cannot change the schema.

| Part | Where |
|---|---|
| SQL scripts (schema to seed, 94 tests) | [`sql/`](sql) |
| Flask app | [`app/`](app) |
| Design, normalization proof | [`DESIGN.md`](DESIGN.md), [`01_design_review_and_erd.md`](01_design_review_and_erd.md) |
| Full ERD (31 tables) | [`01_erd.svg`](01_erd.svg) (master), [`01_erd.png`](01_erd.png), [`01_erd.pdf`](01_erd.pdf) |
| Setup, team workflow, deployment | [`RUN_GUIDE.md`](RUN_GUIDE.md) |

## Entity-relationship diagram

![ERD, 31 tables](01_erd.svg)

## Quick start

```bash
# 1. Build the database (scripts 01 to 08, then the tests), see RUN_GUIDE.md section 2
# 2. Run the app
cd app
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env        # fill in the database login
flask check-db && flask run
```

## Deploy

Runs on Railway with gunicorn. Steps are in [`RUN_GUIDE.md`](RUN_GUIDE.md), section 6.8.

## Stack

MySQL 8.4 · Python 3.11 · Flask · Bootstrap · Chart.js · SortableJS · FullCalendar

---

*CS-220 course project, group of three.*
