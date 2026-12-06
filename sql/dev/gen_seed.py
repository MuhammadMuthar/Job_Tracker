#!/usr/bin/env python3
"""Generates the data parts of 08_seed.sql (dev tool; the SQL file is the deliverable).

Regenerates the GENERATED sections of ../08_seed.sql in place:
section 1 (shared data) and section 2c-2 (Hassan's and Mariam's stories).
The hand-written sections (2a, 2b, 2c, 2d and the report) are kept as they are.
    python gen_seed.py
Fixed random seeds (220, 2026) make the output identical on every run.
"""
import os
OUT = os.path.dirname(os.path.abspath(__file__))
import json

HASH = "scrypt:32768:8:1$0MYihH2ffs357oBj$ab6204a93f263a2dd9d7b9d6c909210e76b162310ae832aaa1e35858e7090f574a3c5cf0f018ca5714ba36c76faa25fb8140098e93e8e54574b2471e2bbff557"

LOC = {"Lahore": ("Punjab", "PK"), "Karachi": ("Sindh", "PK"), "Islamabad": ("Islamabad Capital Territory", "PK"),
       "Dubai": ("", "AE"), "London": ("", "GB"), "Toronto": ("Ontario", "CA")}


def loc_sql(city):
    """One location row for a seed city. The import can add the same city with
    another region spelling ("London, England"), so match city + country and
    prefer the seed's own row, never "the" row with that city name."""
    region, cc = LOC[city]
    return (f"(SELECT location_id FROM locations WHERE city = {q(city)} AND country_code = {q(cc)} "
            f"ORDER BY state_region = {q(region)} DESC, location_id LIMIT 1)")


def q(v):
    if v is None: return "NULL"
    if isinstance(v, bool): return "TRUE" if v else "FALSE"
    if isinstance(v, (int, float)): return str(v)
    return "'" + str(v).replace("\\", "\\\\").replace("'", "''") + "'"

industries = ["Software", "Banking", "Telecom", "Fintech", "E-commerce", "Consulting", "Healthcare", "Education"]
locations = [("Lahore", "Punjab", "PK"), ("Karachi", "Sindh", "PK"), ("Islamabad", "Islamabad Capital Territory", "PK"),
             ("Dubai", "", "AE"), ("London", "", "GB"), ("Toronto", "Ontario", "CA")]
# name, industry, hq city, size, website
companies = [
    ("Indus Data Systems", "Software", "Lahore", "501-1000", "https://indusdata.example.com"),
    ("Ravi Software House", "Software", "Lahore", "201-500", "https://ravisoft.example.com"),
    ("Margalla Fintech", "Fintech", "Islamabad", "51-200", "https://margallafintech.example.com"),
    ("Crescent Telecom", "Telecom", "Islamabad", "5001-10000", "https://crescenttelecom.example.com"),
    ("Bolan Bank", "Banking", "Karachi", "10001+", "https://bolanbank.example.com"),
    ("Sea Breeze Commerce", "E-commerce", "Karachi", "1001-5000", "https://seabreeze.example.com"),
    ("Gulf Analytics", "Consulting", "Dubai", "201-500", "https://gulfanalytics.example.com"),
    ("Thameside Health Data", "Healthcare", "London", "501-1000", "https://thamesidehealth.example.com"),
    ("Maple Learning", "Education", "Toronto", "51-200", "https://maplelearning.example.com"),
    ("Chenab Cloud", "Software", "Lahore", "11-50", "https://chenabcloud.example.com"),
]
# skill, category id
skills = [("SQL", 1), ("Python", 1), ("Java", 1), ("JavaScript", 1), ("TypeScript", 1), ("C#", 1), ("Go", 1), ("C", 1),
          ("Django", 2), ("Flask", 2), ("React", 2), ("Spring Boot", 2), (".NET", 2), ("Node.js", 2),
          ("MySQL", 3), ("PostgreSQL", 3), ("MongoDB", 3), ("Redis", 3),
          ("AWS", 4), ("Azure", 4), ("Docker", 4), ("Kubernetes", 4), ("Linux", 4), ("CI/CD", 4),
          ("Pandas", 5), ("Power BI", 5), ("Tableau", 5), ("Machine Learning", 5), ("Excel", 5), ("Statistics", 5),
          ("Figma", 6), ("Communication", 7), ("Teamwork", 7), ("Problem Solving", 7),
          ("Banking Domain", 8), ("Agile", 8), ("Git", 9), ("Jira", 9), ("REST APIs", 10)]
