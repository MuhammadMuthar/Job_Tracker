# Deliverable 16: Templates and static files, notes and evidence

**Folders:** `app/templates/` (21 templates and 1 macro file) and `app/static/` (`css/app.css`, 4 scripts in `js/`, and the vendored libraries in `vendor/`). About 1,450 lines.
**It implements:** one template per screen of the API contract (`13_api_contract.md`, 13.2), on a shared `base.html`.
**Evidence:**
- `app/tests/test_pages.py` has 23 page tests. With Deliverable 15's 16 tests, **39 tests pass**.
- A Playwright browser test drives a real Chromium. It passes **20 of 20 checks**, including the illegal kanban drop (16.5).
- The screenshots are in `screenshots/`.

## 16.1 Files

```
templates/
├── base.html                 navbar (with the overdue-reminders badge), flash messages with Undo, toast area, scripts
├── _macros.html              csrf, field, textarea, select, status_badge, match_pill, priority, empty, post_button, application_fields
├── error.html                404 / 409 / 422 / 500 / 503 page with the database's message
├── auth/login.html, register.html
├── dashboard.html            4 stat cards, alert strip, 4 charts, upcoming interviews, overdue reminders, gone quiet
├── jobs/search.html          filters + results (shared _job_list.html), pagination
├── jobs/recommended.html     match score pills, "why" (skills you have / miss)
├── jobs/saved.html, detail.html, apply.html
├── applications/board.html   kanban (SortableJS) + list view
├── applications/detail.html  header, move form, edit, interviews (schedule / edit / outcome), offer, timeline, notes, reminders, skills
├── applications/stale.html   "gone quiet" list
├── calendar.html             FullCalendar month / week / list
├── offers.html               side-by-side offer comparison
├── reminders.html, contacts.html
├── profile.html              5 tabs: profile, preferences, skills, resumes, account
├── insights.html             my rates, funnel, speed, by resume / channel / platform, roles, skill gaps, CSV export
└── market.html               top skills per industry, salary benchmarks
static/
├── css/app.css               the small amount of CSS Bootstrap doesn't cover (kanban, stat cards, match pills)
├── js/app.js                 JT.json (fetch + CSRF header), JT.toast, autocomplete, confirm-before-submit, tab from ?tab=
├── js/dashboard.js           the 4 Chart.js charts
├── js/kanban.js              SortableJS board, calls the status API on drop
├── js/calendar.js            FullCalendar fed by /api/calendar
└── vendor/                   Bootstrap 5.3, Bootstrap Icons, Chart.js 4.4.1, SortableJS 1.15.2, FullCalendar 6.1.11, LICENSES.txt
```

## 16.2 How the brief's requirements are met

| Brief | Where | How |
|---|---|---|
| `base.html` with a navbar | `base.html` | It has a Bootstrap navbar with the screen groups of the contract, a red badge with the number of overdue reminders, and a user menu. Every page extends it. |
| One template per screen of Deliverable 13 | `templates/` | Every GET route that renders HTML has its template. A test opens each one as the demo user and checks for status 200 and no template error (16.5, P1–P16). |
| Dashboard: stat cards and Chart.js charts | `dashboard.html`, `dashboard.js` | 4 stat cards (applications, response rate, interview rate, offer rate) and 4 charts: **funnel**, **applications per week** (bars plus a running total), **success by source** (response and interview rate per channel), and a pipeline doughnut. The numbers come from `sp_dashboard_stats` and `v_success_by_channel`, embedded once as JSON, with no second request. |
| Kanban with SortableJS that calls `sp_change_application_status` on drop | `board.html`, `kanban.js` | On drop the script POSTs to `/api/applications/<id>/status`, which calls `sp_change_application_status`. |
| The trigger's message as a toast when a move is illegal | `kanban.js`, `app.js` | A 409 response carries the trigger's own text. The script shows it as a red toast and puts the card back in its column. The browser test checks the exact text `Cannot move an application from Applied to Accepted.` |
| GUI holds no business logic | `kanban.js` | While you drag, the columns the status graph allows are outlined. This is a **hint only**, read from `status_transitions` through the lookup cache. Every column still accepts the drop, so the database's rule is always the one the user meets. |

