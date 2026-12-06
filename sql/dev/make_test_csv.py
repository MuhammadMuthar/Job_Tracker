#!/usr/bin/env python3
"""DEV ONLY: writes three CSV files in the exact format of the Kaggle
"1.3M LinkedIn Jobs & Skills (2024)" dataset, with the messy cases the import
must survive. Used to test Deliverable 10 without downloading 5 GB.
    python make_test_csv.py <out_folder> [rows]
    VARIED=1 python make_test_csv.py <out_folder> 1000000   # for Deliverable 11
VARIED=1 makes the text realistic enough to time searches: about 4,000 distinct
titles built from seniority x domain x role, 20,000 companies, 40 cities, dates
spread over 60 days, and 300-1,500 character summaries from a sentence bank.
Without it, the 8 fixed titles make every keyword match most of the table.
Messy cases on purpose: company spelling variants, quotes and commas in
fields, multi-line quoted summaries, CRLF line endings (CRLF=1), skills in
mixed case with quotes, backslashes and junk, duplicate job links, rows with
no company / no job id / a bad date, and a country the database does not know."""
import csv, os, random, sys

out = sys.argv[1]; n = int(sys.argv[2]) if len(sys.argv) > 2 else 200000
os.makedirs(out, exist_ok=True)
random.seed(7)
companies = [["Acme Inc.", "ACME, Inc", "acme"], ["Systems Ltd.", "SYSTEMS LIMITED"], ["Google LLC", "Google"],
             ["Northwind Traders"], ["Contoso Pvt. Ltd."], ["Fabrikam, Inc."]] + [[f"Company {i}"] for i in range(3000)]
places = [("New York, NY", "New York", "United States"), ("Toronto, Ontario, Canada", "Toronto", "Canada"),
          ("United Kingdom", "London", "United Kingdom"), ("Sydney, New South Wales, Australia", "Sydney", "Australia"),
          ("Austin, TX", "Austin", "United States"), ("Lahore, Punjab, Pakistan", "Lahore", "Pakistan"),
          ("Atlantis", "Atlantis", "Atlantis")]
titles = ["Data Analyst", "Senior SQL Developer", "Registered Nurse", "Account Executive, Enterprise",
          'Engineer "Platform"', "Database Administrator", "Backend Developer (Python)", "Retail Associate"]
skills = ["SQL", "sql", "Python", "Excel", "Communication", "Customer service", "Teamwork", "Java", "C", "Go",
          "Power BI", "Tableau", "AWS", "Patient care", 'Microsoft "Office"', "C\\C++", "Machine Learning"] + \
         [f"skill{i}" for i in range(400)]
levels, types = ["Mid senior", "Associate"], ["Onsite", "Hybrid", "Remote"]

varied = os.environ.get("VARIED") == "1"
if varied:
    seniority = ["", "", "", "Junior ", "Senior ", "Lead ", "Principal ", "Associate ", "Staff ", "Graduate "]
    domains = ["Data", "Software", "Backend", "Frontend", "Cloud", "Security", "Network", "Clinical", "Financial",
               "Marketing", "Sales", "Supply Chain", "Mechanical", "Electrical", "Civil", "Quality", "Product",
               "Payroll", "Retail", "Customer Success", "HR", "Legal", "Research", "Machine Learning", "Database",
               "Mobile", "Embedded", "DevOps", "Business Intelligence", "Operations", "Logistics", "Pharmacy",
               "Nursing", "Construction", "Warehouse", "Energy", "Insurance", "Tax", "Audit", "Education"]
    roles = ["Analyst", "Engineer", "Developer", "Manager", "Specialist", "Coordinator", "Consultant",
             "Administrator", "Technician", "Scientist", "Architect", "Associate", "Assistant", "Director",
             "Officer", "Representative", "Supervisor", "Advisor", "Designer", "Nurse", "Accountant", "Planner",
             "Recruiter", "Intern", "Lead", "Tester", "Writer", "Strategist", "Operator", "Instructor"]
    companies = companies[:6] + [[f"{a} {b}"] for a in ["Blue", "Red", "Green", "North", "South", "East", "West",
                 "Prime", "Apex", "Summit", "River", "Lake", "Stone", "Iron", "Silver", "Golden", "Bright", "Clear",
                 "Swift", "Noble"] for b in [f"Group {i}" for i in range(1000)]]
    us = ["New York, NY", "Austin, TX", "Seattle, WA", "Chicago, IL", "Boston, MA", "Denver, CO", "Atlanta, GA",
          "Phoenix, AZ", "Miami, FL", "Dallas, TX", "San Diego, CA", "Portland, OR", "Detroit, MI", "Columbus, OH"]
    places = [(p, p.split(",")[0], "United States") for p in us] + [
        (f"{c}, {r}, Canada", c, "Canada") for c, r in [("Toronto", "Ontario"), ("Vancouver", "British Columbia"),
                                                        ("Calgary", "Alberta"), ("Ottawa", "Ontario"), ("Montreal", "Quebec")]] + [
        (f"{c}, England, United Kingdom", c, "United Kingdom") for c in ["London", "Manchester", "Leeds", "Bristol", "Birmingham"]] + [
        (f"{c}, {r}, Australia", c, "Australia") for c, r in [("Sydney", "New South Wales"), ("Melbourne", "Victoria"), ("Brisbane", "Queensland")]] + [
        ("United Kingdom", "London", "United Kingdom"), ("Atlantis", "Atlantis", "Atlantis")]
    sentences = [
        "You will work closely with {d} stakeholders to deliver reliable results.",
        "We are looking for a {t} who enjoys solving hard problems.",
        "Experience with {s1} and {s2} is required; {s3} is a plus.",
        "The team owns reporting, automation and day-to-day operations for {c}.",
        "Benefits include health insurance, a retirement plan and paid time off.",
        "You will mentor junior colleagues and review their work.",
        "Strong written and verbal communication skills are essential.",
        "This role reports to the head of {d} and works across several offices.",
        "We value curiosity, ownership and clear documentation.",
        "Previous experience in a regulated industry such as healthcare or banking is helpful.",
        "You will design, build and maintain processes that scale with the business.",
        "Travel up to 10% may be required for client meetings.",
        "We offer flexible hours and a hybrid working model.",
        "Candidates must be authorised to work in the country of the posting.",
        "Our customers rely on us for accurate data and fast support.",
    ]