# ref, title, company, city, platform, emp, mode, level, smin, smax, cur, period, posted_days_ago, skills(req), skills(opt), description
P = []
def job(ref, title, comp, city, plat, emp, mode, level, smin, smax, cur, per, days, req, opt, desc):
    P.append(dict(ref=ref, title=title, comp=comp, city=city, plat=plat, emp=emp, mode=mode, level=level, smin=smin,
                  smax=smax, cur=cur, per=per, days=days, req=req, opt=opt, desc=desc))
job("DEMO-0001", "Junior Backend Developer (Python)", "Indus Data Systems", "Lahore", "Rozee.pk", 1, 2, 2, 120000, 180000, "PKR", 5, 70, ["Python", "SQL", "Git"], ["Django", "Docker"], "Build REST APIs in Python and Django for our banking clients. Fresh graduates with strong SQL are welcome.")
job("DEMO-0002", "Database Developer", "Bolan Bank", "Karachi", "LinkedIn", 1, 1, 3, 200000, 280000, "PKR", 5, 66, ["SQL", "MySQL"], ["Banking Domain", "Python"], "Design and tune stored procedures, views and indexes for core banking reporting.")
job("DEMO-0003", "Software Engineer, Payments", "Margalla Fintech", "Islamabad", "LinkedIn", 1, 2, 3, 250000, 350000, "PKR", 5, 64, ["Java", "Spring Boot", "SQL"], ["Docker", "Kubernetes", "AWS"], "Own services in our payments platform: Java, Spring Boot, MySQL, Kafka.")
job("DEMO-0004", "Data Analyst", "Sea Breeze Commerce", "Karachi", "Rozee.pk", 1, 1, 2, 150000, 200000, "PKR", 5, 62, ["SQL", "Excel", "Power BI"], ["Python", "Statistics"], "Turn sales data into dashboards; SQL and Power BI every day.")
job("DEMO-0005", "Associate Software Engineer", "Ravi Software House", "Lahore", "Rozee.pk", 1, 1, 2, 110000, 150000, "PKR", 5, 60, ["JavaScript", "SQL"], ["React", "Node.js"], "Full-stack trainee programme for 2026 graduates.")
job("DEMO-0006", "Backend Engineer (Go)", "Chenab Cloud", "Lahore", "LinkedIn", 1, 3, 3, 300000, 420000, "PKR", 5, 58, ["Go", "PostgreSQL", "Docker"], ["Kubernetes", "Redis"], "Small team, big infrastructure: Go services on Kubernetes.")
job("DEMO-0007", "Graduate Data Engineer", "Thameside Health Data", "London", "LinkedIn", 1, 2, 2, 32000, 38000, "GBP", 6, 55, ["Python", "SQL"], ["AWS", "Pandas"], "Graduate scheme building data pipelines for NHS research partners. Visa sponsorship available.")
job("DEMO-0008", "BI Developer", "Gulf Analytics", "Dubai", "LinkedIn", 1, 1, 3, 12000, 16000, "AED", 5, 52, ["SQL", "Power BI"], ["Tableau", "Excel"], "Client dashboards for retail and logistics customers in the GCC.")
job("DEMO-0009", "Network Operations Intern", "Crescent Telecom", "Islamabad", "Rozee.pk", 5, 1, 1, 40000, 50000, "PKR", 5, 50, ["Linux", "Communication"], [], "Six-month paid internship in the network operations centre.")
job("DEMO-0010", ".NET Developer", "Bolan Bank", "Karachi", "Indeed", 1, 1, 3, 220000, 300000, "PKR", 5, 48, ["C#", ".NET", "SQL"], ["Azure"], "Maintain and modernise internet banking services.")
job("DEMO-0011", "Machine Learning Engineer", "Indus Data Systems", "Lahore", "LinkedIn", 1, 2, 4, 400000, 550000, "PKR", 5, 45, ["Python", "Machine Learning", "SQL"], ["Docker", "AWS"], "Put fraud-detection models into production.")
job("DEMO-0012", "Junior DevOps Engineer", "Margalla Fintech", "Islamabad", "Indeed", 1, 2, 2, 180000, 240000, "PKR", 5, 42, ["Linux", "Docker", "CI/CD"], ["Kubernetes", "AWS"], "Automate our build and release pipeline.")
job("DEMO-0013", "Software Developer (Remote)", "Maple Learning", "Toronto", "LinkedIn", 3, 3, 3, 45, 60, "CAD", 1, 40, ["TypeScript", "React"], ["Node.js", "PostgreSQL"], "Six-month contract building our course platform. Hourly rate.")
job("DEMO-0014", "Data Engineer", "Sea Breeze Commerce", "Karachi", "LinkedIn", 1, 2, 3, 250000, 330000, "PKR", 5, 38, ["Python", "SQL", "Pandas"], ["AWS", "Docker"], "Own the nightly ETL from our order systems.")
job("DEMO-0015", "Reporting Analyst", "Bolan Bank", "Karachi", "Rozee.pk", 1, 1, 2, 140000, 180000, "PKR", 5, 35, ["SQL", "Excel"], ["Power BI", "Banking Domain"], "Regulatory and management reporting.")
job("DEMO-0016", "Full Stack Developer", "Ravi Software House", "Lahore", "LinkedIn", 1, 2, 3, 200000, 280000, "PKR", 5, 33, ["JavaScript", "React", "Node.js"], ["MongoDB", "Docker"], "Client projects for US start-ups.")
job("DEMO-0017", "Python Developer", "Chenab Cloud", "Lahore", "Rozee.pk", 1, 3, 2, 150000, 220000, "PKR", 5, 30, ["Python", "Flask", "SQL"], ["Docker", "Redis"], "Internal tooling in Flask and MySQL.")
job("DEMO-0018", "Product Analyst", "Margalla Fintech", "Islamabad", "LinkedIn", 1, 2, 3, 220000, 300000, "PKR", 5, 28, ["SQL", "Statistics"], ["Python", "Tableau"], "A/B tests and funnel analysis for the wallet app.")
job("DEMO-0019", "Cloud Support Engineer", "Crescent Telecom", "Islamabad", "Indeed", 1, 1, 2, 160000, 210000, "PKR", 5, 26, ["Linux", "AWS"], ["Azure", "Docker"], "Support enterprise customers on our cloud.")
job("DEMO-0020", "Junior Data Scientist", "Gulf Analytics", "Dubai", "LinkedIn", 1, 2, 2, 10000, 14000, "AED", 5, 24, ["Python", "Statistics", "SQL"], ["Machine Learning", "Pandas"], "Forecasting and segmentation for retail clients.")
job("DEMO-0021", "Software Engineer, Platform", "Indus Data Systems", "Lahore", "LinkedIn", 1, 2, 3, 280000, 380000, "PKR", 5, 21, ["Java", "SQL", "Docker"], ["Kubernetes"], "Platform team: shared services and developer tooling.")
job("DEMO-0022", "Database Administrator", "Sea Breeze Commerce", "Karachi", "Rozee.pk", 1, 1, 3, 230000, 300000, "PKR", 5, 18, ["MySQL", "Linux", "SQL"], ["PostgreSQL", "AWS"], "Run and tune our MySQL fleet: replication, backups, query tuning.")
job("DEMO-0023", "Frontend Developer", "Chenab Cloud", "Lahore", "Rozee.pk", 1, 3, 2, 130000, 190000, "PKR", 5, 15, ["JavaScript", "React"], ["TypeScript", "Figma"], "Build our customer dashboard.")
job("DEMO-0024", "Analytics Engineer", "Thameside Health Data", "London", "LinkedIn", 1, 2, 3, 42000, 52000, "GBP", 6, 12, ["SQL", "Python"], ["Tableau", "Statistics"], "Model clinical data for researchers.")
job("DEMO-0025", "Trainee Software Engineer", "Crescent Telecom", "Islamabad", "Rozee.pk", 1, 1, 2, 100000, 130000, "PKR", 5, 10, ["Java", "SQL"], ["Linux"], "Twelve-month trainee programme with rotations.")
job("DEMO-0026", "Backend Developer (Django)", "Margalla Fintech", "Islamabad", "LinkedIn", 1, 2, 2, 170000, 240000, "PKR", 5, 7, ["Python", "Django", "PostgreSQL"], ["Docker", "REST APIs"], "Build lending APIs.")
job("DEMO-0027", "SQL Developer", "Gulf Analytics", "Dubai", "Indeed", 1, 1, 3, 13000, 17000, "AED", 5, 5, ["SQL", "MySQL"], ["Power BI"], "Data marts and stored procedures for client reporting.")
job("DEMO-0028", "Data Analyst Intern", "Maple Learning", "Toronto", "LinkedIn", 5, 3, 1, None, None, None, None, 3, ["Excel", "SQL"], ["Python"], "Remote summer internship. Salary not listed.")
job("DEMO-0029", "Software Engineer (Graduate)", "Bolan Bank", "Karachi", "LinkedIn", 1, 1, 2, 160000, 200000, "PKR", 5, 2, ["Java", "SQL"], ["Spring Boot", "Git"], "Graduate intake 2026.")
job("DEMO-0030", "Junior QA Engineer", "Ravi Software House", "Lahore", "Rozee.pk", 1, 1, 2, 90000, 120000, "PKR", 5, 1, ["Communication", "SQL"], ["Jira", "Agile"], "Manual and automated testing for client apps.")

