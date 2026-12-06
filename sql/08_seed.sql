-- =============================================================================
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

INSERT INTO industries (name) VALUES
    ('Software'), ('Banking'), ('Telecom'), ('Fintech'), ('E-commerce'), ('Consulting'), ('Healthcare'), ('Education')
ON DUPLICATE KEY UPDATE name = industries.name;

INSERT INTO locations (city, state_region, country_code) VALUES
    ('Lahore', 'Punjab', 'PK'),
    ('Karachi', 'Sindh', 'PK'),
    ('Islamabad', 'Islamabad Capital Territory', 'PK'),
    ('Dubai', '', 'AE'),
    ('London', '', 'GB'),
    ('Toronto', 'Ontario', 'CA')
ON DUPLICATE KEY UPDATE city = locations.city;

-- Companies: insert by name (the normalised-name key stops duplicates), then
-- fill in the details, also for a company the 1M import may already have created.
INSERT INTO companies (name) VALUES
    ('Indus Data Systems'),
    ('Ravi Software House'),
    ('Margalla Fintech'),
    ('Crescent Telecom'),
    ('Bolan Bank'),
    ('Sea Breeze Commerce'),
    ('Gulf Analytics'),
    ('Thameside Health Data'),
    ('Maple Learning'),
    ('Chenab Cloud'),
    ('Kaghan Logistics'),
    ('Hunza Health Tech'),
    ('Saltoro Software'),
    ('Thar Energy Analytics'),
    ('Swat Valley Bank'),
    ('Kirthar Telecom'),
    ('Neelum EdTech'),
    ('Desert Rose Payments'),
    ('Palm Jumeirah Retail Tech'),
    ('Camden Code Works'),
    ('Greenwich Capital Systems'),
    ('Lakeshore Data Labs'),
    ('Northern Lights Health'),
    ('Shalimar Digital'),
    ('Faisal Mosque Fintech'),
    ('Clifton Cloud Services'),
    ('Anarkali Commerce'),
    ('Potohar Learning'),
    ('Creek Harbour Consulting'),
    ('Margalla Health Records')
ON DUPLICATE KEY UPDATE name = companies.name;
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '501-1000', c.website_url = 'https://indusdata.example.com'
 WHERE c.name = 'Indus Data Systems';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://ravisoft.example.com'
 WHERE c.name = 'Ravi Software House';
UPDATE companies c
   JOIN industries i ON i.name = 'Fintech'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://margallafintech.example.com'
 WHERE c.name = 'Margalla Fintech';
UPDATE companies c
   JOIN industries i ON i.name = 'Telecom'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '5001-10000', c.website_url = 'https://crescenttelecom.example.com'
 WHERE c.name = 'Crescent Telecom';
UPDATE companies c
   JOIN industries i ON i.name = 'Banking'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '10001+', c.website_url = 'https://bolanbank.example.com'
 WHERE c.name = 'Bolan Bank';
UPDATE companies c
   JOIN industries i ON i.name = 'E-commerce'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '1001-5000', c.website_url = 'https://seabreeze.example.com'
 WHERE c.name = 'Sea Breeze Commerce';
UPDATE companies c
   JOIN industries i ON i.name = 'Consulting'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://gulfanalytics.example.com'
 WHERE c.name = 'Gulf Analytics';
UPDATE companies c
   JOIN industries i ON i.name = 'Healthcare'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '501-1000', c.website_url = 'https://thamesidehealth.example.com'
 WHERE c.name = 'Thameside Health Data';
UPDATE companies c
   JOIN industries i ON i.name = 'Education'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://maplelearning.example.com'
 WHERE c.name = 'Maple Learning';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '11-50', c.website_url = 'https://chenabcloud.example.com'
 WHERE c.name = 'Chenab Cloud';
UPDATE companies c
   JOIN industries i ON i.name = 'E-commerce'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '1001-5000', c.website_url = 'https://kaghanlogistics.example.com'
 WHERE c.name = 'Kaghan Logistics';
UPDATE companies c
   JOIN industries i ON i.name = 'Healthcare'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://hunzahealth.example.com'
 WHERE c.name = 'Hunza Health Tech';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://saltoro.example.com'
 WHERE c.name = 'Saltoro Software';
UPDATE companies c
   JOIN industries i ON i.name = 'Consulting'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://tharenergy.example.com'
 WHERE c.name = 'Thar Energy Analytics';
UPDATE companies c
   JOIN industries i ON i.name = 'Banking'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '5001-10000', c.website_url = 'https://swatbank.example.com'
 WHERE c.name = 'Swat Valley Bank';
UPDATE companies c
   JOIN industries i ON i.name = 'Telecom'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '1001-5000', c.website_url = 'https://kirthartelecom.example.com'
 WHERE c.name = 'Kirthar Telecom';
UPDATE companies c
   JOIN industries i ON i.name = 'Education'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '11-50', c.website_url = 'https://neelumedtech.example.com'
 WHERE c.name = 'Neelum EdTech';
UPDATE companies c
   JOIN industries i ON i.name = 'Fintech'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://desertrosepay.example.com'
 WHERE c.name = 'Desert Rose Payments';
UPDATE companies c
   JOIN industries i ON i.name = 'E-commerce'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '501-1000', c.website_url = 'https://palmretail.example.com'
 WHERE c.name = 'Palm Jumeirah Retail Tech';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://camdencode.example.com'
 WHERE c.name = 'Camden Code Works';
UPDATE companies c
   JOIN industries i ON i.name = 'Banking'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '1001-5000', c.website_url = 'https://greenwichcap.example.com'
 WHERE c.name = 'Greenwich Capital Systems';
UPDATE companies c
   JOIN industries i ON i.name = 'Consulting'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://lakeshoredata.example.com'
 WHERE c.name = 'Lakeshore Data Labs';
UPDATE companies c
   JOIN industries i ON i.name = 'Healthcare'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
       c.company_size = '1001-5000', c.website_url = 'https://northernlightshealth.example.com'
 WHERE c.name = 'Northern Lights Health';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://shalimardigital.example.com'
 WHERE c.name = 'Shalimar Digital';
UPDATE companies c
   JOIN industries i ON i.name = 'Fintech'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '11-50', c.website_url = 'https://fmfintech.example.com'
 WHERE c.name = 'Faisal Mosque Fintech';
UPDATE companies c
   JOIN industries i ON i.name = 'Software'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://cliftoncloud.example.com'
 WHERE c.name = 'Clifton Cloud Services';
UPDATE companies c
   JOIN industries i ON i.name = 'E-commerce'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
       c.company_size = '501-1000', c.website_url = 'https://anarkali.example.com'
 WHERE c.name = 'Anarkali Commerce';
UPDATE companies c
   JOIN industries i ON i.name = 'Education'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://potohar.example.com'
 WHERE c.name = 'Potohar Learning';
UPDATE companies c
   JOIN industries i ON i.name = 'Consulting'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
       c.company_size = '51-200', c.website_url = 'https://creekharbour.example.com'
 WHERE c.name = 'Creek Harbour Consulting';
UPDATE companies c
   JOIN industries i ON i.name = 'Healthcare'
   SET c.industry_id = i.industry_id, c.hq_location_id = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
       c.company_size = '201-500', c.website_url = 'https://mhr.example.com'
 WHERE c.name = 'Margalla Health Records';

-- Skills: a curated, categorised core. The import adds thousands more, without
-- a category; an existing skill keeps its row and gets the category.
INSERT INTO skills (name, skill_category_id) VALUES
    ('SQL', 1),
    ('Python', 1),
    ('Java', 1),
    ('JavaScript', 1),
    ('TypeScript', 1),
    ('C#', 1),
    ('Go', 1),
    ('C', 1),
    ('Django', 2),
    ('Flask', 2),
    ('React', 2),
    ('Spring Boot', 2),
    ('.NET', 2),
    ('Node.js', 2),
    ('MySQL', 3),
    ('PostgreSQL', 3),
    ('MongoDB', 3),
    ('Redis', 3),
    ('AWS', 4),
    ('Azure', 4),
    ('Docker', 4),
    ('Kubernetes', 4),
    ('Linux', 4),
    ('CI/CD', 4),
    ('Pandas', 5),
    ('Power BI', 5),
    ('Tableau', 5),
    ('Machine Learning', 5),
    ('Excel', 5),
    ('Statistics', 5),
    ('Figma', 6),
    ('Communication', 7),
    ('Teamwork', 7),
    ('Problem Solving', 7),
    ('Banking Domain', 8),
    ('Agile', 8),
    ('Git', 9),
    ('Jira', 9),
    ('REST APIs', 10)
AS new_row
ON DUPLICATE KEY UPDATE skill_category_id = COALESCE(skills.skill_category_id, new_row.skill_category_id);

-- Curated postings. external_ref DEMO-nnnn on a real platform; dates relative to
-- today; expiry 30 days ahead so they stay open whenever the seed is run.
-- Salaries in their own currency and pay period (PKR monthly, GBP yearly, CAD
-- hourly...): the views convert them to annual USD.
INSERT INTO job_postings (company_id, location_id, platform_id, external_ref, title, description,
                          employment_type_id, work_mode_id, experience_level_id,
                          salary_min, salary_max, currency_code, pay_period_id, posted_date, expiry_date)
