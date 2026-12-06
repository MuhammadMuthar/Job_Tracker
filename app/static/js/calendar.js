/* Interview calendar (Deliverable 16): FullCalendar reads /api/calendar, which
   returns interviews (v_interview_calendar) and open reminders (v_reminders). */
"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const el = document.getElementById("calendar");
  if (!el) return;
  const cal = new FullCalendar.Calendar(el, {
    initialView: window.innerWidth < 768 ? "listWeek" : "dayGridMonth",
    headerToolbar: { left: "prev,next today", center: "title", right: "dayGridMonth,timeGridWeek,listMonth" },
    firstDay: 1,
    nowIndicator: true,
    height: "auto",
    dayMaxEvents: 3,
    eventTimeFormat: { hour: "2-digit", minute: "2-digit", hour12: false },
    buttonText: { today: "Today", month: "Month", week: "Week", list: "List" },
    events: { url: "/api/calendar", failure: () => JT.toast("Could not load the calendar.", "danger") },
    eventDidMount: info => {
      const p = info.event.extendedProps;
      const lines = [info.event.title];
      if (p.kind === "interview") lines.push(`${p.mode}${p.interviewers ? " · " + p.interviewers : ""}`, `Outcome: ${p.outcome}`);
      info.el.title = lines.join("\n");
    },
  });
  cal.render();
});