# ---------------------------------------------------------------------------
# Generated part: 20 more companies and 170 more postings, from a FIXED random
# seed, so every run of this generator writes the same SQL.
import random
rng = random.Random(220)
companies += [
    ("Kaghan Logistics", "E-commerce", "Karachi", "1001-5000", "https://kaghanlogistics.example.com"),
    ("Hunza Health Tech", "Healthcare", "Islamabad", "51-200", "https://hunzahealth.example.com"),
    ("Saltoro Software", "Software", "Lahore", "201-500", "https://saltoro.example.com"),
    ("Thar Energy Analytics", "Consulting", "Karachi", "51-200", "https://tharenergy.example.com"),
    ("Swat Valley Bank", "Banking", "Islamabad", "5001-10000", "https://swatbank.example.com"),
    ("Kirthar Telecom", "Telecom", "Karachi", "1001-5000", "https://kirthartelecom.example.com"),
    ("Neelum EdTech", "Education", "Lahore", "11-50", "https://neelumedtech.example.com"),
    ("Desert Rose Payments", "Fintech", "Dubai", "201-500", "https://desertrosepay.example.com"),
    ("Palm Jumeirah Retail Tech", "E-commerce", "Dubai", "501-1000", "https://palmretail.example.com"),
    ("Camden Code Works", "Software", "London", "51-200", "https://camdencode.example.com"),
    ("Greenwich Capital Systems", "Banking", "London", "1001-5000", "https://greenwichcap.example.com"),
    ("Lakeshore Data Labs", "Consulting", "Toronto", "201-500", "https://lakeshoredata.example.com"),
    ("Northern Lights Health", "Healthcare", "Toronto", "1001-5000", "https://northernlightshealth.example.com"),
    ("Shalimar Digital", "Software", "Lahore", "51-200", "https://shalimardigital.example.com"),
    ("Faisal Mosque Fintech", "Fintech", "Islamabad", "11-50", "https://fmfintech.example.com"),
    ("Clifton Cloud Services", "Software", "Karachi", "201-500", "https://cliftoncloud.example.com"),
    ("Anarkali Commerce", "E-commerce", "Lahore", "501-1000", "https://anarkali.example.com"),
    ("Potohar Learning", "Education", "Islamabad", "51-200", "https://potohar.example.com"),
    ("Creek Harbour Consulting", "Consulting", "Dubai", "51-200", "https://creekharbour.example.com"),
    ("Margalla Health Records", "Healthcare", "Islamabad", "201-500", "https://mhr.example.com"),
]
# title, level (2 entry / 3 associate / 4 mid-senior / 1 internship), required, optional, one-line description
ROLES = [
    ("Junior Python Developer", 2, ["Python", "SQL"], ["Django", "Git"], "Build and test backend features in Python."),
    ("Backend Engineer", 3, ["Python", "PostgreSQL", "REST APIs"], ["Docker", "Redis"], "Design APIs and the data model behind them."),
    ("Java Developer", 3, ["Java", "Spring Boot", "SQL"], ["Docker", "Git"], "Maintain Java services and their MySQL databases."),
    ("Data Analyst", 2, ["SQL", "Excel"], ["Power BI", "Python"], "Answer business questions with SQL and dashboards."),
    ("Senior Data Analyst", 4, ["SQL", "Python", "Statistics"], ["Tableau", "Power BI"], "Lead analysis for the product and finance teams."),
    ("BI Developer", 3, ["SQL", "Power BI"], ["Excel", "Tableau"], "Build the reporting layer and its dashboards."),
    ("Data Engineer", 3, ["Python", "SQL", "AWS"], ["Docker", "Pandas"], "Own batch pipelines into the data warehouse."),
    ("Database Administrator", 3, ["MySQL", "Linux", "SQL"], ["PostgreSQL", "AWS"], "Backups, replication and query tuning."),
    ("Frontend Developer", 2, ["JavaScript", "React"], ["TypeScript", "Figma"], "Build responsive interfaces in React."),
    ("Full Stack Developer", 3, ["JavaScript", "Node.js", "React"], ["MongoDB", "Docker"], "Ship features end to end."),
    (".NET Developer", 3, ["C#", ".NET", "SQL"], ["Azure", "Git"], "Develop and modernise .NET applications."),
    ("DevOps Engineer", 3, ["Linux", "Docker", "CI/CD"], ["Kubernetes", "AWS"], "Automate builds, deployments and monitoring."),
    ("Cloud Engineer", 4, ["AWS", "Linux", "Docker"], ["Kubernetes", "Azure"], "Run production infrastructure on the cloud."),
    ("Machine Learning Engineer", 4, ["Python", "Machine Learning", "SQL"], ["Docker", "Pandas"], "Train and deploy models to production."),
    ("Junior Data Scientist", 2, ["Python", "Statistics"], ["Machine Learning", "SQL"], "Forecasting and experimentation."),
    ("QA Engineer", 2, ["SQL", "Communication"], ["Jira", "Agile"], "Test plans, automation and release checks."),
    ("Software Engineering Intern", 1, ["Git", "Problem Solving"], ["Python", "Java"], "Three-month paid internship with a mentor."),
    ("Data Analytics Intern", 1, ["Excel", "SQL"], ["Python", "Power BI"], "Summer internship in the analytics team."),
    ("Product Analyst", 3, ["SQL", "Statistics"], ["Python", "Tableau"], "Funnels, A/B tests and product metrics."),
    ("Mobile Backend Developer", 3, ["Go", "PostgreSQL"], ["Docker", "Redis"], "APIs for our Android and iOS apps."),
]
# currency and pay period by city; monthly PKR/AED, yearly GBP/CAD; base salary by level
PAY = {"Lahore": ("PKR", 5, {1: 45000, 2: 140000, 3: 240000, 4: 400000}),
       "Karachi": ("PKR", 5, {1: 45000, 2: 140000, 3: 240000, 4: 400000}),
       "Islamabad": ("PKR", 5, {1: 45000, 2: 140000, 3: 240000, 4: 400000}),
       "Dubai": ("AED", 5, {1: 4000, 2: 10000, 3: 15000, 4: 24000}),
       "London": ("GBP", 6, {1: 24000, 2: 34000, 3: 48000, 4: 70000}),
       "Toronto": ("CAD", 6, {1: 40000, 2: 62000, 3: 82000, 4: 115000})}