VALUES
    ((SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0001', 'Junior Backend Developer (Python)',
     'Build REST APIs in Python and Django for our banking clients. Fresh graduates with strong SQL are welcome.',
     1, 2, 2, 120000, 180000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 70 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0002', 'Database Developer',
     'Design and tune stored procedures, views and indexes for core banking reporting.',
     1, 1, 3, 200000, 280000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 66 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0003', 'Software Engineer, Payments',
     'Own services in our payments platform: Java, Spring Boot, MySQL, Kafka.',
     1, 2, 3, 250000, 350000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 64 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0004', 'Data Analyst',
     'Turn sales data into dashboards; SQL and Power BI every day.',
     1, 1, 2, 150000, 200000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 62 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0005', 'Associate Software Engineer',
     'Full-stack trainee programme for 2026 graduates.',
     1, 1, 2, 110000, 150000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 60 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0006', 'Backend Engineer (Go)',
     'Small team, big infrastructure: Go services on Kubernetes.',
     1, 3, 3, 300000, 420000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 58 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0007', 'Graduate Data Engineer',
     'Graduate scheme building data pipelines for NHS research partners. Visa sponsorship available.',
     1, 2, 2, 32000, 38000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 55 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0008', 'BI Developer',
     'Client dashboards for retail and logistics customers in the GCC.',
     1, 1, 3, 12000, 16000, 'AED', 5,
     CURRENT_DATE - INTERVAL 52 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0009', 'Network Operations Intern',
     'Six-month paid internship in the network operations centre.',
     5, 1, 1, 40000, 50000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 50 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0010', '.NET Developer',
     'Maintain and modernise internet banking services.',
     1, 1, 3, 220000, 300000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 48 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0011', 'Machine Learning Engineer',
     'Put fraud-detection models into production.',
     1, 2, 4, 400000, 550000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 45 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0012', 'Junior DevOps Engineer',
     'Automate our build and release pipeline.',
     1, 2, 2, 180000, 240000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 42 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0013', 'Software Developer (Remote)',
     'Six-month contract building our course platform. Hourly rate.',
     3, 3, 3, 45, 60, 'CAD', 1,
     CURRENT_DATE - INTERVAL 40 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0014', 'Data Engineer',
     'Own the nightly ETL from our order systems.',
     1, 2, 3, 250000, 330000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 38 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0015', 'Reporting Analyst',
     'Regulatory and management reporting.',
     1, 1, 2, 140000, 180000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 35 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0016', 'Full Stack Developer',
     'Client projects for US start-ups.',
     1, 2, 3, 200000, 280000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 33 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0017', 'Python Developer',
     'Internal tooling in Flask and MySQL.',
     1, 3, 2, 150000, 220000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 30 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0018', 'Product Analyst',
     'A/B tests and funnel analysis for the wallet app.',
     1, 2, 3, 220000, 300000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 28 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0019', 'Cloud Support Engineer',
     'Support enterprise customers on our cloud.',
     1, 1, 2, 160000, 210000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 26 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0020', 'Junior Data Scientist',
     'Forecasting and segmentation for retail clients.',
     1, 2, 2, 10000, 14000, 'AED', 5,
     CURRENT_DATE - INTERVAL 24 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0021', 'Software Engineer, Platform',
     'Platform team: shared services and developer tooling.',
     1, 2, 3, 280000, 380000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 21 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0022', 'Database Administrator',
     'Run and tune our MySQL fleet: replication, backups, query tuning.',
     1, 1, 3, 230000, 300000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 18 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0023', 'Frontend Developer',
     'Build our customer dashboard.',
     1, 3, 2, 130000, 190000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 15 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0024', 'Analytics Engineer',
     'Model clinical data for researchers.',
     1, 2, 3, 42000, 52000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 12 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0025', 'Trainee Software Engineer',
     'Twelve-month trainee programme with rotations.',
     1, 1, 2, 100000, 130000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 10 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0026', 'Backend Developer (Django)',
     'Build lending APIs.',
     1, 2, 2, 170000, 240000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 7 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0027', 'SQL Developer',
     'Data marts and stored procedures for client reporting.',
     1, 1, 3, 13000, 17000, 'AED', 5,
     CURRENT_DATE - INTERVAL 5 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0028', 'Data Analyst Intern',
     'Remote summer internship. Salary not listed.',
     5, 3, 1, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 3 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0029', 'Software Engineer (Graduate)',
     'Graduate intake 2026.',
     1, 1, 2, 160000, 200000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 2 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0030', 'Junior QA Engineer',
     'Manual and automated testing for client apps.',
     1, 1, 2, 90000, 120000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0031', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 255000, 321000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 51 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Palm Jumeirah Retail Tech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0032', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 2, 2, 132000, 168000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 24 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Greenwich Capital Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0033', '.NET Developer',
     'Develop and modernise .NET applications.',
     1, 2, 3, 48000, 60000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0034', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 1, 3, 231000, 321000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 36 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0035', 'Java Developer',
     'Maintain Java services and their MySQL databases.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 36 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0036', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 3, 3, 232000, 287000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 45 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0037', 'Data Engineer',
     'Own batch pipelines into the data warehouse.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0038', 'QA Engineer',
     'Test plans, automation and release checks.',
     3, 2, 2, 128000, 160000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 13 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Faisal Mosque Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0039', '.NET Developer',
     'Develop and modernise .NET applications.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 79 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0040', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 2, 2, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 68 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0041', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 2, 4, 64000, 81000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 4 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0042', 'Frontend Developer',
     'Build responsive interfaces in React.',
     1, 3, 2, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 90 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Hunza Health Tech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0043', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 48 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0044', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 1, 2, 153000, 190000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 81 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0045', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 46 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0046', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 3, 2, 38000, 55000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 60 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0047', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 134000, 190000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 84 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0048', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 140000, 170000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 55 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0049', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 2, 3, 47000, 63000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 66 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0050', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 14500, 19500, 'AED', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kaghan Logistics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0051', '.NET Developer',
     'Develop and modernise .NET applications.',
     1, 2, 3, 263000, 371000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 64 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Northern Lights Health'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0052', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 2, 3, 94000, 123000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 60 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0053', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 235000, 287000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 35 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0054', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 2, 3, 273000, 358000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 85 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0055', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 1, 3, 275000, 353000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 88 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0056', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 2, 2, 155000, 214000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 16 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0057', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 36 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Faisal Mosque Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0058', 'Junior Python Developer',
     'Build and test backend features in Python.',
     3, 2, 2, 145000, 178000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 32 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0059', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 26000, 35000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 31 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0060', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 2, 2, 119000, 155000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0061', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 2, 4, 431000, 592000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 19 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0062', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 2, 3, 260000, 333000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 89 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0063', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 3, 2, 139000, 194000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 81 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0064', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 2, 1, 47000, 66000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 32 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0065', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 1, 3, 17000, 22500, 'AED', 5,
     CURRENT_DATE - INTERVAL 26 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Saltoro Software'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0066', 'Senior Data Analyst',
     'Lead analysis for the product and finance teams.',
     3, 1, 4, 393000, 497000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 22 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0067', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 2, 4, 21000, 28500, 'AED', 5,
     CURRENT_DATE - INTERVAL 9 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0068', 'Frontend Developer',
     'Build responsive interfaces in React.',
     1, 3, 2, 54000, 77000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 43 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Faisal Mosque Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0069', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 3, 2, 11000, 13500, 'AED', 5,
     CURRENT_DATE - INTERVAL 30 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0070', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 3, 4, 387000, 530000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0071', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 1, 1, 22000, 29000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 6 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kaghan Logistics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0072', 'Data Engineer',
     'Own batch pipelines into the data warehouse.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 50 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0073', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 2, 3, 268000, 358000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 77 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Northern Lights Health'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0074', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 1, 1, 39000, 51000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 8 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0075', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     3, 2, 4, 369000, 526000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 52 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0076', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 1, 4, 358000, 469000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 21 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Greenwich Capital Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0077', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 2, 2, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 28 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0078', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 37 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0079', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 3, 2, 129000, 162000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 66 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0080', 'Senior Data Analyst',
     'Lead analysis for the product and finance teams.',
     1, 2, 4, 417000, 604000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 43 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Saltoro Software'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0081', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 1, 2, 134000, 186000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 88 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0082', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 2, 3, 220000, 265000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0083', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 12 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0084', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 51000, 63000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 44 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0085', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 1, 2, 121000, 162000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 61 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0086', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 1, 4, 439000, 617000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 20 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0087', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 2, 3, 70000, 93000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 88 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0088', 'Full Stack Developer',
     'Ship features end to end.',
     1, 2, 3, 220000, 295000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 18 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0089', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 2, 1, 4000, 5000, 'AED', 5,
     CURRENT_DATE - INTERVAL 4 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Northern Lights Health'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0090', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 3, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 84 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0091', 'Java Developer',
     'Maintain Java services and their MySQL databases.',
     1, 1, 3, 240000, 310000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 8 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Hunza Health Tech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0092', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 2, 3, 214000, 276000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 88 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Neelum EdTech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0093', 'Full Stack Developer',
     'Ship features end to end.',
     1, 3, 3, 240000, 347000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 73 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0094', 'Full Stack Developer',
     'Ship features end to end.',
     1, 1, 3, 78000, 96000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 20 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0095', 'Frontend Developer',
     'Build responsive interfaces in React.',
     1, 2, 2, 9500, 11500, 'AED', 5,
     CURRENT_DATE - INTERVAL 23 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0096', 'Java Developer',
     'Maintain Java services and their MySQL databases.',
     1, 1, 3, 221000, 284000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 6 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Palm Jumeirah Retail Tech'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0097', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 1, 3, 15000, 20000, 'AED', 5,
     CURRENT_DATE - INTERVAL 8 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0098', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 3, 4, 27000, 37000, 'AED', 5,
     CURRENT_DATE - INTERVAL 21 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0099', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 3, 3, 16000, 23000, 'AED', 5,
     CURRENT_DATE - INTERVAL 76 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0100', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 138000, 191000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 31 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0101', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 2, 3, 229000, 291000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 59 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0102', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 3, 1, 48000, 59000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0103', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 143000, 193000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 22 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0104', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 36000, 45000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 31 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0105', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 2, 3, 15500, 22000, 'AED', 5,
     CURRENT_DATE - INTERVAL 72 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0106', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 2, 3, 17000, 21500, 'AED', 5,
     CURRENT_DATE - INTERVAL 73 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0107', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 3, 2, 29000, 40000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 89 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0108', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 3, 2, 149000, 213000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 80 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0109', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     3, 2, 3, 253000, 339000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 39 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0110', 'Full Stack Developer',
     'Ship features end to end.',
     1, 3, 3, 246000, 298000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 81 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0111', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 43000, 61000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 37 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0112', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 1, 4, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 34 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0113', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 49 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Neelum EdTech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0114', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 2, 2, 145000, 201000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 86 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kaghan Logistics'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0115', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 33000, 44000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 19 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0116', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 1, 3, 90000, 111000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 51 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0117', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 2, 3, 229000, 321000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 86 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0118', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 2, 2, 129000, 168000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0119', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 8500, 11500, 'AED', 5,
     CURRENT_DATE - INTERVAL 31 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0120', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 1, 3, 218000, 303000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 63 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thameside Health Data'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0121', '.NET Developer',
     'Develop and modernise .NET applications.',
     1, 2, 3, 49000, 64000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 14 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0122', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 2, 2, 135000, 183000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 62 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0123', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 1, 3, 16500, 21000, 'AED', 5,
     CURRENT_DATE - INTERVAL 49 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0124', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 39000, 54000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 78 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0125', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 17000, 23500, 'AED', 5,
     CURRENT_DATE - INTERVAL 79 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0126', 'Frontend Developer',
     'Build responsive interfaces in React.',
     3, 1, 2, 132000, 165000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 20 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0127', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 2, 4, 26000, 32500, 'AED', 5,
     CURRENT_DATE - INTERVAL 27 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Faisal Mosque Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0128', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 2, 4, 376000, 500000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 47 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0129', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 3, 3, 215000, 293000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 35 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Greenwich Capital Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0130', 'Data Engineer',
     'Own batch pipelines into the data warehouse.',
     1, 1, 3, 53000, 65000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 17 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0131', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 1, 3, 241000, 299000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 51 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0132', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 1, 3, 258000, 360000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 12 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0133', 'Full Stack Developer',
     'Ship features end to end.',
     1, 2, 3, 258000, 371000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 8 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0134', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 16500, 23500, 'AED', 5,
     CURRENT_DATE - INTERVAL 50 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Lakeshore Data Labs'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0135', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 3, 1, 36000, 45000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 20 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0136', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 3, 3, 15000, 21000, 'AED', 5,
     CURRENT_DATE - INTERVAL 39 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0137', 'Java Developer',
     'Maintain Java services and their MySQL databases.',
     1, 1, 3, 257000, 329000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 50 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0138', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 1, 1, 49000, 61000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 50 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0139', 'Full Stack Developer',
     'Ship features end to end.',
     1, 1, 3, 258000, 324000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 17 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0140', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 2, 1, 48000, 65000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 40 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Potohar Learning'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0141', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 42000, 60000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 68 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0142', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 128000, 159000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 60 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0143', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 9500, 13000, 'AED', 5,
     CURRENT_DATE - INTERVAL 65 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0144', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 1, 3, 273000, 337000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 65 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0145', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     3, 3, 4, 346000, 463000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 87 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0146', 'Database Administrator',
     'Backups, replication and query tuning.',
     3, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 49 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0147', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 3, 4, 72000, 99000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 48 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Saltoro Software'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0148', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 3, 3, 257000, 355000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 42 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Neelum EdTech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0149', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 2, 1, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 77 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0150', 'Frontend Developer',
     'Build responsive interfaces in React.',
     3, 1, 2, 34000, 48000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 78 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0151', '.NET Developer',
     'Develop and modernise .NET applications.',
     3, 2, 3, 76000, 96000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 1 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Thar Energy Analytics'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0152', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 1, 2, 156000, 218000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 36 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Greenwich Capital Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0153', 'Full Stack Developer',
     'Ship features end to end.',
     1, 1, 3, 52000, 70000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 51 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0154', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 124000, 173000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 80 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Lakeshore Data Labs'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0155', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 1, 2, 158000, 210000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 56 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0156', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     3, 1, 2, 157000, 209000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 57 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Lakeshore Data Labs'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0157', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 1, 2, 58000, 70000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 15 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0158', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 1, 1, 4500, 6000, 'AED', 5,
     CURRENT_DATE - INTERVAL 40 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0159', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 1, 2, 124000, 175000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 22 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0160', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 2, 4, 26000, 32000, 'AED', 5,
     CURRENT_DATE - INTERVAL 65 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0161', 'Data Engineer',
     'Own batch pipelines into the data warehouse.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 2 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Greenwich Capital Systems'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0162', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 1, 1, 27000, 33000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 41 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0163', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 3, 3, 242000, 340000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 15 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0164', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 3, 2, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 54 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0165', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 1, 3, 213000, 284000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 60 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Camden Code Works'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0166', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 2, 3, 250000, 361000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 38 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Hunza Health Tech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0167', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     3, 2, 3, 221000, 270000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 24 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0168', 'Full Stack Developer',
     'Ship features end to end.',
     1, 2, 3, 237000, 329000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 33 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0169', 'Mobile Backend Developer',
     'APIs for our Android and iOS apps.',
     1, 1, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 79 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0170', 'Data Analytics Intern',
     'Summer internship in the analytics team.',
     5, 2, 1, 47000, 60000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 70 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0171', 'Junior Python Developer',
     'Build and test backend features in Python.',
     1, 2, 2, 125000, 172000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 41 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0172', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 1, 2, 158000, 225000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0173', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 2, 4, 24000, 30000, 'AED', 5,
     CURRENT_DATE - INTERVAL 28 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Saltoro Software'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0174', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 1, 2, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 11 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Saltoro Software'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0175', 'QA Engineer',
     'Test plans, automation and release checks.',
     1, 1, 2, 136000, 196000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 86 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Crescent Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0176', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 2, 2, 127000, 172000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 13 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Ravi Software House'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0177', 'Junior Data Scientist',
     'Forecasting and experimentation.',
     1, 3, 2, 156000, 203000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 46 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0178', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 2, 4, 438000, 549000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 6 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0179', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 2, 3, 16000, 22000, 'AED', 5,
     CURRENT_DATE - INTERVAL 15 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Maple Learning'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0180', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 2, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 25 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0181', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     1, 3, 3, 216000, 291000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 44 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Northern Lights Health'),
     (SELECT location_id FROM locations WHERE city = 'Toronto' AND country_code = 'CA' ORDER BY state_region = 'Ontario' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0182', 'Frontend Developer',
     'Build responsive interfaces in React.',
     1, 1, 2, 54000, 67000, 'CAD', 6,
     CURRENT_DATE - INTERVAL 39 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Hunza Health Tech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0183', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 3, 4, 356000, 467000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 10 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0184', 'Backend Engineer',
     'Design APIs and the data model behind them.',
     3, 2, 3, 15000, 20500, 'AED', 5,
     CURRENT_DATE - INTERVAL 81 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0185', 'Software Engineering Intern',
     'Three-month paid internship with a mentor.',
     5, 1, 1, 42000, 60000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 40 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Desert Rose Payments'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0186', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 3, 4, 21000, 27000, 'AED', 5,
     CURRENT_DATE - INTERVAL 5 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Hunza Health Tech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Rozee.pk'), 'DEMO-0187', 'Database Administrator',
     'Backups, replication and query tuning.',
     1, 2, 3, 265000, 358000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 14 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Margalla Health Records'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Glassdoor'), 'DEMO-0188', '.NET Developer',
     'Develop and modernise .NET applications.',
     1, 1, 3, 224000, 307000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 24 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Faisal Mosque Fintech'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0189', 'Java Developer',
     'Maintain Java services and their MySQL databases.',
     1, 2, 3, 258000, 331000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 55 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Lakeshore Data Labs'),
     (SELECT location_id FROM locations WHERE city = 'London' AND country_code = 'GB' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0190', 'Product Analyst',
     'Funnels, A/B tests and product metrics.',
     1, 1, 3, 54000, 65000, 'GBP', 6,
     CURRENT_DATE - INTERVAL 8 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Anarkali Commerce'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0191', 'DevOps Engineer',
     'Automate builds, deployments and monitoring.',
     1, 3, 3, NULL, NULL, NULL, NULL,
     CURRENT_DATE - INTERVAL 52 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Creek Harbour Consulting'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0192', 'Cloud Engineer',
     'Run production infrastructure on the cloud.',
     1, 1, 4, 21500, 29500, 'AED', 5,
     CURRENT_DATE - INTERVAL 19 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Neelum EdTech'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0193', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     3, 1, 4, 393000, 488000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 37 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0194', 'Machine Learning Engineer',
     'Train and deploy models to production.',
     1, 2, 4, 409000, 553000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 49 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Swat Valley Bank'),
     (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK' ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0195', 'Database Administrator',
     'Backups, replication and query tuning.',
     3, 1, 3, 205000, 261000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 89 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0196', 'BI Developer',
     'Build the reporting layer and its dashboards.',
     1, 2, 3, 263000, 371000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 65 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Kirthar Telecom'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0197', 'Data Analyst',
     'Answer business questions with SQL and dashboards.',
     1, 3, 2, 159000, 191000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 55 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Clifton Cloud Services'),
     (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK' ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0198', 'Frontend Developer',
     'Build responsive interfaces in React.',
     1, 3, 2, 148000, 202000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 14 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Palm Jumeirah Retail Tech'),
     (SELECT location_id FROM locations WHERE city = 'Dubai' AND country_code = 'AE' ORDER BY state_region = '' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'Indeed'), 'DEMO-0199', 'Full Stack Developer',
     'Ship features end to end.',
     1, 3, 3, 15500, 22000, 'AED', 5,
     CURRENT_DATE - INTERVAL 83 DAY, CURRENT_DATE + INTERVAL 30 DAY),
    ((SELECT company_id FROM companies WHERE name = 'Shalimar Digital'),
     (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK' ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1),
     (SELECT platform_id FROM platforms WHERE name = 'LinkedIn'), 'DEMO-0200', 'Senior Data Analyst',
     'Lead analysis for the product and finance teams.',
     1, 2, 4, 433000, 625000, 'PKR', 5,
     CURRENT_DATE - INTERVAL 89 DAY, CURRENT_DATE + INTERVAL 30 DAY)
AS new_row
ON DUPLICATE KEY UPDATE
    company_id = new_row.company_id, location_id = new_row.location_id, title = new_row.title,
    description = new_row.description, employment_type_id = new_row.employment_type_id,
    work_mode_id = new_row.work_mode_id, experience_level_id = new_row.experience_level_id,
    salary_min = new_row.salary_min, salary_max = new_row.salary_max,
    currency_code = new_row.currency_code, pay_period_id = new_row.pay_period_id,
    posted_date = new_row.posted_date, expiry_date = new_row.expiry_date, closed_at = NULL;

-- Required and optional skills of the curated postings.
INSERT INTO job_skills (job_id, skill_id, is_required)
SELECT * FROM (
SELECT jp.job_id, s.skill_id, v.is_required
  FROM (VALUES
        ROW('DEMO-0001', 'Python', TRUE),
        ROW('DEMO-0001', 'SQL', TRUE),
        ROW('DEMO-0001', 'Git', TRUE),
        ROW('DEMO-0001', 'Django', FALSE),
        ROW('DEMO-0001', 'Docker', FALSE),
        ROW('DEMO-0002', 'SQL', TRUE),
        ROW('DEMO-0002', 'MySQL', TRUE),
        ROW('DEMO-0002', 'Banking Domain', FALSE),
        ROW('DEMO-0002', 'Python', FALSE),
        ROW('DEMO-0003', 'Java', TRUE),
        ROW('DEMO-0003', 'Spring Boot', TRUE),
        ROW('DEMO-0003', 'SQL', TRUE),
        ROW('DEMO-0003', 'Docker', FALSE),
        ROW('DEMO-0003', 'Kubernetes', FALSE),
        ROW('DEMO-0003', 'AWS', FALSE),
        ROW('DEMO-0004', 'SQL', TRUE),
        ROW('DEMO-0004', 'Excel', TRUE),
        ROW('DEMO-0004', 'Power BI', TRUE),
        ROW('DEMO-0004', 'Python', FALSE),
        ROW('DEMO-0004', 'Statistics', FALSE),
        ROW('DEMO-0005', 'JavaScript', TRUE),
        ROW('DEMO-0005', 'SQL', TRUE),
        ROW('DEMO-0005', 'React', FALSE),
        ROW('DEMO-0005', 'Node.js', FALSE),
        ROW('DEMO-0006', 'Go', TRUE),
        ROW('DEMO-0006', 'PostgreSQL', TRUE),
        ROW('DEMO-0006', 'Docker', TRUE),
        ROW('DEMO-0006', 'Kubernetes', FALSE),
        ROW('DEMO-0006', 'Redis', FALSE),
        ROW('DEMO-0007', 'Python', TRUE),
        ROW('DEMO-0007', 'SQL', TRUE),
        ROW('DEMO-0007', 'AWS', FALSE),
        ROW('DEMO-0007', 'Pandas', FALSE),
        ROW('DEMO-0008', 'SQL', TRUE),
        ROW('DEMO-0008', 'Power BI', TRUE),
        ROW('DEMO-0008', 'Tableau', FALSE),
        ROW('DEMO-0008', 'Excel', FALSE),
        ROW('DEMO-0009', 'Linux', TRUE),
        ROW('DEMO-0009', 'Communication', TRUE),
        ROW('DEMO-0010', 'C#', TRUE),
        ROW('DEMO-0010', '.NET', TRUE),
        ROW('DEMO-0010', 'SQL', TRUE),
        ROW('DEMO-0010', 'Azure', FALSE),
        ROW('DEMO-0011', 'Python', TRUE),
        ROW('DEMO-0011', 'Machine Learning', TRUE),
        ROW('DEMO-0011', 'SQL', TRUE),
        ROW('DEMO-0011', 'Docker', FALSE),
        ROW('DEMO-0011', 'AWS', FALSE),
        ROW('DEMO-0012', 'Linux', TRUE),
        ROW('DEMO-0012', 'Docker', TRUE),
        ROW('DEMO-0012', 'CI/CD', TRUE),
        ROW('DEMO-0012', 'Kubernetes', FALSE),
        ROW('DEMO-0012', 'AWS', FALSE),
        ROW('DEMO-0013', 'TypeScript', TRUE),
        ROW('DEMO-0013', 'React', TRUE),
        ROW('DEMO-0013', 'Node.js', FALSE),
        ROW('DEMO-0013', 'PostgreSQL', FALSE),
        ROW('DEMO-0014', 'Python', TRUE),
        ROW('DEMO-0014', 'SQL', TRUE),
        ROW('DEMO-0014', 'Pandas', TRUE),
        ROW('DEMO-0014', 'AWS', FALSE),
        ROW('DEMO-0014', 'Docker', FALSE),
        ROW('DEMO-0015', 'SQL', TRUE),
        ROW('DEMO-0015', 'Excel', TRUE),
        ROW('DEMO-0015', 'Power BI', FALSE),
        ROW('DEMO-0015', 'Banking Domain', FALSE),
        ROW('DEMO-0016', 'JavaScript', TRUE),
        ROW('DEMO-0016', 'React', TRUE),
        ROW('DEMO-0016', 'Node.js', TRUE),
        ROW('DEMO-0016', 'MongoDB', FALSE),
        ROW('DEMO-0016', 'Docker', FALSE),
        ROW('DEMO-0017', 'Python', TRUE),
        ROW('DEMO-0017', 'Flask', TRUE),
        ROW('DEMO-0017', 'SQL', TRUE),
        ROW('DEMO-0017', 'Docker', FALSE),
        ROW('DEMO-0017', 'Redis', FALSE),
        ROW('DEMO-0018', 'SQL', TRUE),
        ROW('DEMO-0018', 'Statistics', TRUE),
        ROW('DEMO-0018', 'Python', FALSE),
        ROW('DEMO-0018', 'Tableau', FALSE),
        ROW('DEMO-0019', 'Linux', TRUE),
        ROW('DEMO-0019', 'AWS', TRUE),
        ROW('DEMO-0019', 'Azure', FALSE),
        ROW('DEMO-0019', 'Docker', FALSE),
        ROW('DEMO-0020', 'Python', TRUE),
        ROW('DEMO-0020', 'Statistics', TRUE),
        ROW('DEMO-0020', 'SQL', TRUE),
        ROW('DEMO-0020', 'Machine Learning', FALSE),
        ROW('DEMO-0020', 'Pandas', FALSE),
        ROW('DEMO-0021', 'Java', TRUE),
        ROW('DEMO-0021', 'SQL', TRUE),
        ROW('DEMO-0021', 'Docker', TRUE),
        ROW('DEMO-0021', 'Kubernetes', FALSE),
        ROW('DEMO-0022', 'MySQL', TRUE),
        ROW('DEMO-0022', 'Linux', TRUE),
        ROW('DEMO-0022', 'SQL', TRUE),
        ROW('DEMO-0022', 'PostgreSQL', FALSE),
        ROW('DEMO-0022', 'AWS', FALSE),
        ROW('DEMO-0023', 'JavaScript', TRUE),
        ROW('DEMO-0023', 'React', TRUE),
        ROW('DEMO-0023', 'TypeScript', FALSE),
        ROW('DEMO-0023', 'Figma', FALSE),
        ROW('DEMO-0024', 'SQL', TRUE),
        ROW('DEMO-0024', 'Python', TRUE),
        ROW('DEMO-0024', 'Tableau', FALSE),
        ROW('DEMO-0024', 'Statistics', FALSE),
        ROW('DEMO-0025', 'Java', TRUE),
        ROW('DEMO-0025', 'SQL', TRUE),
        ROW('DEMO-0025', 'Linux', FALSE),
        ROW('DEMO-0026', 'Python', TRUE),
        ROW('DEMO-0026', 'Django', TRUE),
        ROW('DEMO-0026', 'PostgreSQL', TRUE),
        ROW('DEMO-0026', 'Docker', FALSE),
        ROW('DEMO-0026', 'REST APIs', FALSE),
        ROW('DEMO-0027', 'SQL', TRUE),
        ROW('DEMO-0027', 'MySQL', TRUE),
        ROW('DEMO-0027', 'Power BI', FALSE),
        ROW('DEMO-0028', 'Excel', TRUE),
        ROW('DEMO-0028', 'SQL', TRUE),
        ROW('DEMO-0028', 'Python', FALSE),
        ROW('DEMO-0029', 'Java', TRUE),
        ROW('DEMO-0029', 'SQL', TRUE),
        ROW('DEMO-0029', 'Spring Boot', FALSE),
        ROW('DEMO-0029', 'Git', FALSE),
        ROW('DEMO-0030', 'Communication', TRUE),
        ROW('DEMO-0030', 'SQL', TRUE),
        ROW('DEMO-0030', 'Jira', FALSE),
        ROW('DEMO-0030', 'Agile', FALSE),
        ROW('DEMO-0031', 'MySQL', TRUE),
        ROW('DEMO-0031', 'Linux', TRUE),
        ROW('DEMO-0031', 'SQL', TRUE),
        ROW('DEMO-0031', 'AWS', FALSE),
        ROW('DEMO-0031', 'PostgreSQL', FALSE),
        ROW('DEMO-0032', 'Python', TRUE),
        ROW('DEMO-0032', 'SQL', TRUE),
        ROW('DEMO-0032', 'Django', FALSE),
        ROW('DEMO-0033', 'C#', TRUE),
        ROW('DEMO-0033', '.NET', TRUE),
        ROW('DEMO-0033', 'SQL', TRUE),
        ROW('DEMO-0033', 'Git', FALSE),
        ROW('DEMO-0034', 'Linux', TRUE),
        ROW('DEMO-0034', 'Docker', TRUE),
        ROW('DEMO-0034', 'CI/CD', TRUE),
        ROW('DEMO-0034', 'AWS', FALSE),
        ROW('DEMO-0034', 'Kubernetes', FALSE),
        ROW('DEMO-0035', 'Java', TRUE),
        ROW('DEMO-0035', 'Spring Boot', TRUE),
        ROW('DEMO-0035', 'SQL', TRUE),
        ROW('DEMO-0035', 'Git', FALSE),
        ROW('DEMO-0036', 'MySQL', TRUE),
        ROW('DEMO-0036', 'Linux', TRUE),
        ROW('DEMO-0036', 'SQL', TRUE),
        ROW('DEMO-0036', 'AWS', FALSE),
        ROW('DEMO-0036', 'PostgreSQL', FALSE),
        ROW('DEMO-0037', 'Python', TRUE),
        ROW('DEMO-0037', 'SQL', TRUE),
        ROW('DEMO-0037', 'AWS', TRUE),
        ROW('DEMO-0037', 'Docker', FALSE),
        ROW('DEMO-0038', 'SQL', TRUE),
        ROW('DEMO-0038', 'Communication', TRUE),
        ROW('DEMO-0038', 'Jira', FALSE),
        ROW('DEMO-0038', 'Agile', FALSE),
        ROW('DEMO-0039', 'C#', TRUE),
        ROW('DEMO-0039', '.NET', TRUE),
        ROW('DEMO-0039', 'SQL', TRUE),
        ROW('DEMO-0039', 'Azure', FALSE),
        ROW('DEMO-0039', 'Git', FALSE),
        ROW('DEMO-0040', 'SQL', TRUE),
        ROW('DEMO-0040', 'Communication', TRUE),
        ROW('DEMO-0040', 'Jira', FALSE),
        ROW('DEMO-0041', 'AWS', TRUE),
        ROW('DEMO-0041', 'Linux', TRUE),
        ROW('DEMO-0041', 'Docker', TRUE),
        ROW('DEMO-0041', 'Azure', FALSE),
        ROW('DEMO-0042', 'JavaScript', TRUE),
        ROW('DEMO-0042', 'React', TRUE),
        ROW('DEMO-0042', 'Figma', FALSE),
        ROW('DEMO-0042', 'TypeScript', FALSE),
        ROW('DEMO-0043', 'Linux', TRUE),
        ROW('DEMO-0043', 'Docker', TRUE),
        ROW('DEMO-0043', 'CI/CD', TRUE),
        ROW('DEMO-0043', 'AWS', FALSE),
        ROW('DEMO-0044', 'Python', TRUE),
        ROW('DEMO-0044', 'SQL', TRUE),
        ROW('DEMO-0044', 'Git', FALSE),
        ROW('DEMO-0045', 'Linux', TRUE),
        ROW('DEMO-0045', 'Docker', TRUE),
        ROW('DEMO-0045', 'CI/CD', TRUE),
        ROW('DEMO-0045', 'AWS', FALSE),
        ROW('DEMO-0045', 'Kubernetes', FALSE),
        ROW('DEMO-0046', 'Python', TRUE),
        ROW('DEMO-0046', 'Statistics', TRUE),
        ROW('DEMO-0046', 'SQL', FALSE),
        ROW('DEMO-0046', 'Machine Learning', FALSE),
        ROW('DEMO-0047', 'SQL', TRUE),
        ROW('DEMO-0047', 'Excel', TRUE),
        ROW('DEMO-0047', 'Power BI', FALSE),
        ROW('DEMO-0048', 'Python', TRUE),
        ROW('DEMO-0048', 'Statistics', TRUE),
        ROW('DEMO-0048', 'Machine Learning', FALSE),
        ROW('DEMO-0048', 'SQL', FALSE),
        ROW('DEMO-0049', 'Linux', TRUE),
        ROW('DEMO-0049', 'Docker', TRUE),
        ROW('DEMO-0049', 'CI/CD', TRUE),
        ROW('DEMO-0049', 'AWS', FALSE),
        ROW('DEMO-0049', 'Kubernetes', FALSE),
        ROW('DEMO-0050', 'MySQL', TRUE),
        ROW('DEMO-0050', 'Linux', TRUE),
        ROW('DEMO-0050', 'SQL', TRUE),
        ROW('DEMO-0050', 'PostgreSQL', FALSE),
        ROW('DEMO-0051', 'C#', TRUE),
        ROW('DEMO-0051', '.NET', TRUE),
        ROW('DEMO-0051', 'SQL', TRUE),
        ROW('DEMO-0051', 'Azure', FALSE),
        ROW('DEMO-0052', 'Python', TRUE),
        ROW('DEMO-0052', 'PostgreSQL', TRUE),
        ROW('DEMO-0052', 'REST APIs', TRUE),
        ROW('DEMO-0052', 'Redis', FALSE),
        ROW('DEMO-0052', 'Docker', FALSE),
        ROW('DEMO-0053', 'MySQL', TRUE),
        ROW('DEMO-0053', 'Linux', TRUE),
        ROW('DEMO-0053', 'SQL', TRUE),
        ROW('DEMO-0053', 'AWS', FALSE),
        ROW('DEMO-0054', 'Go', TRUE),
        ROW('DEMO-0054', 'PostgreSQL', TRUE),
        ROW('DEMO-0054', 'Docker', FALSE),
        ROW('DEMO-0054', 'Redis', FALSE),
        ROW('DEMO-0055', 'Python', TRUE),
        ROW('DEMO-0055', 'PostgreSQL', TRUE),
        ROW('DEMO-0055', 'REST APIs', TRUE),
        ROW('DEMO-0055', 'Docker', FALSE),
        ROW('DEMO-0056', 'Python', TRUE),
        ROW('DEMO-0056', 'Statistics', TRUE),
        ROW('DEMO-0056', 'Machine Learning', FALSE),
        ROW('DEMO-0057', 'SQL', TRUE),
        ROW('DEMO-0057', 'Statistics', TRUE),
        ROW('DEMO-0057', 'Tableau', FALSE),
        ROW('DEMO-0058', 'Python', TRUE),
        ROW('DEMO-0058', 'SQL', TRUE),
        ROW('DEMO-0058', 'Git', FALSE),
        ROW('DEMO-0058', 'Django', FALSE),
        ROW('DEMO-0059', 'Git', TRUE),
        ROW('DEMO-0059', 'Problem Solving', TRUE),
        ROW('DEMO-0059', 'Python', FALSE),
        ROW('DEMO-0060', 'Python', TRUE),
        ROW('DEMO-0060', 'SQL', TRUE),
        ROW('DEMO-0060', 'Django', FALSE),
        ROW('DEMO-0061', 'Python', TRUE),
        ROW('DEMO-0061', 'Machine Learning', TRUE),
        ROW('DEMO-0061', 'SQL', TRUE),
        ROW('DEMO-0061', 'Docker', FALSE),
        ROW('DEMO-0061', 'Pandas', FALSE),
        ROW('DEMO-0062', 'Go', TRUE),
        ROW('DEMO-0062', 'PostgreSQL', TRUE),
        ROW('DEMO-0062', 'Redis', FALSE),
        ROW('DEMO-0062', 'Docker', FALSE),
        ROW('DEMO-0063', 'SQL', TRUE),
        ROW('DEMO-0063', 'Excel', TRUE),
        ROW('DEMO-0063', 'Python', FALSE),
        ROW('DEMO-0064', 'Git', TRUE),
        ROW('DEMO-0064', 'Problem Solving', TRUE),
        ROW('DEMO-0064', 'Python', FALSE),
        ROW('DEMO-0065', 'Go', TRUE),
        ROW('DEMO-0065', 'PostgreSQL', TRUE),
        ROW('DEMO-0065', 'Redis', FALSE),
        ROW('DEMO-0066', 'SQL', TRUE),
        ROW('DEMO-0066', 'Python', TRUE),
        ROW('DEMO-0066', 'Statistics', TRUE),
        ROW('DEMO-0066', 'Tableau', FALSE),
        ROW('DEMO-0066', 'Power BI', FALSE),
        ROW('DEMO-0067', 'AWS', TRUE),
        ROW('DEMO-0067', 'Linux', TRUE),
        ROW('DEMO-0067', 'Docker', TRUE),
        ROW('DEMO-0067', 'Azure', FALSE),
        ROW('DEMO-0067', 'Kubernetes', FALSE),
        ROW('DEMO-0068', 'JavaScript', TRUE),
        ROW('DEMO-0068', 'React', TRUE),
        ROW('DEMO-0068', 'Figma', FALSE),
        ROW('DEMO-0068', 'TypeScript', FALSE),
        ROW('DEMO-0069', 'SQL', TRUE),
        ROW('DEMO-0069', 'Communication', TRUE),
        ROW('DEMO-0069', 'Agile', FALSE),
        ROW('DEMO-0070', 'AWS', TRUE),
        ROW('DEMO-0070', 'Linux', TRUE),
        ROW('DEMO-0070', 'Docker', TRUE),
        ROW('DEMO-0070', 'Kubernetes', FALSE),
        ROW('DEMO-0070', 'Azure', FALSE),
        ROW('DEMO-0071', 'Excel', TRUE),
        ROW('DEMO-0071', 'SQL', TRUE),
        ROW('DEMO-0071', 'Power BI', FALSE),
        ROW('DEMO-0072', 'Python', TRUE),
        ROW('DEMO-0072', 'SQL', TRUE),
        ROW('DEMO-0072', 'AWS', TRUE),
        ROW('DEMO-0072', 'Docker', FALSE),
        ROW('DEMO-0072', 'Pandas', FALSE),
        ROW('DEMO-0073', 'MySQL', TRUE),
        ROW('DEMO-0073', 'Linux', TRUE),
        ROW('DEMO-0073', 'SQL', TRUE),
        ROW('DEMO-0073', 'PostgreSQL', FALSE),
        ROW('DEMO-0074', 'Excel', TRUE),
        ROW('DEMO-0074', 'SQL', TRUE),
        ROW('DEMO-0074', 'Python', FALSE),
        ROW('DEMO-0075', 'Python', TRUE),
        ROW('DEMO-0075', 'Machine Learning', TRUE),
        ROW('DEMO-0075', 'SQL', TRUE),
        ROW('DEMO-0075', 'Pandas', FALSE),
        ROW('DEMO-0076', 'Python', TRUE),
        ROW('DEMO-0076', 'Machine Learning', TRUE),
        ROW('DEMO-0076', 'SQL', TRUE),
        ROW('DEMO-0076', 'Pandas', FALSE),
        ROW('DEMO-0077', 'SQL', TRUE),
        ROW('DEMO-0077', 'Communication', TRUE),
        ROW('DEMO-0077', 'Agile', FALSE),
        ROW('DEMO-0078', 'MySQL', TRUE),
        ROW('DEMO-0078', 'Linux', TRUE),
        ROW('DEMO-0078', 'SQL', TRUE),
        ROW('DEMO-0078', 'AWS', FALSE),
        ROW('DEMO-0079', 'Python', TRUE),
        ROW('DEMO-0079', 'Statistics', TRUE),
        ROW('DEMO-0079', 'SQL', FALSE),
        ROW('DEMO-0080', 'SQL', TRUE),
        ROW('DEMO-0080', 'Python', TRUE),
        ROW('DEMO-0080', 'Statistics', TRUE),
        ROW('DEMO-0080', 'Power BI', FALSE),
        ROW('DEMO-0080', 'Tableau', FALSE),
        ROW('DEMO-0081', 'Python', TRUE),
        ROW('DEMO-0081', 'SQL', TRUE),
        ROW('DEMO-0081', 'Git', FALSE),
        ROW('DEMO-0081', 'Django', FALSE),
        ROW('DEMO-0082', 'SQL', TRUE),
        ROW('DEMO-0082', 'Statistics', TRUE),
        ROW('DEMO-0082', 'Python', FALSE),
        ROW('DEMO-0082', 'Tableau', FALSE),
        ROW('DEMO-0083', 'MySQL', TRUE),
        ROW('DEMO-0083', 'Linux', TRUE),
        ROW('DEMO-0083', 'SQL', TRUE),
        ROW('DEMO-0083', 'AWS', FALSE),
        ROW('DEMO-0083', 'PostgreSQL', FALSE),
        ROW('DEMO-0084', 'Git', TRUE),
        ROW('DEMO-0084', 'Problem Solving', TRUE),
        ROW('DEMO-0084', 'Java', FALSE),
        ROW('DEMO-0085', 'Python', TRUE),
        ROW('DEMO-0085', 'SQL', TRUE),
        ROW('DEMO-0085', 'Django', FALSE),
        ROW('DEMO-0085', 'Git', FALSE),
        ROW('DEMO-0086', 'Python', TRUE),
        ROW('DEMO-0086', 'Machine Learning', TRUE),
        ROW('DEMO-0086', 'SQL', TRUE),
        ROW('DEMO-0086', 'Docker', FALSE),
        ROW('DEMO-0086', 'Pandas', FALSE),
        ROW('DEMO-0087', 'Go', TRUE),
        ROW('DEMO-0087', 'PostgreSQL', TRUE),
        ROW('DEMO-0087', 'Docker', FALSE),
        ROW('DEMO-0087', 'Redis', FALSE),
        ROW('DEMO-0088', 'JavaScript', TRUE),
        ROW('DEMO-0088', 'Node.js', TRUE),
        ROW('DEMO-0088', 'React', TRUE),
        ROW('DEMO-0088', 'Docker', FALSE),
        ROW('DEMO-0089', 'Excel', TRUE),
        ROW('DEMO-0089', 'SQL', TRUE),
        ROW('DEMO-0089', 'Python', FALSE),
        ROW('DEMO-0090', 'SQL', TRUE),
        ROW('DEMO-0090', 'Power BI', TRUE),
        ROW('DEMO-0090', 'Excel', FALSE),
        ROW('DEMO-0090', 'Tableau', FALSE),
        ROW('DEMO-0091', 'Java', TRUE),
        ROW('DEMO-0091', 'Spring Boot', TRUE),
        ROW('DEMO-0091', 'SQL', TRUE),
        ROW('DEMO-0091', 'Docker', FALSE),
        ROW('DEMO-0091', 'Git', FALSE),
        ROW('DEMO-0092', 'Linux', TRUE),
        ROW('DEMO-0092', 'Docker', TRUE),
        ROW('DEMO-0092', 'CI/CD', TRUE),
        ROW('DEMO-0092', 'Kubernetes', FALSE),
        ROW('DEMO-0093', 'JavaScript', TRUE),
        ROW('DEMO-0093', 'Node.js', TRUE),
        ROW('DEMO-0093', 'React', TRUE),
        ROW('DEMO-0093', 'MongoDB', FALSE),
        ROW('DEMO-0094', 'JavaScript', TRUE),
        ROW('DEMO-0094', 'Node.js', TRUE),
        ROW('DEMO-0094', 'React', TRUE),
        ROW('DEMO-0094', 'MongoDB', FALSE),
        ROW('DEMO-0095', 'JavaScript', TRUE),
        ROW('DEMO-0095', 'React', TRUE),
        ROW('DEMO-0095', 'Figma', FALSE),
        ROW('DEMO-0096', 'Java', TRUE),
        ROW('DEMO-0096', 'Spring Boot', TRUE),
        ROW('DEMO-0096', 'SQL', TRUE),
        ROW('DEMO-0096', 'Docker', FALSE),
        ROW('DEMO-0096', 'Git', FALSE),
        ROW('DEMO-0097', 'Python', TRUE),
        ROW('DEMO-0097', 'PostgreSQL', TRUE),
        ROW('DEMO-0097', 'REST APIs', TRUE),
        ROW('DEMO-0097', 'Redis', FALSE),
        ROW('DEMO-0098', 'AWS', TRUE),
        ROW('DEMO-0098', 'Linux', TRUE),
        ROW('DEMO-0098', 'Docker', TRUE),
        ROW('DEMO-0098', 'Kubernetes', FALSE),
        ROW('DEMO-0098', 'Azure', FALSE),
        ROW('DEMO-0099', 'SQL', TRUE),
        ROW('DEMO-0099', 'Statistics', TRUE),
        ROW('DEMO-0099', 'Tableau', FALSE),
        ROW('DEMO-0100', 'SQL', TRUE),
        ROW('DEMO-0100', 'Excel', TRUE),
        ROW('DEMO-0100', 'Power BI', FALSE),
        ROW('DEMO-0100', 'Python', FALSE),
        ROW('DEMO-0101', 'Go', TRUE),
        ROW('DEMO-0101', 'PostgreSQL', TRUE),
        ROW('DEMO-0101', 'Docker', FALSE),
        ROW('DEMO-0102', 'Excel', TRUE),
        ROW('DEMO-0102', 'SQL', TRUE),
        ROW('DEMO-0102', 'Python', FALSE),
        ROW('DEMO-0103', 'Python', TRUE),
        ROW('DEMO-0103', 'Statistics', TRUE),
        ROW('DEMO-0103', 'SQL', FALSE),
        ROW('DEMO-0103', 'Machine Learning', FALSE),
        ROW('DEMO-0104', 'Python', TRUE),
        ROW('DEMO-0104', 'Statistics', TRUE),
        ROW('DEMO-0104', 'SQL', FALSE),
        ROW('DEMO-0105', 'Python', TRUE),
        ROW('DEMO-0105', 'PostgreSQL', TRUE),
        ROW('DEMO-0105', 'REST APIs', TRUE),
        ROW('DEMO-0105', 'Redis', FALSE),
        ROW('DEMO-0106', 'Python', TRUE),
        ROW('DEMO-0106', 'PostgreSQL', TRUE),
        ROW('DEMO-0106', 'REST APIs', TRUE),
        ROW('DEMO-0106', 'Redis', FALSE),
        ROW('DEMO-0107', 'Python', TRUE),
        ROW('DEMO-0107', 'Statistics', TRUE),
        ROW('DEMO-0107', 'SQL', FALSE),
        ROW('DEMO-0108', 'SQL', TRUE),
        ROW('DEMO-0108', 'Communication', TRUE),
        ROW('DEMO-0108', 'Agile', FALSE),
        ROW('DEMO-0109', 'Go', TRUE),
        ROW('DEMO-0109', 'PostgreSQL', TRUE),
        ROW('DEMO-0109', 'Docker', FALSE),
        ROW('DEMO-0110', 'JavaScript', TRUE),
        ROW('DEMO-0110', 'Node.js', TRUE),
        ROW('DEMO-0110', 'React', TRUE),
        ROW('DEMO-0110', 'Docker', FALSE),
        ROW('DEMO-0111', 'Git', TRUE),
        ROW('DEMO-0111', 'Problem Solving', TRUE),
        ROW('DEMO-0111', 'Python', FALSE),
        ROW('DEMO-0111', 'Java', FALSE),
        ROW('DEMO-0112', 'AWS', TRUE),
        ROW('DEMO-0112', 'Linux', TRUE),
        ROW('DEMO-0112', 'Docker', TRUE),
        ROW('DEMO-0112', 'Azure', FALSE),
        ROW('DEMO-0112', 'Kubernetes', FALSE),
        ROW('DEMO-0113', 'SQL', TRUE),
        ROW('DEMO-0113', 'Statistics', TRUE),
        ROW('DEMO-0113', 'Python', FALSE),
        ROW('DEMO-0114', 'SQL', TRUE),
        ROW('DEMO-0114', 'Excel', TRUE),
        ROW('DEMO-0114', 'Power BI', FALSE),
        ROW('DEMO-0115', 'Python', TRUE),
        ROW('DEMO-0115', 'Statistics', TRUE),
        ROW('DEMO-0115', 'SQL', FALSE),
        ROW('DEMO-0116', 'SQL', TRUE),
        ROW('DEMO-0116', 'Power BI', TRUE),
        ROW('DEMO-0116', 'Tableau', FALSE),
        ROW('DEMO-0116', 'Excel', FALSE),
        ROW('DEMO-0117', 'Go', TRUE),
        ROW('DEMO-0117', 'PostgreSQL', TRUE),
        ROW('DEMO-0117', 'Docker', FALSE),
        ROW('DEMO-0118', 'Python', TRUE),
        ROW('DEMO-0118', 'SQL', TRUE),
        ROW('DEMO-0118', 'Django', FALSE),
        ROW('DEMO-0118', 'Git', FALSE),
        ROW('DEMO-0119', 'SQL', TRUE),
        ROW('DEMO-0119', 'Excel', TRUE),
        ROW('DEMO-0119', 'Power BI', FALSE),
        ROW('DEMO-0120', 'SQL', TRUE),
        ROW('DEMO-0120', 'Power BI', TRUE),
        ROW('DEMO-0120', 'Excel', FALSE),
        ROW('DEMO-0120', 'Tableau', FALSE),
        ROW('DEMO-0121', 'C#', TRUE),
        ROW('DEMO-0121', '.NET', TRUE),
        ROW('DEMO-0121', 'SQL', TRUE),
        ROW('DEMO-0121', 'Git', FALSE),
        ROW('DEMO-0122', 'SQL', TRUE),
        ROW('DEMO-0122', 'Communication', TRUE),
        ROW('DEMO-0122', 'Jira', FALSE),
        ROW('DEMO-0122', 'Agile', FALSE),
        ROW('DEMO-0123', 'Linux', TRUE),
        ROW('DEMO-0123', 'Docker', TRUE),
        ROW('DEMO-0123', 'CI/CD', TRUE),
        ROW('DEMO-0123', 'AWS', FALSE),
        ROW('DEMO-0123', 'Kubernetes', FALSE),
        ROW('DEMO-0124', 'Git', TRUE),
        ROW('DEMO-0124', 'Problem Solving', TRUE),
        ROW('DEMO-0124', 'Java', FALSE),
        ROW('DEMO-0125', 'MySQL', TRUE),
        ROW('DEMO-0125', 'Linux', TRUE),
        ROW('DEMO-0125', 'SQL', TRUE),
        ROW('DEMO-0125', 'AWS', FALSE),
        ROW('DEMO-0125', 'PostgreSQL', FALSE),
        ROW('DEMO-0126', 'JavaScript', TRUE),
        ROW('DEMO-0126', 'React', TRUE),
        ROW('DEMO-0126', 'TypeScript', FALSE),
        ROW('DEMO-0126', 'Figma', FALSE),
        ROW('DEMO-0127', 'Python', TRUE),
        ROW('DEMO-0127', 'Machine Learning', TRUE),
        ROW('DEMO-0127', 'SQL', TRUE),
        ROW('DEMO-0127', 'Pandas', FALSE),
        ROW('DEMO-0127', 'Docker', FALSE),
        ROW('DEMO-0128', 'Python', TRUE),
        ROW('DEMO-0128', 'Machine Learning', TRUE),
        ROW('DEMO-0128', 'SQL', TRUE),
        ROW('DEMO-0128', 'Pandas', FALSE),
        ROW('DEMO-0128', 'Docker', FALSE),
        ROW('DEMO-0129', 'SQL', TRUE),
        ROW('DEMO-0129', 'Statistics', TRUE),
        ROW('DEMO-0129', 'Tableau', FALSE),
        ROW('DEMO-0130', 'Python', TRUE),
        ROW('DEMO-0130', 'SQL', TRUE),
        ROW('DEMO-0130', 'AWS', TRUE),
        ROW('DEMO-0130', 'Pandas', FALSE),
        ROW('DEMO-0131', 'SQL', TRUE),
        ROW('DEMO-0131', 'Power BI', TRUE),
        ROW('DEMO-0131', 'Excel', FALSE),
        ROW('DEMO-0132', 'Go', TRUE),
        ROW('DEMO-0132', 'PostgreSQL', TRUE),
        ROW('DEMO-0132', 'Docker', FALSE),
        ROW('DEMO-0133', 'JavaScript', TRUE),
        ROW('DEMO-0133', 'Node.js', TRUE),
        ROW('DEMO-0133', 'React', TRUE),
        ROW('DEMO-0133', 'MongoDB', FALSE),
        ROW('DEMO-0133', 'Docker', FALSE),
        ROW('DEMO-0134', 'MySQL', TRUE),
        ROW('DEMO-0134', 'Linux', TRUE),
        ROW('DEMO-0134', 'SQL', TRUE),
        ROW('DEMO-0134', 'AWS', FALSE),
        ROW('DEMO-0134', 'PostgreSQL', FALSE),
        ROW('DEMO-0135', 'Excel', TRUE),
        ROW('DEMO-0135', 'SQL', TRUE),
        ROW('DEMO-0135', 'Python', FALSE),
        ROW('DEMO-0135', 'Power BI', FALSE),
        ROW('DEMO-0136', 'MySQL', TRUE),
        ROW('DEMO-0136', 'Linux', TRUE),
        ROW('DEMO-0136', 'SQL', TRUE),
        ROW('DEMO-0136', 'PostgreSQL', FALSE),
        ROW('DEMO-0136', 'AWS', FALSE),
        ROW('DEMO-0137', 'Java', TRUE),
        ROW('DEMO-0137', 'Spring Boot', TRUE),
        ROW('DEMO-0137', 'SQL', TRUE),
        ROW('DEMO-0137', 'Git', FALSE),
        ROW('DEMO-0138', 'Excel', TRUE),
        ROW('DEMO-0138', 'SQL', TRUE),
        ROW('DEMO-0138', 'Python', FALSE),
        ROW('DEMO-0139', 'JavaScript', TRUE),
        ROW('DEMO-0139', 'Node.js', TRUE),
        ROW('DEMO-0139', 'React', TRUE),
        ROW('DEMO-0139', 'Docker', FALSE),
        ROW('DEMO-0139', 'MongoDB', FALSE),
        ROW('DEMO-0140', 'Excel', TRUE),
        ROW('DEMO-0140', 'SQL', TRUE),
        ROW('DEMO-0140', 'Python', FALSE),
        ROW('DEMO-0141', 'Git', TRUE),
        ROW('DEMO-0141', 'Problem Solving', TRUE),
        ROW('DEMO-0141', 'Java', FALSE),
        ROW('DEMO-0142', 'SQL', TRUE),
        ROW('DEMO-0142', 'Excel', TRUE),
        ROW('DEMO-0142', 'Python', FALSE),
        ROW('DEMO-0142', 'Power BI', FALSE),
        ROW('DEMO-0143', 'Python', TRUE),
        ROW('DEMO-0143', 'Statistics', TRUE),
        ROW('DEMO-0143', 'Machine Learning', FALSE),
        ROW('DEMO-0144', 'MySQL', TRUE),
        ROW('DEMO-0144', 'Linux', TRUE),
        ROW('DEMO-0144', 'SQL', TRUE),
        ROW('DEMO-0144', 'AWS', FALSE),
        ROW('DEMO-0144', 'PostgreSQL', FALSE),
        ROW('DEMO-0145', 'Python', TRUE),
        ROW('DEMO-0145', 'Machine Learning', TRUE),
        ROW('DEMO-0145', 'SQL', TRUE),
        ROW('DEMO-0145', 'Pandas', FALSE),
        ROW('DEMO-0146', 'MySQL', TRUE),
        ROW('DEMO-0146', 'Linux', TRUE),
        ROW('DEMO-0146', 'SQL', TRUE),
        ROW('DEMO-0146', 'PostgreSQL', FALSE),
        ROW('DEMO-0146', 'AWS', FALSE),
        ROW('DEMO-0147', 'Python', TRUE),
        ROW('DEMO-0147', 'Machine Learning', TRUE),
        ROW('DEMO-0147', 'SQL', TRUE),
        ROW('DEMO-0147', 'Pandas', FALSE),
        ROW('DEMO-0148', 'Go', TRUE),
        ROW('DEMO-0148', 'PostgreSQL', TRUE),
        ROW('DEMO-0148', 'Docker', FALSE),
        ROW('DEMO-0149', 'Excel', TRUE),
        ROW('DEMO-0149', 'SQL', TRUE),
        ROW('DEMO-0149', 'Python', FALSE),
        ROW('DEMO-0150', 'JavaScript', TRUE),
        ROW('DEMO-0150', 'React', TRUE),
        ROW('DEMO-0150', 'TypeScript', FALSE),
        ROW('DEMO-0150', 'Figma', FALSE),
        ROW('DEMO-0151', 'C#', TRUE),
        ROW('DEMO-0151', '.NET', TRUE),
        ROW('DEMO-0151', 'SQL', TRUE),
        ROW('DEMO-0151', 'Git', FALSE),
        ROW('DEMO-0152', 'Python', TRUE),
        ROW('DEMO-0152', 'SQL', TRUE),
        ROW('DEMO-0152', 'Django', FALSE),
        ROW('DEMO-0152', 'Git', FALSE),
        ROW('DEMO-0153', 'JavaScript', TRUE),
        ROW('DEMO-0153', 'Node.js', TRUE),
        ROW('DEMO-0153', 'React', TRUE),
        ROW('DEMO-0153', 'Docker', FALSE),
        ROW('DEMO-0153', 'MongoDB', FALSE),
        ROW('DEMO-0154', 'SQL', TRUE),
        ROW('DEMO-0154', 'Excel', TRUE),
        ROW('DEMO-0154', 'Python', FALSE),
        ROW('DEMO-0154', 'Power BI', FALSE),
        ROW('DEMO-0155', 'SQL', TRUE),
        ROW('DEMO-0155', 'Communication', TRUE),
        ROW('DEMO-0155', 'Jira', FALSE),
        ROW('DEMO-0156', 'SQL', TRUE),
        ROW('DEMO-0156', 'Excel', TRUE),
        ROW('DEMO-0156', 'Python', FALSE),
        ROW('DEMO-0157', 'Python', TRUE),
        ROW('DEMO-0157', 'SQL', TRUE),
        ROW('DEMO-0157', 'Git', FALSE),
        ROW('DEMO-0157', 'Django', FALSE),
        ROW('DEMO-0158', 'Excel', TRUE),
        ROW('DEMO-0158', 'SQL', TRUE),
        ROW('DEMO-0158', 'Power BI', FALSE),
        ROW('DEMO-0159', 'Python', TRUE),
        ROW('DEMO-0159', 'Statistics', TRUE),
        ROW('DEMO-0159', 'SQL', FALSE),
        ROW('DEMO-0160', 'Python', TRUE),
        ROW('DEMO-0160', 'Machine Learning', TRUE),
        ROW('DEMO-0160', 'SQL', TRUE),
        ROW('DEMO-0160', 'Docker', FALSE),
        ROW('DEMO-0160', 'Pandas', FALSE),
        ROW('DEMO-0161', 'Python', TRUE),
        ROW('DEMO-0161', 'SQL', TRUE),
        ROW('DEMO-0161', 'AWS', TRUE),
        ROW('DEMO-0161', 'Pandas', FALSE),
        ROW('DEMO-0162', 'Excel', TRUE),
        ROW('DEMO-0162', 'SQL', TRUE),
        ROW('DEMO-0162', 'Power BI', FALSE),
        ROW('DEMO-0162', 'Python', FALSE),
        ROW('DEMO-0163', 'Go', TRUE),
        ROW('DEMO-0163', 'PostgreSQL', TRUE),
        ROW('DEMO-0163', 'Redis', FALSE),
        ROW('DEMO-0163', 'Docker', FALSE),
        ROW('DEMO-0164', 'SQL', TRUE),
        ROW('DEMO-0164', 'Communication', TRUE),
        ROW('DEMO-0164', 'Jira', FALSE),
        ROW('DEMO-0164', 'Agile', FALSE),
        ROW('DEMO-0165', 'Linux', TRUE),
        ROW('DEMO-0165', 'Docker', TRUE),
        ROW('DEMO-0165', 'CI/CD', TRUE),
        ROW('DEMO-0165', 'AWS', FALSE),
        ROW('DEMO-0166', 'SQL', TRUE),
        ROW('DEMO-0166', 'Power BI', TRUE),
        ROW('DEMO-0166', 'Tableau', FALSE),
        ROW('DEMO-0166', 'Excel', FALSE),
        ROW('DEMO-0167', 'Python', TRUE),
        ROW('DEMO-0167', 'PostgreSQL', TRUE),
        ROW('DEMO-0167', 'REST APIs', TRUE),
        ROW('DEMO-0167', 'Docker', FALSE),
        ROW('DEMO-0167', 'Redis', FALSE),
        ROW('DEMO-0168', 'JavaScript', TRUE),
        ROW('DEMO-0168', 'Node.js', TRUE),
        ROW('DEMO-0168', 'React', TRUE),
        ROW('DEMO-0168', 'Docker', FALSE),
        ROW('DEMO-0169', 'Go', TRUE),
        ROW('DEMO-0169', 'PostgreSQL', TRUE),
        ROW('DEMO-0169', 'Docker', FALSE),
        ROW('DEMO-0170', 'Excel', TRUE),
        ROW('DEMO-0170', 'SQL', TRUE),
        ROW('DEMO-0170', 'Power BI', FALSE),
        ROW('DEMO-0170', 'Python', FALSE),
        ROW('DEMO-0171', 'Python', TRUE),
        ROW('DEMO-0171', 'SQL', TRUE),
        ROW('DEMO-0171', 'Git', FALSE),
        ROW('DEMO-0171', 'Django', FALSE),
        ROW('DEMO-0172', 'SQL', TRUE),
        ROW('DEMO-0172', 'Excel', TRUE),
        ROW('DEMO-0172', 'Python', FALSE),
        ROW('DEMO-0173', 'AWS', TRUE),
        ROW('DEMO-0173', 'Linux', TRUE),
        ROW('DEMO-0173', 'Docker', TRUE),
        ROW('DEMO-0173', 'Azure', FALSE),
        ROW('DEMO-0174', 'SQL', TRUE),
        ROW('DEMO-0174', 'Communication', TRUE),
        ROW('DEMO-0174', 'Jira', FALSE),
        ROW('DEMO-0175', 'SQL', TRUE),
        ROW('DEMO-0175', 'Communication', TRUE),
        ROW('DEMO-0175', 'Jira', FALSE),
        ROW('DEMO-0176', 'SQL', TRUE),
        ROW('DEMO-0176', 'Excel', TRUE),
        ROW('DEMO-0176', 'Power BI', FALSE),
        ROW('DEMO-0177', 'Python', TRUE),
        ROW('DEMO-0177', 'Statistics', TRUE),
        ROW('DEMO-0177', 'Machine Learning', FALSE),
        ROW('DEMO-0178', 'AWS', TRUE),
        ROW('DEMO-0178', 'Linux', TRUE),
        ROW('DEMO-0178', 'Docker', TRUE),
        ROW('DEMO-0178', 'Kubernetes', FALSE),
        ROW('DEMO-0178', 'Azure', FALSE),
        ROW('DEMO-0179', 'MySQL', TRUE),
        ROW('DEMO-0179', 'Linux', TRUE),
        ROW('DEMO-0179', 'SQL', TRUE),
        ROW('DEMO-0179', 'AWS', FALSE),
        ROW('DEMO-0179', 'PostgreSQL', FALSE),
        ROW('DEMO-0180', 'Python', TRUE),
        ROW('DEMO-0180', 'PostgreSQL', TRUE),
        ROW('DEMO-0180', 'REST APIs', TRUE),
        ROW('DEMO-0180', 'Redis', FALSE),
        ROW('DEMO-0181', 'Python', TRUE),
        ROW('DEMO-0181', 'PostgreSQL', TRUE),
        ROW('DEMO-0181', 'REST APIs', TRUE),
        ROW('DEMO-0181', 'Redis', FALSE),
        ROW('DEMO-0182', 'JavaScript', TRUE),
        ROW('DEMO-0182', 'React', TRUE),
        ROW('DEMO-0182', 'TypeScript', FALSE),
        ROW('DEMO-0182', 'Figma', FALSE),
        ROW('DEMO-0183', 'AWS', TRUE),
        ROW('DEMO-0183', 'Linux', TRUE),
        ROW('DEMO-0183', 'Docker', TRUE),
        ROW('DEMO-0183', 'Kubernetes', FALSE),
        ROW('DEMO-0183', 'Azure', FALSE),
        ROW('DEMO-0184', 'Python', TRUE),
        ROW('DEMO-0184', 'PostgreSQL', TRUE),
        ROW('DEMO-0184', 'REST APIs', TRUE),
        ROW('DEMO-0184', 'Redis', FALSE),
        ROW('DEMO-0185', 'Git', TRUE),
        ROW('DEMO-0185', 'Problem Solving', TRUE),
        ROW('DEMO-0185', 'Python', FALSE),
        ROW('DEMO-0185', 'Java', FALSE),
        ROW('DEMO-0186', 'AWS', TRUE),
        ROW('DEMO-0186', 'Linux', TRUE),
        ROW('DEMO-0186', 'Docker', TRUE),
        ROW('DEMO-0186', 'Azure', FALSE),
        ROW('DEMO-0186', 'Kubernetes', FALSE),
        ROW('DEMO-0187', 'MySQL', TRUE),
        ROW('DEMO-0187', 'Linux', TRUE),
        ROW('DEMO-0187', 'SQL', TRUE),
        ROW('DEMO-0187', 'PostgreSQL', FALSE),
        ROW('DEMO-0188', 'C#', TRUE),
        ROW('DEMO-0188', '.NET', TRUE),
        ROW('DEMO-0188', 'SQL', TRUE),
        ROW('DEMO-0188', 'Azure', FALSE),
        ROW('DEMO-0189', 'Java', TRUE),
        ROW('DEMO-0189', 'Spring Boot', TRUE),
        ROW('DEMO-0189', 'SQL', TRUE),
        ROW('DEMO-0189', 'Git', FALSE),
        ROW('DEMO-0189', 'Docker', FALSE),
        ROW('DEMO-0190', 'SQL', TRUE),
        ROW('DEMO-0190', 'Statistics', TRUE),
        ROW('DEMO-0190', 'Tableau', FALSE),
        ROW('DEMO-0191', 'Linux', TRUE),
        ROW('DEMO-0191', 'Docker', TRUE),
        ROW('DEMO-0191', 'CI/CD', TRUE),
        ROW('DEMO-0191', 'Kubernetes', FALSE),
        ROW('DEMO-0192', 'AWS', TRUE),
        ROW('DEMO-0192', 'Linux', TRUE),
        ROW('DEMO-0192', 'Docker', TRUE),
        ROW('DEMO-0192', 'Azure', FALSE),
        ROW('DEMO-0192', 'Kubernetes', FALSE),
        ROW('DEMO-0193', 'Python', TRUE),
        ROW('DEMO-0193', 'Machine Learning', TRUE),
        ROW('DEMO-0193', 'SQL', TRUE),
        ROW('DEMO-0193', 'Pandas', FALSE),
        ROW('DEMO-0193', 'Docker', FALSE),
        ROW('DEMO-0194', 'Python', TRUE),
        ROW('DEMO-0194', 'Machine Learning', TRUE),
        ROW('DEMO-0194', 'SQL', TRUE),
        ROW('DEMO-0194', 'Docker', FALSE),
        ROW('DEMO-0194', 'Pandas', FALSE),
        ROW('DEMO-0195', 'MySQL', TRUE),
        ROW('DEMO-0195', 'Linux', TRUE),
        ROW('DEMO-0195', 'SQL', TRUE),
        ROW('DEMO-0195', 'PostgreSQL', FALSE),
        ROW('DEMO-0196', 'SQL', TRUE),
        ROW('DEMO-0196', 'Power BI', TRUE),
        ROW('DEMO-0196', 'Excel', FALSE),
        ROW('DEMO-0196', 'Tableau', FALSE),
        ROW('DEMO-0197', 'SQL', TRUE),
        ROW('DEMO-0197', 'Excel', TRUE),
        ROW('DEMO-0197', 'Power BI', FALSE),
        ROW('DEMO-0198', 'JavaScript', TRUE),
        ROW('DEMO-0198', 'React', TRUE),
        ROW('DEMO-0198', 'Figma', FALSE),
        ROW('DEMO-0199', 'JavaScript', TRUE),
        ROW('DEMO-0199', 'Node.js', TRUE),
        ROW('DEMO-0199', 'React', TRUE),
        ROW('DEMO-0199', 'Docker', FALSE),
        ROW('DEMO-0199', 'MongoDB', FALSE),
        ROW('DEMO-0200', 'SQL', TRUE),
        ROW('DEMO-0200', 'Python', TRUE),
        ROW('DEMO-0200', 'Statistics', TRUE),
        ROW('DEMO-0200', 'Power BI', FALSE),
        ROW('DEMO-0200', 'Tableau', FALSE)
       ) AS v (external_ref, skill_name, is_required)
  JOIN job_postings jp ON jp.external_ref = v.external_ref
                      AND jp.platform_id IN (SELECT platform_id FROM platforms
                                              WHERE name IN ('LinkedIn', 'Indeed', 'Rozee.pk', 'Glassdoor'))
  JOIN skills s ON s.name = v.skill_name
) AS new_row
ON DUPLICATE KEY UPDATE is_required = new_row.is_required;

-- =============================================================================
--  2. DEMO USERS, built through the Deliverable 7 procedures
-- =============================================================================
-- Remove the previous demo users. Their resumes, contacts, applications,
-- history, interviews, offers, reminders, skills and preferences go by
-- ON DELETE CASCADE; the users trigger writes one audit row per deleted user.
-- Only the reserved demo domain is touched, never a real account.
DELETE FROM users WHERE email LIKE '%@demo.jobtracker.test';

-- Four TEMPORARY helpers, dropped at the end of this file. They only make the
-- stories below readable: each one looks up codes and turns "N days ago" into
-- a date, then CALLs the public procedure the GUI uses. SQL SECURITY INVOKER,
-- so they run with the owner's rights and nothing is granted on them.
DROP PROCEDURE IF EXISTS tmp_seed_apply;
DROP PROCEDURE IF EXISTS tmp_seed_status;
DROP PROCEDURE IF EXISTS tmp_seed_interview;
DROP PROCEDURE IF EXISTS tmp_seed_offer;

DELIMITER $$

-- Apply to a curated posting N days ago (resume NULL = the default resume).
CREATE PROCEDURE tmp_seed_apply(IN  p_user_id     INT UNSIGNED,
                                IN  p_ref         VARCHAR(30),
                                IN  p_resume_id   INT UNSIGNED,
                                IN  p_channel     VARCHAR(30),
                                IN  p_referral_id INT UNSIGNED,
                                IN  p_days_ago    SMALLINT,
                                IN  p_priority    TINYINT UNSIGNED,
                                IN  p_notes       TEXT,
                                OUT p_app_id      INT UNSIGNED)
SQL SECURITY INVOKER
MODIFIES SQL DATA
BEGIN
    DECLARE v_job_id INT UNSIGNED;
    SET v_job_id = (SELECT job_id FROM job_postings WHERE external_ref = p_ref
                     ORDER BY job_id LIMIT 1);
    CALL sp_apply_to_job(p_user_id, v_job_id, p_resume_id,
                         (SELECT channel_id FROM application_channels WHERE code = p_channel),
                         p_referral_id, CURRENT_DATE - INTERVAL p_days_ago DAY,
                         p_priority, NULL, p_notes, p_app_id);
END$$

-- Change the status at 11:00 UTC N days ago (never later than now, so a
-- change "today" before 11:00 is still accepted by the history trigger).
CREATE PROCEDURE tmp_seed_status(IN p_user_id  INT UNSIGNED,
                                 IN p_app_id   INT UNSIGNED,
                                 IN p_code     VARCHAR(20),
                                 IN p_days_ago SMALLINT,
                                 IN p_note     VARCHAR(255))
SQL SECURITY INVOKER
MODIFIES SQL DATA
BEGIN
    CALL sp_change_application_status(
        p_user_id, p_app_id,
        (SELECT status_id FROM application_statuses WHERE code = p_code),
        p_note,
        LEAST(TIMESTAMP(CURRENT_DATE - INTERVAL p_days_ago DAY, '11:00:00'), NOW()));
END$$

-- Schedule an interview p_day_offset days from today (negative = in the past,
-- at 10:00; positive = upcoming, at 15:00) and record its outcome.
-- A PAST interview needs the status already moved to 'interviewing' with
-- tmp_seed_status: sp_schedule_interview would move it with NOW() as the time.
CREATE PROCEDURE tmp_seed_interview(IN  p_user_id      INT UNSIGNED,
                                    IN  p_app_id       INT UNSIGNED,
                                    IN  p_type         VARCHAR(20),
                                    IN  p_mode         VARCHAR(10),
                                    IN  p_day_offset   SMALLINT,
                                    IN  p_link         VARCHAR(500),
                                    IN  p_interviewers JSON,
                                    IN  p_outcome      VARCHAR(10),
                                    IN  p_feedback     TEXT,
                                    OUT p_interview_id INT UNSIGNED)
SQL SECURITY INVOKER
MODIFIES SQL DATA
BEGIN
    CALL sp_schedule_interview(
        p_user_id, p_app_id,
        (SELECT interview_type_id FROM interview_types WHERE code = p_type),
        p_mode,
        TIMESTAMP(CURRENT_DATE + INTERVAL p_day_offset DAY, IF(p_day_offset < 0, '10:00:00', '15:00:00')),
        IF(p_type IN ('final', 'system_design'), 90, 60),
        p_link, p_interviewers, p_interview_id);
    IF p_outcome <> 'pending' THEN
        CALL sp_record_interview_outcome(p_user_id, p_interview_id, p_outcome, p_feedback);
    END IF;
END$$

-- Record an offer received N days ago: the status moves to 'offer' at that
-- time first (sp_record_offer alone would date the change NOW), then the
-- offer row is written by sp_record_offer, which also adds the deadline
-- reminder when the deadline is still ahead.
CREATE PROCEDURE tmp_seed_offer(IN p_user_id        INT UNSIGNED,
                                IN p_app_id         INT UNSIGNED,
                                IN p_salary         DECIMAL(12,2),
                                IN p_currency       CHAR(3),
                                IN p_period         VARCHAR(20),
                                IN p_signing_bonus  DECIMAL(12,2),
                                IN p_benefits       TEXT,
                                IN p_days_ago       SMALLINT,
                                IN p_deadline_days  SMALLINT,     -- from today; negative = already passed
                                IN p_start_days     SMALLINT)
SQL SECURITY INVOKER
MODIFIES SQL DATA
BEGIN
    DECLARE v_offer_id INT UNSIGNED;
    CALL tmp_seed_status(p_user_id, p_app_id, 'offer', p_days_ago, 'Offer received');
    CALL sp_record_offer(p_user_id, p_app_id, p_salary, p_currency,
                         (SELECT pay_period_id FROM pay_periods WHERE code = p_period),
                         p_signing_bonus, NULL, NULL, p_benefits,
                         CURRENT_DATE - INTERVAL p_days_ago DAY,
                         CURRENT_DATE + INTERVAL p_start_days DAY,
                         CURRENT_DATE + INTERVAL p_deadline_days DAY,
                         v_offer_id);
END$$

DELIMITER ;

-- Lookup ids used below. City + country + LIMIT 1: the import may hold the same
-- city under another region spelling, and a scalar subquery must return one row.
SET @loc_lahore = (SELECT location_id FROM locations WHERE city = 'Lahore' AND country_code = 'PK'
                     ORDER BY state_region = 'Punjab' DESC, location_id LIMIT 1);
SET @loc_karachi = (SELECT location_id FROM locations WHERE city = 'Karachi' AND country_code = 'PK'
                     ORDER BY state_region = 'Sindh' DESC, location_id LIMIT 1);
SET @loc_islamabad = (SELECT location_id FROM locations WHERE city = 'Islamabad' AND country_code = 'PK'
                     ORDER BY state_region = 'Islamabad Capital Territory' DESC, location_id LIMIT 1);
SET @demo_hash = 'scrypt:32768:8:1$0MYihH2ffs357oBj$ab6204a93f263a2dd9d7b9d6c909210e76b162310ae832aaa1e35858e7090f574a3c5cf0f018ca5714ba36c76faa25fb8140098e93e8e54574b2471e2bbff557';

-- -----------------------------------------------------------------------------
--  2a. Ayesha: final-year CS student in Lahore, a busy two-month job search
-- -----------------------------------------------------------------------------
CALL sp_register_user('Ayesha Khan', 'ayesha@demo.jobtracker.test', @demo_hash, @ayesha);
CALL sp_update_profile(@ayesha, 'Ayesha Khan', '+923001110001', 'University of the Punjab',
                       'BS Computer Science', 2026, @loc_lahore, 'Asia/Karachi');
-- Wants at least PKR 150,000 a month, hybrid, full-time, entry level, in Lahore.
CALL sp_set_preferences(@ayesha, 150000, 'PKR', 5, @loc_lahore, 2, 1, 2, FALSE);

CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Python'),   4, 1.5);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'SQL'),      4, 2.0);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Django'),   3, 1.0);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Git'),      3, 2.0);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Docker'),   2, 0.5);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Pandas'),   3, 1.0);
CALL sp_set_user_skill(@ayesha, (SELECT skill_id FROM skills WHERE name = 'Power BI'), 2, 0.5);

