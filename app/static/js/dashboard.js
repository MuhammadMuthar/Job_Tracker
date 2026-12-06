/* Dashboard charts (Deliverable 16): funnel, applications per week, success by
   source, and the pipeline. The numbers come from sp_dashboard_stats and
   v_success_by_channel, embedded in the page as JSON. */
"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const el = document.getElementById("dashboard-data");
  if (!el) return;
  const d = JSON.parse(el.textContent);
  const blue = "#0d6efd", teal = "#20c997", orange = "#fd7e14";

  // 1. Funnel: how many applications reached each stage, with % of applied.
  new Chart(document.getElementById("chart-funnel"), {
    type: "bar",
    data: {
      labels: d.funnel.map(f => f.stage_label),
      datasets: [{ label: "Applications", data: d.funnel.map(f => f.applications_reached),
                   backgroundColor: ["#0d6efd", "#6610f2", "#fd7e14", "#20c997", "#198754"] }],
    },
    options: {
      indexAxis: "y", maintainAspectRatio: false,
      plugins: { legend: { display: false },
                 tooltip: { callbacks: { afterLabel: c => `${d.funnel[c.dataIndex].pct_of_applied ?? 0}% of applied` } } },
      scales: { x: { beginAtZero: true, ticks: { precision: 0 } } },
    },
  });

  // 2. Applications per week (last 12 weeks), with a running total.
  let running = 0;
  new Chart(document.getElementById("chart-weekly"), {
    data: {
      // week_start is an ISO date ("2026-09-14"); show "14 Sep". Parsed as UTC so no day shift.
      labels: d.weekly.map(w => new Date(w.week_start + "T00:00:00Z").toLocaleDateString(undefined, { day: "numeric", month: "short", timeZone: "UTC" })),
      datasets: [
        { type: "bar", label: "Applications that week", data: d.weekly.map(w => w.applications), backgroundColor: blue },
        { type: "line", label: "Running total", data: d.weekly.map(w => (running += Number(w.applications))),
          borderColor: orange, backgroundColor: orange, cubicInterpolationMode: "monotone", // a total never dips between equal points
          yAxisID: "y2" },
      ],
    },
    options: {
      maintainAspectRatio: false,
      scales: { y: { beginAtZero: true, ticks: { precision: 0 } },
                y2: { position: "right", beginAtZero: true, grid: { drawOnChartArea: false }, ticks: { precision: 0 } } },
    },
  });

  // 3. Success by source (channel): response and interview rate.
  new Chart(document.getElementById("chart-source"), {
    type: "bar",
    data: {
      labels: d.by_channel.map(c => `${c.channel} (${c.applications})`),
      datasets: [
        { label: "Response rate %", data: d.by_channel.map(c => c.response_rate_pct), backgroundColor: blue },
        { label: "Interview rate %", data: d.by_channel.map(c => c.interview_rate_pct), backgroundColor: teal },
      ],
    },
    options: { maintainAspectRatio: false, scales: { y: { beginAtZero: true, max: 100 } } },
  });

  // 4. Pipeline: applications in each status, in the status colours from the database.
  const pipe = d.pipeline.filter(p => p.applications > 0);
  new Chart(document.getElementById("chart-pipeline"), {
    type: "doughnut",
    data: { labels: pipe.map(p => p.status_label),
            datasets: [{ data: pipe.map(p => p.applications), backgroundColor: pipe.map(p => p.color_hex) }] },
    options: { maintainAspectRatio: false, plugins: { legend: { position: "right" } } },
  });
});