CITY_OF = {c[0]: c[2] for c in companies}
for n in range(31, 201):
    title, level, req, opt, desc = rng.choice(ROLES)
    comp = rng.choice(companies)[0]
    city = CITY_OF[comp] if rng.random() < 0.8 else rng.choice(["Lahore", "Karachi", "Islamabad", "Dubai", "London", "Toronto"])
    emp = 5 if level == 1 else (3 if rng.random() < 0.08 else 1)
    mode = rng.choices([1, 2, 3], weights=[5, 4, 2])[0]
    cur, per, base = PAY[city]
    if rng.random() < 0.15:
        smin = smax = cur = per = None                     # salary not listed
    else:
        b = base[level] * rng.uniform(0.85, 1.15)
        step = 1000 if per == 6 or cur == "PKR" else 500
        smin = int(round(b / step) * step)
        smax = int(round(b * rng.uniform(1.2, 1.45) / step) * step)
    plat = rng.choices(["LinkedIn", "Indeed", "Rozee.pk", "Glassdoor"], weights=[5, 2, 3 if CITY_OF[comp] in ("Lahore", "Karachi", "Islamabad") else 0, 1])[0]
    days = rng.randint(1, 90)
    job(f"DEMO-{n:04d}", title, comp, city, plat, emp, mode, level, smin, smax, cur, per, days,
        req, rng.sample(opt, rng.randint(1, len(opt))), desc)