CALL sp_add_resume(@ayesha, 'Backend CV', 'v3', 'demo/ayesha/backend_cv_v3.pdf', TRUE,  @a_cv_backend);
CALL sp_add_resume(@ayesha, 'Data CV',    'v1', 'demo/ayesha/data_cv_v1.pdf',    FALSE, @a_cv_data);

CALL sp_save_contact(@ayesha, NULL, (SELECT company_id FROM companies WHERE name = 'Indus Data Systems'),
     'Hamza Sheikh', 'Senior Software Engineer', 'hamza.sheikh@indusdata.example.com', NULL, NULL,
     'University senior; offered to refer me.', @c_hamza);
CALL sp_save_contact(@ayesha, NULL, (SELECT company_id FROM companies WHERE name = 'Margalla Fintech'),
     'Fatima Raza', 'Talent Acquisition Partner', 'fatima.raza@margallafintech.example.com', NULL, NULL,
     'Met at the FAST career fair.', @c_fatima);
CALL sp_save_contact(@ayesha, NULL, (SELECT company_id FROM companies WHERE name = 'Chenab Cloud'),
     'Usman Tariq', 'Engineering Manager', 'usman.tariq@chenabcloud.example.com', NULL, NULL,
     NULL, @c_usman);
CALL sp_save_contact(@ayesha, NULL, (SELECT company_id FROM companies WHERE name = 'Sea Breeze Commerce'),
     'Zainab Ali', 'Data Engineering Lead', 'zainab.ali@seabreeze.example.com', NULL, NULL,
     'Ex-classmate''s sister; very helpful.', @c_zainab);