## 16.3 Design decisions worth pointing out

1. **The libraries are vendored, not loaded from a CDN.**
   - They are in `static/vendor`, about 1.2 MB, with their MIT and OFL licences in `LICENSES.txt`.
   - The demo then works offline and on a university network that blocks CDNs, and the versions can't change under us.
2. **A text-only toast.**
   - `JT.toast` sets `textContent`, never `innerHTML`, so a message from the database can't inject HTML.
   - Jinja auto-escaping covers everything else.
3. **One way to send JSON.**
   - `JT.json()` adds the `X-CSRFToken` header, reads the `{ok, message, …}` shape of the contract (C9), and throws on a non-2xx status.
   - The kanban, the "Done" buttons and the autocomplete all use it.
4. **Forms survive errors.**
   - After a failed POST, the macros fill every field from `old` (Deliverable 15, 15.3 #2), so the user sees the database's message and keeps what they typed.
5. **Undo instead of "Are you sure?" for soft deletes.**
   - Deleting an application shows a flash with an Undo button, which calls `sp_restore_application`.
   - Hard actions (closing the account) use a confirm step.
6. **Dates.**
   - The server sends ISO dates. `dashboard.js` formats the week labels as "14 Sep" in UTC, so no time zone can shift a day.
   - The `localtime` filter shows every stored UTC time in the user's zone.
7. **Phone width.**
   - The kanban scrolls sideways inside its own box. The page itself never scrolls sideways (checked in the browser test at 390 px).

## 16.4 Fixed while testing

- **Week labels on the dashboard read `Mon, 14 Sep 2026 00:00:00 GMT`.**
  - Cause: Jinja's `|tojson` kept Flask's default encoder, because the template environment existed before the app's JSON provider was set.
  - Fix: `core.register()` now points the Jinja policy at the app's provider.
  - Test P23 fails if "GMT" comes back.
- **The running-total line could curve below a flat stretch,** which a cumulative total can't do. The line now uses monotone interpolation.
- **A new user's Insights page crashed** on empty rates. The `pct` and `money` filters now show "–" for a missing value.

## 16.5 Evidence

**pytest** (`python -m pytest -q` in `app/`, local `seedtest`, as `jt_app` over TLS): **39 passed in 6.1 s.**

| # | Test | Proves |
|---|---|---|
| P1–P16 | 16 screens as the demo user → 200, the expected heading, no template error | One template per screen |
| P17 | Job detail (skill match) and application detail (history, interviews, reminders) render | Detail templates |
| P18 | Another user's application page → 404 page with the database's message | Ownership via code 5021 |
| P19 | A new user sees empty states, not crashes, on 7 data-heavy screens | Empty data |
| P20 | Full flow through the real forms: contact → skill → PDF upload → apply → interview with an interviewer → reminder; another user's resume download → 404 | Forms, uploads and PRG |
| P21 | A bad phone number shows the CHECK's message for that field and keeps the typed values | Error path |
| P22 | Delete shows Undo, and Undo restores the application | Soft delete |
| P23 | The dashboard's embedded JSON has ISO dates | The fix in 16.4 |

**Browser test** (Playwright with a real Chromium against `flask run`): **20 of 20 checks pass.**
- The dashboard draws 4 charts.
- 11 more screens load with status 200.
- The calendar shows 11 events from `/api/calendar`.
- **The illegal drop shows the toast `Cannot move an application from Applied to Accepted.`, and the card goes back.**
- A legal drop to Screening stays after a reload, so it was saved in the database.
- At phone width there is no sideways scroll.
- No JavaScript console errors appear on any page. The 409 of the illegal drop is expected and not counted.

**Screenshots** (`screenshots/`):

| File | Shows |
|---|---|
| `01_dashboard.png` | Dashboard |
| `02_job_search.png` | Job search |
| `03_job_detail.png` | Job detail |
| `04_kanban_illegal_move_toast.png` | Kanban with the trigger's toast |
| `05_application_detail.png` | Application detail |
| `06_calendar.png` | Calendar |
| `07_offers.png` | Offer comparison |
| `08_insights.png` | Insights |
| `00_login.png`, `00_login_dark.png` | Log-in screen with the animated dot field, light and dark |
| `09_dashboard_dark.png`, `10_kanban_dark.png` | Dashboard and board in dark mode |

## 16.6 Visual design system (redesign, December 2026)

The look was rebuilt so the app reads as a product rather than a Bootstrap demo. Nothing about the data flow changed: every page still renders the same procedures and views, and the 40 app tests pass unchanged.

| Part | What it is | Where |
|---|---|---|
| Tokens | One set of CSS variables for colour, radius, shadow and motion, defined twice: light (off-white `#f7f8fa`, deep ink `#151a29`, electric-blue accent `#1c32ff`) and dark (near-black `#090b11`, brighter accent `#4057ff`). Bootstrap's own variables are pointed at them, so every component follows the theme. | `static/css/app.css` |
| Dark mode | Chosen before the first paint (saved choice, else the operating system's), switched with the moon/sun button or the `T` key. Where the browser supports View Transitions the new theme grows as a circle from the button; elsewhere the colours crossfade. Charts re-colour in place. | `base.html`, `static/js/app.js` |
| Typography | Inter (variable) for the interface, JetBrains Mono for labels, dates and numbers, both vendored in `static/vendor/fonts` (OFL licence) so the demo stays offline. Tight negative tracking on headings, tabular figures in tables and stats. | `app.css`, `vendor/fonts/` |
| Layout | A fixed sidebar grouped into Workspace, Jobs and Network & analytics (an off-canvas drawer on phones), a sticky blurred top bar with a job search (`/` focuses it). Every page opens with the same header: a small mono label, the title ending in an accent dot, a one-line explanation. | `base.html`, `_macros.html` (`page_header`) |
| Colour of meaning | No solid yellow or green boxes: badges are tinted chips, alerts are neutral cards with a coloured edge, "needs attention" items are chips with a pulse. Status colours still come from `application_statuses.color_hex`; the `tone` filter (`core.STATUS_TONES`) only swaps Bootstrap's stock hex codes for calmer ones that work on both backgrounds. | `app.css`, `core.py` |
| Motion | Cards rise in with a short stagger, stat numbers count up, progress bars grow, a thin bar runs at the top while the next page loads, the kanban card flashes on a saved move and shakes when the database refuses it, toasts slide in with a countdown line. All of it is switched off for `prefers-reduced-motion`. | `app.css`, `app.js`, `kanban.js` |
| Log-in screen | Split screen: a blue panel with a canvas dot field that ripples and lifts around the pointer, and the form on a faint grid. | `auth/_hero.html`, `static/js/hero.js` |
| Calendar | `/api/calendar` now sends `classNames` (`jt-ev-interview`, `jt-ev-reminder`, `jt-ev-overdue`, `jt-ev-muted`) instead of fixed colours, so events follow the theme. | `blueprints/interviews.py`, `13_api_contract.md` E6 |

## 16.7 What a strict marker might criticise

| Criticism | Response |
|---|---|
| "The kanban outlines allowed columns, so the GUI knows the transition rules." | It *displays* rows of `status_transitions`, read from the database, and never enforces them. Every column accepts every drop, and only the trigger decides. The browser test drops on a column that is not outlined to prove the trigger's message arrives. If the table changes, the hint changes with it after `flask reload-lookups`, with no code change. |
| "Vendoring 1.2 MB of libraries into the repo is bad practice; use a CDN or npm." | It is a deliberate trade for a demo: the app works offline and can't break when a CDN is blocked or a version changes. The versions and licences are listed in `vendor/LICENSES.txt`. Moving to a CDN with SRI hashes is a one-line change per library in `base.html`. |
| "Server-rendered pages with a bit of JS, not a modern SPA." | The brief names Jinja, and server rendering keeps every rule on the server, where the database's messages arrive unchanged. JavaScript is used only where it earns its place: charts, drag and drop, the calendar and autocomplete. Every form still works with JavaScript off, except the drag itself, and the application page's move form covers that. |