out = []
w = out.append
w("""-- =============================================================================
--  Job Application & Employment Tracker  ·  CS-220
--  Deliverable 10 · seed.sql  ·  MySQL 8.0
-- -----------------------------------------------------------------------------
--  Run as the OWNER account after 01 ... 07 (and after the optional 1M import):
--    mysql -h <host> -P <port> -u <owner> -p --ssl-mode=REQUIRED <database> < 08_seed.sql
--
--  WHAT IT ADDS
--    1. Shared demo data: 4 platforms, 8 industries, 6 locations, 30 companies,
--       39 categorised skills and 200 job postings with salaries and
--       required/optional skills (DEMO-0001..0030 written by hand,
--       DEMO-0031..0200 generated from a fixed random seed). The app is fully usable WITHOUT the 1M import,
--       so a teammate can work on a laptop with a small database.
--    2. Five demo users with realistic job searches, created ONLY through the
--       stored procedures of Deliverable 7, exactly as the GUI would: every
--       status change is checked by the triggers, every history and audit row is
--       written by them. Nothing private is INSERTed directly; the only
--       direct statements are the UPDATEs of step 2d, which back-date the
--       created_at / updated_at bookkeeping columns to match each story.
--         ayesha@demo.jobtracker.test  14 applications: rejections, a ghosted
--                                       one, stale ones, upcoming interviews and
--                                       a pending offer (the "busy" dashboard)
--         bilal@demo.jobtracker.test    8 applications, a declined and an
--                                       ACCEPTED offer, two CV versions
--         sara@demo.jobtracker.test     2 applications (a new user)
--         hassan@demo.jobtracker.test   16 applications, generated stories
--         mariam@demo.jobtracker.test   16 applications, generated stories
--       (56 applications in total, every one with its full status history)
--       Password for all three: Demo#2026  (werkzeug scrypt hash below; the
--       plain password is only here because these are public demo accounts).
--       PRIORITY convention used here and in the GUI: 1 = low ... 5 = top.
--
--  RE-RUNNABLE: shared rows are upserted on their natural keys; the demo users
--  are deleted first (their private rows go by cascade, the deletion is
--  audited) and rebuilt. All dates are RELATIVE TO TODAY, so re-running the
--  seed before a demo makes everything current again ("interview in 2 days").
--
--  ALL NAMES ARE FICTIONAL. Company websites use example.com and demo emails
--  use the reserved .test domain, so nothing can reach a real person.
-- =============================================================================

SET NAMES utf8mb4;
SET time_zone = '+00:00';

-- =============================================================================
--  1. SHARED DEMO DATA
-- =============================================================================
-- "ON DUPLICATE KEY UPDATE x = x" keeps an existing row as it is, without the
-- warning INSERT IGNORE would print on every re-run.
INSERT INTO platforms (name, base_url) VALUES
    ('LinkedIn', 'https://www.linkedin.com'), ('Indeed', 'https://www.indeed.com'),
    ('Rozee.pk', 'https://www.rozee.pk'),     ('Glassdoor', 'https://www.glassdoor.com')
AS new_row ON DUPLICATE KEY UPDATE base_url = COALESCE(platforms.base_url, new_row.base_url);
""")
w("INSERT INTO industries (name) VALUES\n    " + ", ".join(f"({q(i)})" for i in industries) + "\nON DUPLICATE KEY UPDATE name = industries.name;\n")
w("INSERT INTO locations (city, state_region, country_code) VALUES\n    " +
  ",\n    ".join(f"({q(c)}, {q(s)}, {q(cc)})" for c, s, cc in locations) + "\nON DUPLICATE KEY UPDATE city = locations.city;\n")