-- DEMO-0001 Indus Data Systems: referral -> two interviews passed -> PENDING OFFER
CALL tmp_seed_apply(@ayesha, 'DEMO-0001', NULL, NULL, @c_hamza, 28, 5, 'Hamza referred me. Dream job.', @a01);
CALL tmp_seed_status(@ayesha, @a01, 'screening', 24, 'HR call booked');
CALL tmp_seed_status(@ayesha, @a01, 'interviewing', 20, NULL);
CALL tmp_seed_interview(@ayesha, @a01, 'technical', 'video', -18, 'https://meet.example.com/indus-tech',
     JSON_ARRAY(@c_hamza), 'passed', 'Django ORM and SQL joins. Went well.', @i);
CALL tmp_seed_interview(@ayesha, @a01, 'final', 'onsite', -8, 'Indus Data Systems, Gulberg office',
     NULL, 'passed', 'Met the CTO. Asked about notice period.', @i);
CALL tmp_seed_offer(@ayesha, @a01, 165000, 'PKR', 'monthly', NULL,
     'Medical for self and parents, 20 days leave, laptop', 4, 5, 35);

-- DEMO-0003 Margalla Fintech: failed the technical round -> rejected
CALL tmp_seed_apply(@ayesha, 'DEMO-0003', NULL, NULL, NULL, 60, 4, NULL, @a03);
CALL tmp_seed_status(@ayesha, @a03, 'screening', 56, NULL);
CALL tmp_seed_status(@ayesha, @a03, 'interviewing', 50, NULL);
CALL tmp_seed_interview(@ayesha, @a03, 'technical', 'video', -48, NULL, NULL, 'failed',
     'Spring Boot questions; I need more Java practice.', @i);