P = open(os.path.join(out, "linkedin_job_postings.csv"), "w", newline="", encoding="utf-8")
S = open(os.path.join(out, "job_skills.csv"), "w", newline="", encoding="utf-8")
M = open(os.path.join(out, "job_summary.csv"), "w", newline="", encoding="utf-8")
crlf = os.environ.get("CRLF") == "1"   # CRLF=1 writes job_skills.csv with Windows line endings
wp = csv.writer(P, lineterminator="\n"); ws = csv.writer(S, lineterminator="\r\n" if crlf else "\n"); wm = csv.writer(M, lineterminator="\n")
wp.writerow(["job_link", "last_processed_time", "got_summary", "got_ner", "is_being_worked", "job_title", "company",
             "job_location", "first_seen", "search_city", "search_country", "search_position", "job_level", "job_type"])
ws.writerow(["job_link", "job_skills"]); wm.writerow(["job_link", "job_summary"])
for i in range(n):
    jid = 3700000000 + i
    if varied:
        d = random.choice(domains)
        title = f"{random.choice(seniority)}{d} {random.choice(roles)}"
    else:
        title = random.choice(titles)
    link = f"https://www.linkedin.com/jobs/view/{title.lower().replace(' ', '-')}-{jid}"
    if i % 5000 == 1: link = "https://www.linkedin.com/jobs/view/no-id-here"       # no job id
    comp = random.choice(random.choice(companies))
    if i % 4000 == 2: comp = "  "                                                   # no company
    loc, city, country = random.choice(places)
    day = f"2024-01-{1 + i % 28:02d}"
    if varied:
        k = random.randint(0, 59)
        day = f"2023-12-{k + 1:02d}" if k < 31 else f"2024-01-{k - 30:02d}"
    if i % 7000 == 3: day = "not a date"
    row = [link, "2024-01-21 07:12:29.00256+00", "t", "t", "f", title, comp, loc, day, city, country,
           title, random.choice(levels), random.choice(types)]
    wp.writerow(row)
    if i % 10000 == 4: wp.writerow(row)                                             # duplicate link
    ws.writerow([link, ", ".join(random.sample(skills, random.randint(3, 15))) +
                 (", This is a whole sentence that somebody typed into the skills box and it is far too long to be a skill name at all" if i % 50 == 0 else "")])
    if varied:
        sk = random.sample(skills[:17], 3)
        body = " ".join(random.choice(sentences).format(d=d.lower(), t=title.lower(), c=comp.strip() or "the company",
                                                        s1=sk[0], s2=sk[1], s3=sk[2])
                        for _ in range(random.randint(4, 18)))
        wm.writerow([link, f"About the role:\n{title} at {comp.strip()}.\n\n{body}"])
    else:
        wm.writerow([link, f"About the role:\n{title} at {comp.strip()}, \"great\" team.\r\nApply now, thanks."])
for f in (P, S, M): f.close()
print(f"wrote {n} postings to {out}")