w("""-- Companies: insert by name (the normalised-name key stops duplicates), then
-- fill in the details, also for a company the 1M import may already have created.
INSERT INTO companies (name) VALUES\n    """ + ",\n    ".join(f"({q(c[0])})" for c in companies) + "\nON DUPLICATE KEY UPDATE name = companies.name;")
for name, ind, city, size, web in companies:
    w(f"""UPDATE companies c
   JOIN industries i ON i.name = {q(ind)}
   SET c.industry_id = i.industry_id, c.hq_location_id = {loc_sql(city)},
       c.company_size = {q(size)}, c.website_url = {q(web)}
 WHERE c.name = {q(name)};""")
w("""
-- Skills: a curated, categorised core. The import adds thousands more, without
-- a category; an existing skill keeps its row and gets the category.
INSERT INTO skills (name, skill_category_id) VALUES\n    """ +
  ",\n    ".join(f"({q(s)}, {c})" for s, c in skills) +
  "\nAS new_row\nON DUPLICATE KEY UPDATE skill_category_id = COALESCE(skills.skill_category_id, new_row.skill_category_id);\n")

w("""-- Curated postings. external_ref DEMO-nnnn on a real platform; dates relative to
-- today; expiry 30 days ahead so they stay open whenever the seed is run.
-- Salaries in their own currency and pay period (PKR monthly, GBP yearly, CAD
-- hourly...): the views convert them to annual USD.""")
rows = []
for p in P:
    rows.append(f"""    ((SELECT company_id FROM companies WHERE name = {q(p['comp'])}),
     {loc_sql(p['city'])},
     (SELECT platform_id FROM platforms WHERE name = {q(p['plat'])}), {q(p['ref'])}, {q(p['title'])},
     {q(p['desc'])},
     {p['emp']}, {p['mode']}, {p['level']}, {q(p['smin'])}, {q(p['smax'])}, {q(p['cur'])}, {q(p['per'])},
     CURRENT_DATE - INTERVAL {p['days']} DAY, CURRENT_DATE + INTERVAL 30 DAY)""")
w("""INSERT INTO job_postings (company_id, location_id, platform_id, external_ref, title, description,
                          employment_type_id, work_mode_id, experience_level_id,
                          salary_min, salary_max, currency_code, pay_period_id, posted_date, expiry_date)
VALUES
""" + ",\n".join(rows) + """
AS new_row
ON DUPLICATE KEY UPDATE
    company_id = new_row.company_id, location_id = new_row.location_id, title = new_row.title,
    description = new_row.description, employment_type_id = new_row.employment_type_id,
    work_mode_id = new_row.work_mode_id, experience_level_id = new_row.experience_level_id,
    salary_min = new_row.salary_min, salary_max = new_row.salary_max,
    currency_code = new_row.currency_code, pay_period_id = new_row.pay_period_id,
    posted_date = new_row.posted_date, expiry_date = new_row.expiry_date, closed_at = NULL;
""")
js = []
for p in P:
    for s in p['req']: js.append(f"({q(p['ref'])}, {q(s)}, TRUE)")
    for s in p['opt']: js.append(f"({q(p['ref'])}, {q(s)}, FALSE)")