CALL tmp_seed_status(@ayesha, @a03, 'rejected', 46, 'Rejection email after the technical round');

-- DEMO-0004 Sea Breeze Commerce: Data CV, rejected without interview
CALL tmp_seed_apply(@ayesha, 'DEMO-0004', @a_cv_data, 'job_board', NULL, 58, 3, NULL, @a04);
CALL tmp_seed_status(@ayesha, @a04, 'rejected', 50, NULL);

-- DEMO-0005 Ravi Software House: no reply for a month -> ghosted
CALL tmp_seed_apply(@ayesha, 'DEMO-0005', NULL, 'job_board', NULL, 57, 2, NULL, @a05);
CALL tmp_seed_status(@ayesha, @a05, 'ghosted', 30, 'No reply after 4 weeks');

-- DEMO-0006 Chenab Cloud: referral, assessment, system design passed, FINAL ROUND IN 2 DAYS
CALL tmp_seed_apply(@ayesha, 'DEMO-0006', NULL, NULL, @c_usman, 55, 4, NULL, @a06);
CALL tmp_seed_status(@ayesha, @a06, 'assessment', 50, 'Take-home Go exercise');
CALL tmp_seed_status(@ayesha, @a06, 'interviewing', 44, NULL);
CALL tmp_seed_interview(@ayesha, @a06, 'system_design', 'video', -40, 'https://meet.example.com/chenab-sd',
     JSON_ARRAY(@c_usman), 'passed', 'Designed a URL shortener. Usman was positive.', @i);
