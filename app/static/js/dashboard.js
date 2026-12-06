/* Dashboard charts (Deliverable 16): funnel, applications per week, success by
   source, and the pipeline. The numbers come from sp_dashboard_stats and
   v_success_by_channel, embedded in the page as JSON. Colours come from the
   theme tokens (JT.series), so the charts follow light and dark mode. */
"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const el = document.getElementById("dashboard-data");
  if (!el) return;
  const d = JSON.parse(el.textContent);
  const c1 = JT.series(1), c2 = JT.series(2), c3 = JT.series(3), c4 = JT.series(4);
  JT.chartDefaults();

  // A vertical gradient under the running-total line.
  const fade = ctx => {
    const { chart } = ctx;
    const area = chart.chartArea;
    if (!area) return "transparent";
    const g = chart.ctx.createLinearGradient(0, area.top, 0, area.bottom);
    const col = JT.css("--jt-c4");
    g.addColorStop(0, col + "33");
    g.addColorStop(1, col + "00");
    return g;
  };

  // 1. Funnel: how many applications reached each stage, with % of applied.
  //    One hue, getting lighter as the funnel narrows.
  new Chart(document.getElementById("chart-funnel"), {
    type: "bar",
    data: {
      labels: d.funnel.map(f => f.stage_label),
      datasets: [{ label: "Applications", data: d.funnel.map(f => f.applications_reached),
                   backgroundColor: ctx => {
                     const a = [1, .78, .58, .42, .3][ctx.dataIndex] ?? .3;
                     return JT.css("--jt-c1") + Math.round(a * 255).toString(16).padStart(2, "0");
                   } }],
    },
    options: {
      indexAxis: "y",
      plugins: { legend: { display: false },
                 tooltip: { callbacks: { afterLabel: c => `${d.funnel[c.dataIndex].pct_of_applied ?? 0}% of applied` } } },
      scales: { x: { beginAtZero: true, ticks: { precision: 0 } }, y: { grid: { display: false } } },
    },
  });

  // 2. Applications per week (last 12 weeks), with a running total.
  let running = 0;
  new Chart(document.getElementById("chart-weekly"), {
    data: {
      // week_start is an ISO date ("2026-09-14"); show "14 Sep". Parsed as UTC so no day shift.
      labels: d.weekly.map(w => new Date(w.week_start + "T00:00:00Z").toLocaleDateString(undefined, { day: "numeric", month: "short", timeZone: "UTC" })),
      datasets: [
        { type: "bar", label: "Applications that week", data: d.weekly.map(w => w.applications), backgroundColor: c1, order: 2 },
        { type: "line", label: "Running total", data: d.weekly.map(w => (running += Number(w.applications))),
          borderColor: c4, backgroundColor: fade, fill: true, pointBackgroundColor: c4,
          cubicInterpolationMode: "monotone", // a total never dips between equal points
          yAxisID: "y2", order: 1 },
      ],
    },
    options: {
      interaction: { mode: "index", intersect: false },
      scales: { x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkipPadding: 12 } },
                y: { beginAtZero: true, ticks: { precision: 0 } },
                y2: { position: "right", beginAtZero: true, grid: { drawOnChartArea: false }, ticks: { precision: 0 } } },
    },
  });

  // 3. Success by source (channel): response and interview rate.
  new Chart(document.getElementById("chart-source"), {
    type: "bar",
    data: {
      labels: d.by_channel.map(c => `${c.channel} (${c.applications})`),
      datasets: [
        { label: "Response rate %", data: d.by_channel.map(c => c.response_rate_pct), backgroundColor: c1 },
        { label: "Interview rate %", data: d.by_channel.map(c => c.interview_rate_pct), backgroundColor: c3 },
      ],
    },
    options: { interaction: { mode: "index", intersect: false },
               scales: { x: { grid: { display: false } }, y: { beginAtZero: true, max: 100, ticks: { callback: v => v + "%" } } } },
  });

  // 4. Pipeline: applications in each status, in the status colours from the database.
  const pipe = d.pipeline.filter(p => p.applications > 0);
  const total = pipe.reduce((s, p) => s + Number(p.applications), 0);
  // Total in the middle of the doughnut.
  const centre = {
    id: "centre",
    afterDraw(chart) {
      const { ctx, chartArea: a } = chart;
      const meta = chart.getDatasetMeta(0);
      if (!meta.data.length) return;
      const { x, y } = meta.data[0];
      ctx.save();
      ctx.textAlign = "center";
      ctx.fillStyle = JT.css("--jt-ink");
      ctx.font = `600 26px ${JT.css("--jt-font")}`;
      ctx.fillText(total, x, y + 4);
      ctx.fillStyle = JT.css("--jt-ink-3");
      ctx.font = `500 10px ${JT.css("--jt-mono")}`;
      ctx.fillText("TOTAL", x, y + 22);
      ctx.restore();
    },
  };
  new Chart(document.getElementById("chart-pipeline"), {
    type: "doughnut",
    data: { labels: pipe.map(p => p.status_label),
            datasets: [{ data: pipe.map(p => p.applications), backgroundColor: pipe.map(p => JT.tone(p.color_hex)),
                         hoverOffset: 6, spacing: 2 }] },
    options: { cutout: "68%", plugins: { legend: { position: "right", align: "center" } } },
    plugins: [centre],
  });
});