w("""-- Required and optional skills of the curated postings.
INSERT INTO job_skills (job_id, skill_id, is_required)
SELECT * FROM (
SELECT jp.job_id, s.skill_id, v.is_required
  FROM (VALUES
        """ + ",\n        ".join("ROW" + x for x in js) + """
       ) AS v (external_ref, skill_name, is_required)
  JOIN job_postings jp ON jp.external_ref = v.external_ref
                      AND jp.platform_id IN (SELECT platform_id FROM platforms
                                              WHERE name IN ('LinkedIn', 'Indeed', 'Rozee.pk', 'Glassdoor'))
  JOIN skills s ON s.name = v.skill_name
) AS new_row
ON DUPLICATE KEY UPDATE is_required = new_row.is_required;
""")

PART1 = "\n".join(out)
print("ok", len(P), "postings", len(js), "job skills")


# ---------------------------------------------------------------------------
# Part 2b: two more demo users whose stories are GENERATED (fixed seed) but
# still written as CALLs to the same procedures, so every step is checked.
srng = random.Random(2026)
DAYS = {p["ref"]: p["days"] for p in P}

def story(var, resumes, n_apps, offer_end):
    """Return SQL lines for n_apps applications of user @var.
    offer_end: what happens to an offer received more than 6 days ago."""
    lines, offers = [], 0
    pool = [p["ref"] for p in P[30:] if p["days"] >= 4]
    for k, ref in enumerate(sorted(srng.sample(pool, n_apps), key=lambda r: -DAYS[r])):
        a = f"@{var}_{k + 1:02d}"
        d = srng.randint(max(1, DAYS[ref] - 12), DAYS[ref] - 1)          # applied after it was posted
        chan = srng.choices(["job_board", "company_site", "career_fair", "recruiter_outreach"], [6, 2, 1, 1])[0]
        res = srng.choice(resumes)
        lines.append(f"CALL tmp_seed_apply(@{var}, '{ref}', {res}, '{chan}', NULL, {d}, {srng.randint(1, 5)}, NULL, {a});")

        def step(code, gap_lo=2, gap_hi=7, note=None):
            nonlocal d
            nd = d - srng.randint(gap_lo, gap_hi)
            if nd < 1:
                return False                     # the story has not got this far yet
            d = nd
            lines.append(f"CALL tmp_seed_status(@{var}, {a}, '{code}', {d}, {q(note)});")
            return True

        r = srng.random()
        if r < 0.20:
            continue                                            # still "applied"
        if r < 0.35:
            step("ghosted", 21, 30, "No reply"); continue
        if r < 0.55:
            step("rejected", 4, 14); continue
        if not step("screening"):
            continue
        r = srng.random()
        if r < 0.30:
            step("rejected"); continue
        if r < 0.40:
            step("withdrawn", note="Lost interest after the screening call"); continue
        if not step("interviewing"):
            continue
        failed = False
        for rnd in range(srng.randint(1, 2)):
            nd = d - srng.randint(1, 5)
            itype = ["technical", "final"][rnd]
            if nd < 1:                                          # interview still to come
                lines.append(f"CALL tmp_seed_interview(@{var}, {a}, '{itype}', 'video', {srng.randint(1, 6)}, NULL, NULL, 'pending', NULL, @i);")
                failed = None
                break
            d = nd
            outcome = "failed" if srng.random() < 0.3 else "passed"
            lines.append(f"CALL tmp_seed_interview(@{var}, {a}, '{itype}', 'video', -{d}, NULL, NULL, '{outcome}', NULL, @i);")
            if outcome == "failed":
                failed = True
                break
        if failed is None:
            continue
        if failed or offers >= 1 or srng.random() < 0.4:
            step("rejected", 1, 5); continue
        nd = d - srng.randint(2, 6)
        if nd < 1:
            continue
        d = nd
        offers += 1
        post = next(p for p in P if p["ref"] == ref)
        cur = post["cur"] or "PKR"                      # offered in the posting's own currency
        per = {5: "monthly", 6: "yearly"}.get(post["per"], "monthly")
        lo, hi = (post["smin"], post["smax"]) if post["smin"] else (150000, 250000)
        unit = 1000 if per == "yearly" or cur == "PKR" else 500
        sal = int(round(srng.uniform(lo, hi) / unit) * unit)
        if d <= 6:          # recent: still pending, deadline a week after it arrived
            lines.append(f"CALL tmp_seed_offer(@{var}, {a}, {sal}, '{cur}', '{per}', NULL, 'Medical, annual bonus', {d}, {7 - d}, 30);")
        else:
            lines.append(f"CALL tmp_seed_offer(@{var}, {a}, {sal}, '{cur}', '{per}', NULL, 'Medical, annual bonus', {d}, {-(d - 7)}, 30);")
            step(offer_end, 1, 4, "Accepted the offer" if offer_end == "accepted" else "Declined the offer")
    return lines