CALL tmp_seed_interview(@ayesha, @a06, 'final', 'onsite', 2, 'Chenab Cloud, Arfa Tower',
     JSON_ARRAY(@c_usman), 'pending', NULL, @i);

-- DEMO-0007 Thameside Health Data (London): company site, rejected after screening
CALL tmp_seed_apply(@ayesha, 'DEMO-0007', @a_cv_data, 'company_site', NULL, 50, 3, 'Needs visa sponsorship', @a07);
CALL tmp_seed_status(@ayesha, @a07, 'screening', 47, NULL);
CALL tmp_seed_status(@ayesha, @a07, 'rejected', 40, 'Role filled internally');

-- DEMO-0011 Indus Data Systems ML role: Data CV, still "applied" after 40 days (STALE)
CALL tmp_seed_apply(@ayesha, 'DEMO-0011', @a_cv_data, 'job_board', NULL, 40, 2, 'A stretch role.', @a11);

-- DEMO-0012 Margalla Fintech DevOps: withdrawn
CALL tmp_seed_apply(@ayesha, 'DEMO-0012', NULL, 'job_board', NULL, 38, 2, NULL, @a12);
CALL tmp_seed_status(@ayesha, @a12, 'withdrawn', 30, 'Not interested in DevOps after all');

-- DEMO-0014 Sea Breeze Commerce Data Engineer: referral, technical passed, HR ROUND IN 4 DAYS
CALL tmp_seed_apply(@ayesha, 'DEMO-0014', @a_cv_data, NULL, @c_zainab, 35, 4, NULL, @a14);
CALL tmp_seed_status(@ayesha, @a14, 'screening', 28, NULL);
CALL tmp_seed_status(@ayesha, @a14, 'assessment', 21, 'SQL test on HackerRank');
CALL tmp_seed_status(@ayesha, @a14, 'interviewing', 10, NULL);
CALL tmp_seed_interview(@ayesha, @a14, 'technical', 'video', -8, 'https://meet.example.com/seabreeze-tech',
     JSON_ARRAY(@c_zainab), 'passed', 'Pandas and window functions.', @i);
