@echo off
rem Deliverable 17 - Windows Task Scheduler action for the daily fallback (RUN_GUIDE 6.5).
rem Settings are read from ops\housekeeping.env. The output is appended to ops\housekeeping.log.
cd /d "%~dp0.."
"app\.venv\Scripts\python.exe" "ops\call_housekeeping.py" >> "ops\housekeeping.log" 2>&1