b = []
b.append("""
-- -----------------------------------------------------------------------------
--  2c-2. Hassan and Mariam: GENERATED stories (fixed random seed in the
--  generator), written as the same procedure calls, so the triggers check
--  every transition exactly as they do for the hand-written users above.
-- -----------------------------------------------------------------------------
CALL sp_register_user('Hassan Raza', 'hassan@demo.jobtracker.test', @demo_hash, @hassan);
CALL sp_update_profile(@hassan, 'Hassan Raza', '+923331110004', 'COMSATS University Islamabad',
                       'BS Software Engineering', 2025, @loc_islamabad, 'Asia/Karachi');
CALL sp_set_preferences(@hassan, 200000, 'PKR', 5, @loc_islamabad, 2, 1, 3, TRUE);""")
for sk, pr, yr in [("Java", 4, 2.0), ("Spring Boot", 3, 1.0), ("SQL", 4, 2.0), ("Docker", 3, 1.0), ("Linux", 3, 1.5), ("AWS", 2, 0.5)]:
    b.append(f"CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = {q(sk)}), {pr}, {yr});")
b.append("CALL sp_add_resume(@hassan, 'Java CV', 'v2', 'demo/hassan/java_cv_v2.pdf', TRUE, @h_cv_java);")
b.append("CALL sp_add_resume(@hassan, 'Cloud CV', 'v1', 'demo/hassan/cloud_cv_v1.pdf', FALSE, @h_cv_cloud);")
b += story("hassan", ["@h_cv_java", "@h_cv_cloud"], 16, "accepted")
b.append("""CALL sp_add_reminder(@hassan, NULL, NULL, 'networking', 'Message the Swat Valley Bank recruiter',
     TIMESTAMP(CURRENT_DATE + INTERVAL 3 DAY, '10:00:00'), @r);
CALL sp_record_login(@hassan);

CALL sp_register_user('Mariam Yousaf', 'mariam@demo.jobtracker.test', @demo_hash, @mariam);
CALL sp_update_profile(@mariam, 'Mariam Yousaf', '+923451110005', 'Lahore University of Management Sciences',
                       'BSc Economics and Mathematics', 2026, @loc_lahore, 'Asia/Karachi');
CALL sp_set_preferences(@mariam, 160000, 'PKR', 5, @loc_lahore, 2, 1, 2, FALSE);""")
for sk, pr, yr in [("SQL", 4, 1.5), ("Excel", 5, 3.0), ("Python", 3, 1.0), ("Tableau", 3, 1.0), ("Statistics", 4, 2.0), ("Power BI", 3, 1.0)]:
    b.append(f"CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = {q(sk)}), {pr}, {yr});")
b.append("CALL sp_add_resume(@mariam, 'Analytics CV', 'v1', 'demo/mariam/analytics_cv_v1.pdf', TRUE, @m_cv);")
b += story("mariam", ["NULL"], 16, "declined")
b.append("""CALL sp_add_reminder(@mariam, NULL, NULL, 'custom', 'Finish the Tableau certificate',
     TIMESTAMP(CURRENT_DATE - INTERVAL 1 DAY, '20:00:00'), @r);
CALL sp_record_login(@mariam);
""")
PART2B = "\n".join(b)

SEED = os.path.join(OUT, "..", "08_seed.sql")
cur = open(SEED, encoding="utf-8").read()
SEC2 = "-- =============================================================================\n--  2. DEMO USERS"
SEC2C2 = "\n-- -----------------------------------------------------------------------------\n--  2c-2."
SEC2D = "\n-- -----------------------------------------------------------------------------\n--  2d."
assert cur.count(SEC2) == cur.count(SEC2C2) == cur.count(SEC2D) == 1, "section markers not found"
hand = cur[cur.index(SEC2):cur.index(SEC2C2)]
tail = cur[cur.index(SEC2D):]
open(SEED, "w", encoding="utf-8").write(PART1 + "\n" + hand + PART2B.lstrip("\n").join(["\n", "\n"]) + tail.lstrip("\n"))
print("part2b", sum(1 for x in b if "tmp_seed_apply" in x), "applications")