CALL tmp_seed_interview(@ayesha, @a14, 'hr', 'phone', 4, NULL, NULL, 'pending', NULL, @i);

-- Recent applications in earlier stages
CALL tmp_seed_apply(@ayesha, 'DEMO-0017', NULL, 'job_board', NULL, 28, 3, NULL, @a17);
CALL tmp_seed_status(@ayesha, @a17, 'screening', 20, NULL);
CALL tmp_seed_apply(@ayesha, 'DEMO-0018', @a_cv_data, 'job_board', NULL, 25, 3, NULL, @a18);
CALL tmp_seed_status(@ayesha, @a18, 'rejected', 15, NULL);
CALL tmp_seed_apply(@ayesha, 'DEMO-0021', NULL, 'job_board', NULL, 18, 3, NULL, @a21);
CALL tmp_seed_apply(@ayesha, 'DEMO-0026', NULL, 'job_board', NULL, 6, 4, NULL, @a26);
CALL tmp_seed_apply(@ayesha, 'DEMO-0029', NULL, 'job_board', NULL, 1, 4, NULL, @a29);

-- Saved jobs and her own reminders: one overdue, one done, one upcoming.
CALL sp_save_job(@ayesha, (SELECT job_id FROM job_postings WHERE external_ref = 'DEMO-0022' ORDER BY job_id LIMIT 1), 'Apply after the Indus decision');
CALL sp_save_job(@ayesha, (SELECT job_id FROM job_postings WHERE external_ref = 'DEMO-0027' ORDER BY job_id LIMIT 1), NULL);
CALL sp_save_job(@ayesha, (SELECT job_id FROM job_postings WHERE external_ref = 'DEMO-0030' ORDER BY job_id LIMIT 1), 'Backup option');
CALL sp_add_reminder(@ayesha, @a01, NULL, 'networking', 'Send Hamza a thank-you message',
     TIMESTAMP(CURRENT_DATE - INTERVAL 2 DAY, '18:00:00'), @r);                 -- overdue
CALL sp_add_reminder(@ayesha, NULL, NULL, 'custom', 'Update LinkedIn headline',
     TIMESTAMP(CURRENT_DATE - INTERVAL 12 DAY, '09:00:00'), @r);
CALL sp_complete_reminder(@ayesha, @r);                                          -- done
CALL sp_add_reminder(@ayesha, @a17, NULL, 'follow_up', 'Ask Chenab Cloud about the next step',
     TIMESTAMP(CURRENT_DATE + INTERVAL 1 DAY, '10:00:00'), @r);                  -- upcoming
CALL sp_record_login(@ayesha);

-- -----------------------------------------------------------------------------
--  2b. Bilal: 2025 graduate in Karachi, analyst roles, ACCEPTED an offer in Dubai
-- -----------------------------------------------------------------------------
CALL sp_register_user('Bilal Ahmed', 'bilal@demo.jobtracker.test', @demo_hash, @bilal);
CALL sp_update_profile(@bilal, 'Bilal Ahmed', '+923211110002', 'NED University of Engineering and Technology',
                       'BE Software Engineering', 2025, @loc_karachi, 'Asia/Karachi');
CALL sp_set_preferences(@bilal, 180000, 'PKR', 5, @loc_karachi, 1, 1, 2, TRUE);

CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'SQL'),        5, 2.0);
CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'Excel'),      4, 3.0);
CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'Power BI'),   4, 1.5);
CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'Python'),     3, 1.0);
CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'Statistics'), 3, 1.0);
CALL sp_set_user_skill(@bilal, (SELECT skill_id FROM skills WHERE name = 'Tableau'),    2, 0.5);

-- Two versions of one CV (titles are unique per user, so the version is in
-- the title too): v2, the default, is compared with v1 in v_success_by_resume.
CALL sp_add_resume(@bilal, 'Analyst CV (v1)', 'v1', 'demo/bilal/analyst_cv_v1.pdf', FALSE, @b_cv1);
CALL sp_add_resume(@bilal, 'Analyst CV (v2)', 'v2', 'demo/bilal/analyst_cv_v2.pdf', TRUE,  @b_cv2);

CALL sp_save_contact(@bilal, NULL, (SELECT company_id FROM companies WHERE name = 'Bolan Bank'),
     'Ayaan Siddiqui', 'Recruiter', 'ayaan.siddiqui@bolanbank.example.com', NULL, NULL, NULL, @c_ayaan);
CALL sp_save_contact(@bilal, NULL, (SELECT company_id FROM companies WHERE name = 'Gulf Analytics'),
     'Mehwish Iqbal', 'Analytics Manager', 'mehwish.iqbal@gulfanalytics.example.com', NULL, NULL,
     'Cousin''s colleague in Dubai.', @c_mehwish);

-- DEMO-0002 Bolan Bank: v1 CV, rejected
CALL tmp_seed_apply(@bilal, 'DEMO-0002', @b_cv1, 'job_board', NULL, 62, 3, NULL, @b02);
CALL tmp_seed_status(@bilal, @b02, 'rejected', 55, NULL);

-- DEMO-0004 Sea Breeze Commerce: v1 CV, two interviews, offer DECLINED
CALL tmp_seed_apply(@bilal, 'DEMO-0004', @b_cv1, 'job_board', NULL, 60, 4, NULL, @b04);
CALL tmp_seed_status(@bilal, @b04, 'screening', 52, NULL);
CALL tmp_seed_status(@bilal, @b04, 'interviewing', 45, NULL);
CALL tmp_seed_interview(@bilal, @b04, 'technical', 'onsite', -43, 'Sea Breeze Commerce, Shahrah-e-Faisal',
     NULL, 'passed', 'SQL case study on returns data.', @i);
CALL tmp_seed_interview(@bilal, @b04, 'hr', 'phone', -38, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_offer(@bilal, @b04, 190000, 'PKR', 'monthly', NULL, 'Medical, provident fund', 33, -26, 0);
CALL tmp_seed_status(@bilal, @b04, 'declined', 28, 'Salary below my expectation; waiting on Dubai');

-- DEMO-0008 Gulf Analytics (Dubai): v2 CV, referral, offer ACCEPTED
CALL tmp_seed_apply(@bilal, 'DEMO-0008', @b_cv2, NULL, @c_mehwish, 48, 5, NULL, @b08);
CALL tmp_seed_status(@bilal, @b08, 'screening', 44, NULL);
CALL tmp_seed_status(@bilal, @b08, 'interviewing', 40, NULL);
CALL tmp_seed_interview(@bilal, @b08, 'technical', 'video', -37, 'https://meet.example.com/gulf-tech',
     JSON_ARRAY(@c_mehwish), 'passed', 'Power BI dashboard walkthrough.', @i);
CALL tmp_seed_interview(@bilal, @b08, 'final', 'video', -30, 'https://meet.example.com/gulf-final',
     NULL, 'passed', 'Met the partner. Relocation discussed.', @i);
CALL tmp_seed_offer(@bilal, @b08, 14000, 'AED', 'monthly', 5000,
     'Visa, flight, housing allowance, health insurance', 25, -18, 30);
-- Accepting through sp_change_application_status (not sp_respond_to_offer) so
-- the change can be back-dated; the same trigger checks the offer exists.
CALL tmp_seed_status(@bilal, @b08, 'accepted', 20, 'Accepted. Starting in Dubai next month.');

-- The rest of his search, closed once he accepted
CALL tmp_seed_apply(@bilal, 'DEMO-0011', @b_cv1, 'job_board', NULL, 44, 2, NULL, @b11);
CALL tmp_seed_status(@bilal, @b11, 'rejected', 41, NULL);
CALL tmp_seed_apply(@bilal, 'DEMO-0014', @b_cv2, 'job_board', NULL, 36, 3, NULL, @b14);
CALL tmp_seed_status(@bilal, @b14, 'screening', 30, NULL);
CALL tmp_seed_status(@bilal, @b14, 'withdrawn', 19, 'Accepted another offer');
CALL tmp_seed_apply(@bilal, 'DEMO-0015', @b_cv2, 'job_board', NULL, 33, 3, NULL, @b15);
CALL tmp_seed_status(@bilal, @b15, 'ghosted', 10, NULL);
CALL tmp_seed_apply(@bilal, 'DEMO-0018', @b_cv2, 'job_board', NULL, 26, 3, NULL, @b18);
CALL tmp_seed_status(@bilal, @b18, 'screening', 22, NULL);
CALL tmp_seed_status(@bilal, @b18, 'withdrawn', 19, 'Accepted another offer');
CALL tmp_seed_apply(@bilal, 'DEMO-0020', @b_cv2, 'job_board', NULL, 23, 3, NULL, @b20);
CALL tmp_seed_status(@bilal, @b20, 'withdrawn', 19, 'Accepted another offer');
CALL sp_record_login(@bilal);

-- -----------------------------------------------------------------------------
--  2c. Sara: a new user (the "first visit" view: few rows, recommendations)
-- -----------------------------------------------------------------------------
CALL sp_register_user('Sara Malik', 'sara@demo.jobtracker.test', @demo_hash, @sara);
CALL sp_update_profile(@sara, 'Sara Malik', NULL, NULL, NULL, NULL, @loc_islamabad, 'Asia/Karachi');
CALL sp_set_user_skill(@sara, (SELECT skill_id FROM skills WHERE name = 'Java'),          3, 1.0);
CALL sp_set_user_skill(@sara, (SELECT skill_id FROM skills WHERE name = 'SQL'),           3, 1.0);
CALL sp_set_user_skill(@sara, (SELECT skill_id FROM skills WHERE name = 'Communication'), 4, 2.0);
CALL sp_add_resume(@sara, 'My CV', NULL, 'demo/sara/cv.pdf', TRUE, @s_cv);
CALL tmp_seed_apply(@sara, 'DEMO-0025', NULL, 'job_board', NULL, 4, 3, NULL, @s25);
CALL tmp_seed_apply(@sara, 'DEMO-0029', NULL, 'job_board', NULL, 2, 3, NULL, @s29);
CALL sp_save_job(@sara, (SELECT job_id FROM job_postings WHERE external_ref = 'DEMO-0030' ORDER BY job_id LIMIT 1), NULL);



-- -----------------------------------------------------------------------------
--  2c-2. Hassan and Mariam: GENERATED stories (fixed random seed in the
--  generator), written as the same procedure calls, so the triggers check
--  every transition exactly as they do for the hand-written users above.
-- -----------------------------------------------------------------------------
CALL sp_register_user('Hassan Raza', 'hassan@demo.jobtracker.test', @demo_hash, @hassan);
CALL sp_update_profile(@hassan, 'Hassan Raza', '+923331110004', 'COMSATS University Islamabad',
                       'BS Software Engineering', 2025, @loc_islamabad, 'Asia/Karachi');
CALL sp_set_preferences(@hassan, 200000, 'PKR', 5, @loc_islamabad, 2, 1, 3, TRUE);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'Java'), 4, 2.0);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'Spring Boot'), 3, 1.0);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'SQL'), 4, 2.0);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'Docker'), 3, 1.0);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'Linux'), 3, 1.5);
CALL sp_set_user_skill(@hassan, (SELECT skill_id FROM skills WHERE name = 'AWS'), 2, 0.5);
CALL sp_add_resume(@hassan, 'Java CV', 'v2', 'demo/hassan/java_cv_v2.pdf', TRUE, @h_cv_java);
CALL sp_add_resume(@hassan, 'Cloud CV', 'v1', 'demo/hassan/cloud_cv_v1.pdf', FALSE, @h_cv_cloud);
CALL tmp_seed_apply(@hassan, 'DEMO-0063', @h_cv_java, 'company_site', NULL, 69, 3, NULL, @hassan_01);
CALL tmp_seed_status(@hassan, @hassan_01, 'screening', 64, NULL);
CALL tmp_seed_status(@hassan, @hassan_01, 'rejected', 57, NULL);
CALL tmp_seed_apply(@hassan, 'DEMO-0196', @h_cv_java, 'company_site', NULL, 60, 4, NULL, @hassan_02);
CALL tmp_seed_status(@hassan, @hassan_02, 'ghosted', 34, 'No reply');
CALL tmp_seed_apply(@hassan, 'DEMO-0165', @h_cv_java, 'recruiter_outreach', NULL, 54, 3, NULL, @hassan_03);
CALL tmp_seed_apply(@hassan, 'DEMO-0142', @h_cv_cloud, 'job_board', NULL, 56, 2, NULL, @hassan_04);
CALL tmp_seed_status(@hassan, @hassan_04, 'screening', 49, NULL);
CALL tmp_seed_status(@hassan, @hassan_04, 'interviewing', 45, NULL);
CALL tmp_seed_interview(@hassan, @hassan_04, 'technical', 'video', -42, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_offer(@hassan, @hassan_04, 156000, 'PKR', 'monthly', NULL, 'Medical, annual bonus', 37, -30, 30);
CALL tmp_seed_status(@hassan, @hassan_04, 'accepted', 33, 'Accepted the offer');
CALL tmp_seed_apply(@hassan, 'DEMO-0147', @h_cv_cloud, 'job_board', NULL, 37, 4, NULL, @hassan_05);
CALL tmp_seed_status(@hassan, @hassan_05, 'screening', 33, NULL);
CALL tmp_seed_status(@hassan, @hassan_05, 'interviewing', 27, NULL);
CALL tmp_seed_interview(@hassan, @hassan_05, 'technical', 'video', -22, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_interview(@hassan, @hassan_05, 'final', 'video', -21, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_status(@hassan, @hassan_05, 'rejected', 19, NULL);
CALL tmp_seed_apply(@hassan, 'DEMO-0177', @h_cv_java, 'recruiter_outreach', NULL, 34, 5, NULL, @hassan_06);
CALL tmp_seed_status(@hassan, @hassan_06, 'rejected', 28, NULL);
CALL tmp_seed_apply(@hassan, 'DEMO-0162', @h_cv_java, 'career_fair', NULL, 36, 4, NULL, @hassan_07);
CALL tmp_seed_status(@hassan, @hassan_07, 'screening', 29, NULL);
CALL tmp_seed_status(@hassan, @hassan_07, 'interviewing', 23, NULL);
CALL tmp_seed_interview(@hassan, @hassan_07, 'technical', 'video', -18, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_interview(@hassan, @hassan_07, 'final', 'video', -15, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_status(@hassan, @hassan_07, 'rejected', 10, NULL);
CALL tmp_seed_apply(@hassan, 'DEMO-0168', @h_cv_cloud, 'job_board', NULL, 32, 4, NULL, @hassan_08);
CALL tmp_seed_status(@hassan, @hassan_08, 'ghosted', 7, 'No reply');
CALL tmp_seed_apply(@hassan, 'DEMO-0059', @h_cv_cloud, 'job_board', NULL, 19, 5, NULL, @hassan_09);
CALL tmp_seed_status(@hassan, @hassan_09, 'screening', 15, NULL);
CALL tmp_seed_status(@hassan, @hassan_09, 'interviewing', 11, NULL);
CALL tmp_seed_interview(@hassan, @hassan_09, 'technical', 'video', -7, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_interview(@hassan, @hassan_09, 'final', 'video', -3, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_apply(@hassan, 'DEMO-0095', @h_cv_cloud, 'recruiter_outreach', NULL, 21, 3, NULL, @hassan_10);
CALL tmp_seed_status(@hassan, @hassan_10, 'rejected', 16, NULL);
CALL tmp_seed_apply(@hassan, 'DEMO-0115', @h_cv_cloud, 'company_site', NULL, 14, 4, NULL, @hassan_11);
CALL tmp_seed_status(@hassan, @hassan_11, 'screening', 11, NULL);
CALL tmp_seed_status(@hassan, @hassan_11, 'interviewing', 4, NULL);
CALL tmp_seed_interview(@hassan, @hassan_11, 'technical', 'video', -3, NULL, NULL, 'passed', NULL, @i);
CALL tmp_seed_interview(@hassan, @hassan_11, 'final', 'video', 3, NULL, NULL, 'pending', NULL, @i);
CALL tmp_seed_apply(@hassan, 'DEMO-0179', @h_cv_cloud, 'job_board', NULL, 4, 2, NULL, @hassan_12);
CALL tmp_seed_apply(@hassan, 'DEMO-0187', @h_cv_java, 'job_board', NULL, 3, 5, NULL, @hassan_13);
CALL tmp_seed_apply(@hassan, 'DEMO-0183', @h_cv_cloud, 'company_site', NULL, 2, 3, NULL, @hassan_14);
CALL tmp_seed_apply(@hassan, 'DEMO-0091', @h_cv_cloud, 'company_site', NULL, 3, 2, NULL, @hassan_15);
CALL tmp_seed_apply(@hassan, 'DEMO-0190', @h_cv_cloud, 'job_board', NULL, 5, 1, NULL, @hassan_16);
CALL sp_add_reminder(@hassan, NULL, NULL, 'networking', 'Message the Swat Valley Bank recruiter',
     TIMESTAMP(CURRENT_DATE + INTERVAL 3 DAY, '10:00:00'), @r);
CALL sp_record_login(@hassan);

CALL sp_register_user('Mariam Yousaf', 'mariam@demo.jobtracker.test', @demo_hash, @mariam);
CALL sp_update_profile(@mariam, 'Mariam Yousaf', '+923451110005', 'Lahore University of Management Sciences',
                       'BSc Economics and Mathematics', 2026, @loc_lahore, 'Asia/Karachi');
CALL sp_set_preferences(@mariam, 160000, 'PKR', 5, @loc_lahore, 2, 1, 2, FALSE);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'SQL'), 4, 1.5);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'Excel'), 5, 3.0);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'Python'), 3, 1.0);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'Tableau'), 3, 1.0);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'Statistics'), 4, 2.0);
CALL sp_set_user_skill(@mariam, (SELECT skill_id FROM skills WHERE name = 'Power BI'), 3, 1.0);
CALL sp_add_resume(@mariam, 'Analytics CV', 'v1', 'demo/mariam/analytics_cv_v1.pdf', TRUE, @m_cv);
CALL tmp_seed_apply(@mariam, 'DEMO-0060', NULL, 'job_board', NULL, 71, 3, NULL, @mariam_01);
CALL tmp_seed_status(@mariam, @mariam_01, 'screening', 66, NULL);
CALL tmp_seed_status(@mariam, @mariam_01, 'withdrawn', 64, 'Lost interest after the screening call');
CALL tmp_seed_apply(@mariam, 'DEMO-0125', NULL, 'recruiter_outreach', NULL, 74, 2, NULL, @mariam_02);
CALL tmp_seed_status(@mariam, @mariam_02, 'screening', 71, NULL);
CALL tmp_seed_status(@mariam, @mariam_02, 'interviewing', 67, NULL);
CALL tmp_seed_interview(@mariam, @mariam_02, 'technical', 'video', -62, NULL, NULL, 'failed', NULL, @i);
CALL tmp_seed_status(@mariam, @mariam_02, 'rejected', 61, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0170', NULL, 'job_board', NULL, 66, 2, NULL, @mariam_03);
CALL tmp_seed_apply(@mariam, 'DEMO-0051', NULL, 'recruiter_outreach', NULL, 60, 4, NULL, @mariam_04);
CALL tmp_seed_status(@mariam, @mariam_04, 'screening', 53, NULL);
CALL tmp_seed_status(@mariam, @mariam_04, 'rejected', 46, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0046', NULL, 'career_fair', NULL, 58, 5, NULL, @mariam_05);
CALL tmp_seed_status(@mariam, @mariam_05, 'ghosted', 29, 'No reply');
CALL tmp_seed_apply(@mariam, 'DEMO-0131', NULL, 'job_board', NULL, 41, 4, NULL, @mariam_06);
CALL tmp_seed_status(@mariam, @mariam_06, 'ghosted', 12, 'No reply');
CALL tmp_seed_apply(@mariam, 'DEMO-0134', NULL, 'career_fair', NULL, 44, 3, NULL, @mariam_07);
CALL tmp_seed_apply(@mariam, 'DEMO-0072', NULL, 'job_board', NULL, 40, 4, NULL, @mariam_08);
CALL tmp_seed_status(@mariam, @mariam_08, 'ghosted', 17, 'No reply');
CALL tmp_seed_apply(@mariam, 'DEMO-0123', NULL, 'job_board', NULL, 42, 1, NULL, @mariam_09);
CALL tmp_seed_status(@mariam, @mariam_09, 'rejected', 30, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0084', NULL, 'career_fair', NULL, 36, 2, NULL, @mariam_10);
CALL tmp_seed_apply(@mariam, 'DEMO-0140', NULL, 'career_fair', NULL, 29, 4, NULL, @mariam_11);
CALL tmp_seed_status(@mariam, @mariam_11, 'rejected', 15, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0166', NULL, 'recruiter_outreach', NULL, 28, 2, NULL, @mariam_12);
CALL tmp_seed_status(@mariam, @mariam_12, 'rejected', 14, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0035', NULL, 'company_site', NULL, 33, 1, NULL, @mariam_13);
CALL tmp_seed_status(@mariam, @mariam_13, 'screening', 29, NULL);
CALL tmp_seed_status(@mariam, @mariam_13, 'interviewing', 23, NULL);
CALL tmp_seed_interview(@mariam, @mariam_13, 'technical', 'video', -18, NULL, NULL, 'failed', NULL, @i);
CALL tmp_seed_status(@mariam, @mariam_13, 'rejected', 15, NULL);
CALL tmp_seed_apply(@mariam, 'DEMO-0112', NULL, 'job_board', NULL, 32, 3, NULL, @mariam_14);
CALL tmp_seed_apply(@mariam, 'DEMO-0187', NULL, 'job_board', NULL, 8, 3, NULL, @mariam_15);
CALL tmp_seed_status(@mariam, @mariam_15, 'screening', 5, NULL);
CALL tmp_seed_status(@mariam, @mariam_15, 'interviewing', 3, NULL);
CALL tmp_seed_interview(@mariam, @mariam_15, 'technical', 'video', 5, NULL, NULL, 'pending', NULL, @i);
CALL tmp_seed_apply(@mariam, 'DEMO-0067', NULL, 'job_board', NULL, 2, 2, NULL, @mariam_16);
CALL sp_add_reminder(@mariam, NULL, NULL, 'custom', 'Finish the Tableau certificate',
     TIMESTAMP(CURRENT_DATE - INTERVAL 1 DAY, '20:00:00'), @r);
CALL sp_record_login(@mariam);

-- -----------------------------------------------------------------------------
--  2d. Back-date the bookkeeping timestamps
-- -----------------------------------------------------------------------------
-- The procedures above ran NOW, so created_at / updated_at / saved_at say
-- "today" on every demo row. v_application_overview takes last_activity_at
-- from applications.updated_at, so without this step NO demo application
-- would ever look stale. These UPDATEs touch only bookkeeping columns, which
-- no trigger rule or audit condition looks at (so no audit rows are written).
UPDATE users
   SET created_at = TIMESTAMP(CURRENT_DATE - INTERVAL
                       CASE email WHEN 'ayesha@demo.jobtracker.test' THEN 75
                                  WHEN 'bilal@demo.jobtracker.test'  THEN 70
                                  ELSE 6 END DAY, '20:00:00'),
       updated_at = created_at
 WHERE email LIKE '%@demo.jobtracker.test';

UPDATE resumes r JOIN users u ON u.user_id = r.user_id
   SET r.uploaded_at = u.created_at + INTERVAL 1 DAY, r.updated_at = u.created_at + INTERVAL 1 DAY
 WHERE u.email LIKE '%@demo.jobtracker.test';

UPDATE contacts c JOIN users u ON u.user_id = c.user_id
   SET c.created_at = u.created_at + INTERVAL 2 DAY, c.updated_at = u.created_at + INTERVAL 2 DAY
 WHERE u.email LIKE '%@demo.jobtracker.test';

UPDATE saved_jobs s JOIN users u ON u.user_id = s.user_id
   SET s.saved_at = LEAST(u.created_at + INTERVAL 3 DAY, NOW())
 WHERE u.email LIKE '%@demo.jobtracker.test';

-- An application was created on its applied date and last edited at its
-- latest status change (the history rows already carry the story's times).
UPDATE applications a
  JOIN users u ON u.user_id = a.user_id
  JOIN (SELECT application_id, MAX(changed_at) AS last_change
          FROM application_status_history GROUP BY application_id) h
    ON h.application_id = a.application_id
   SET a.created_at = TIMESTAMP(a.applied_date, '09:00:00'),
       a.updated_at = GREATEST(TIMESTAMP(a.applied_date, '09:00:00'), h.last_change)
 WHERE u.email LIKE '%@demo.jobtracker.test';

-- An interview was booked 3 days before it and last edited when it took place.
UPDATE interviews i
  JOIN applications a ON a.application_id = i.application_id
  JOIN users u ON u.user_id = a.user_id
   SET i.created_at = LEAST(i.scheduled_at - INTERVAL 3 DAY, NOW()),
       i.updated_at = LEAST(i.scheduled_at, NOW())
 WHERE u.email LIKE '%@demo.jobtracker.test';

UPDATE offers o
  JOIN applications a ON a.application_id = o.application_id
  JOIN users u ON u.user_id = a.user_id
   SET o.created_at = TIMESTAMP(o.received_date, '12:00:00'),
       o.updated_at = TIMESTAMP(o.received_date, '12:00:00')
 WHERE u.email LIKE '%@demo.jobtracker.test';

DROP PROCEDURE tmp_seed_apply;
DROP PROCEDURE tmp_seed_status;
DROP PROCEDURE tmp_seed_interview;
DROP PROCEDURE tmp_seed_offer;

-- =============================================================================
--  3. REPORT
-- =============================================================================
SELECT u.email,
       COUNT(DISTINCT a.application_id) AS applications,
       COUNT(DISTINCT i.interview_id)   AS interviews,
       COUNT(DISTINCT o.offer_id)       AS offers,
       COUNT(DISTINCT r.reminder_id)    AS reminders,
       (SELECT COUNT(*) FROM application_status_history h
          JOIN applications a2 ON a2.application_id = h.application_id
         WHERE a2.user_id = u.user_id)  AS history_rows
  FROM users u
  LEFT JOIN applications a ON a.user_id = u.user_id
  LEFT JOIN interviews   i ON i.application_id = a.application_id
  LEFT JOIN offers       o ON o.application_id = a.application_id
  LEFT JOIN reminders    r ON r.user_id = u.user_id
 WHERE u.email LIKE '%@demo.jobtracker.test'
 GROUP BY u.user_id, u.email
 ORDER BY u.user_id;

-- Must return no rows: every live status matches the last history row.
SELECT * FROM v_status_consistency_check;
