/* Shared browser helpers. No business rules here: every decision is made by
   the database, and this file only shows its answer. It also runs the UI
   polish: theme switch, entrance stagger, count-up numbers, chart theme. */
"use strict";

const JT = (() => {
  const csrf = () => document.querySelector('meta[name="csrf-token"]').content;
  const reduceMotion = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  /** Current value of a CSS custom property (theme token). */
  const css = name => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

  /** Status colour from the database -> UI palette (same map as core.STATUS_TONES). */
  let tones = {};
  try { tones = JSON.parse(document.getElementById("jt-tones").textContent) || {}; } catch (e) { tones = {}; }
  const tone = hex => (hex && tones[String(hex).toLowerCase()]) || hex || css("--jt-ink-3");

  /** POST/GET JSON with the CSRF header (13.1 C9, C10). Resolves to {status, body}. */
  async function json(url, { method = "GET", body } = {}) {
    const res = await fetch(url, {
      method,
      headers: { "Content-Type": "application/json", "X-CSRFToken": csrf(), "Accept": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
      credentials: "same-origin",
    });
    let data = {};
    try { data = await res.json(); } catch (e) { data = { ok: false, message: "Unexpected answer from the server." }; }
    return { status: res.status, body: data };
  }

  /** Toast in the bottom-right corner. kind: success | danger | warning | info */
  function toast(message, kind = "info") {
    const icons = { success: "check-circle-fill", danger: "x-octagon-fill", warning: "exclamation-triangle-fill", info: "info-circle-fill" };
    const delay = kind === "danger" ? 7000 : 3500;
    const el = document.createElement("div");
    el.className = `toast jt-toast-${kind}`;
    el.setAttribute("role", kind === "danger" ? "alert" : "status");
    el.style.setProperty("--d", `${delay}ms`);
    el.innerHTML = `<div class="d-flex"><div class="toast-body"><i class="bi bi-${icons[kind] || icons.info}"></i><span></span></div>
      <button type="button" class="btn-close me-2 m-auto" data-bs-dismiss="toast" aria-label="Close"></button></div><div class="progress-line"></div>`;
    el.querySelector(".toast-body span").append(document.createTextNode(message));   // text, never HTML
    document.getElementById("toasts").append(el);
    const t = new bootstrap.Toast(el, { delay });
    el.addEventListener("hidden.bs.toast", () => el.remove());
    t.show();
  }

  /** Our own confirm box (a <dialog>: focus is trapped, Esc cancels). Resolves true for "Yes". */
  function confirmDialog(message, okLabel = "Yes, delete") {
    return new Promise(resolve => {
      const d = document.createElement("dialog");
      d.className = "jt-confirm";
      d.setAttribute("aria-labelledby", "jt-confirm-msg");
      d.innerHTML = `<p id="jt-confirm-msg"></p><div class="actions"><button type="button" class="btn btn-outline-secondary" data-no>Cancel</button><button type="button" class="btn btn-danger" data-yes></button></div>`;
      d.querySelector("p").textContent = message;
      d.querySelector("[data-yes]").textContent = okLabel;
      const finish = yes => { d.close(); d.remove(); resolve(yes); };
      d.querySelector("[data-no]").addEventListener("click", () => finish(false));
      d.querySelector("[data-yes]").addEventListener("click", () => finish(true));
      d.addEventListener("cancel", e => { e.preventDefault(); finish(false); });
      d.addEventListener("click", e => { if (e.target === d) finish(false); });
      document.body.append(d);
      d.showModal();
      d.querySelector("[data-no]").focus();               // the safe choice has focus
    });
  }

  /** <input data-autocomplete="/api/skills" data-target="skill_id">: fills a hidden id field. */
  function autocomplete(input) {
    const hidden = input.form.querySelector(`input[name="${input.dataset.target}"]`);
    const list = document.createElement("datalist");
    list.id = `${input.name || input.dataset.target}-options`;
    input.after(list);
    input.setAttribute("list", list.id);
    input.setAttribute("autocomplete", "off");
    let timer, options = [];
    input.addEventListener("input", () => {
      const hit = options.find(o => o.text === input.value);
      hidden.value = hit ? hit.id : "";
      clearTimeout(timer);
      if (hit || input.value.trim().length < 1) return;
      timer = setTimeout(async () => {
        const { body } = await json(`${input.dataset.autocomplete}?q=${encodeURIComponent(input.value.trim())}`);
        options = Array.isArray(body) ? body : [];
        list.replaceChildren(...options.map(o => Object.assign(document.createElement("option"), { value: o.text })));
      }, 180);
    });
  }

  /* ------------------------------------------------------------------ charts */
  /** Series colours as functions, so they re-resolve when the theme changes. */
  const series = n => () => css(`--jt-c${n}`);

  function chartDefaults() {
    if (!window.Chart) return;
    const d = Chart.defaults;
    d.font.family = css("--jt-font") || "Inter, sans-serif";
    d.font.size = 12;
    d.color = css("--jt-ink-2");
    d.borderColor = css("--jt-border");
    d.animation.duration = reduceMotion() ? 0 : 900;
    d.animation.easing = "easeOutQuart";
    d.maintainAspectRatio = false;
    d.plugins.legend.position = "bottom";
    d.plugins.legend.align = "start";
    d.plugins.legend.labels.usePointStyle = true;
    d.plugins.legend.labels.pointStyle = "rectRounded";
    d.plugins.legend.labels.boxWidth = 8;
    d.plugins.legend.labels.boxHeight = 8;
    d.plugins.legend.labels.padding = 16;
    d.plugins.legend.labels.color = css("--jt-ink-2");
    const t = d.plugins.tooltip;
    t.backgroundColor = css("--jt-ink");
    t.titleColor = css("--jt-bg");
    t.bodyColor = css("--jt-bg");
    t.borderWidth = 0;
    t.padding = 10;
    t.cornerRadius = 8;
    t.boxPadding = 4;
    t.usePointStyle = true;
    t.titleFont = { weight: "600" };
    d.elements.bar.borderRadius = 4;
    d.elements.bar.borderSkipped = "start";
    d.elements.line.borderWidth = 2;
    d.elements.point.radius = 0;
    d.elements.point.hoverRadius = 4;
    d.elements.arc.borderWidth = 2;
    d.elements.arc.borderColor = css("--jt-surface");
    d.datasets.bar.maxBarThickness = 28;
    d.datasets.bar.categoryPercentage = .7;
    d.scale.grid.color = css("--jt-grid-line");
    d.scale.grid.tickColor = "transparent";
    d.scale.border.display = false;
    d.scale.ticks.color = css("--jt-ink-3");
    d.scale.ticks.padding = 8;
  }

  /** Re-theme every chart on the page (after a light/dark switch). */
  function rethemeCharts() {
    if (!window.Chart) return;
    chartDefaults();
    Object.values(Chart.instances).forEach(c => {
      ["x", "y", "y2"].forEach(k => {
        const s = c.options.scales && c.options.scales[k];
        if (s) { s.grid.color = css("--jt-grid-line"); s.ticks.color = css("--jt-ink-3"); }
      });
      if (c.options.plugins && c.options.plugins.legend) c.options.plugins.legend.labels.color = css("--jt-ink-2");
      c.data.datasets.forEach(ds => { if (c.config.type === "doughnut") ds.borderColor = css("--jt-surface"); });
      c.update("none");
    });
  }

  /** Bar chart helper for the insights and market pages. */
  function bar(canvasId, labels, datasets, { horizontal = false, percent = false, stacked = false } = {}) {
    const el = document.getElementById(canvasId);
    if (!el) return null;
    chartDefaults();
    return new Chart(el, {
      type: "bar",
      data: { labels, datasets },
      options: {
        indexAxis: horizontal ? "y" : "x", responsive: true, maintainAspectRatio: false,
        plugins: { legend: { display: datasets.length > 1 }, tooltip: { callbacks: percent ? { label: c => `${c.dataset.label}: ${c.formattedValue}%` } : {} } },
        scales: {
          x: { stacked, beginAtZero: true, ticks: { precision: 0 }, grid: { display: horizontal } },
          y: { stacked, beginAtZero: true, ticks: { precision: 0 }, grid: { display: !horizontal } },
        },
      },
    });
  }

  /* ------------------------------------------------------------------- theme */
  function setTheme(next, origin) {
    const root = document.documentElement;
    const apply = () => {
      root.setAttribute("data-bs-theme", next);
      try { localStorage.setItem("jt-theme", next); } catch (e) { /* private mode */ }
      rethemeCharts();
    };
    if (reduceMotion()) { apply(); return; }
    if (document.startViewTransition && origin) {
      // A circle grows from the button that was pressed.
      const r = origin.getBoundingClientRect();
      const x = r.left + r.width / 2, y = r.top + r.height / 2;
      const end = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
      const vt = document.startViewTransition(apply);
      vt.ready.then(() => root.animate(
        { clipPath: [`circle(0px at ${x}px ${y}px)`, `circle(${end}px at ${x}px ${y}px)`] },
        { duration: 560, easing: "cubic-bezier(.2,.8,.2,1)", pseudoElement: "::view-transition-new(root)" },
      )).catch(() => {});
      return;
    }
    root.classList.add("theme-anim");
    apply();
    setTimeout(() => root.classList.remove("theme-anim"), 320);
  }
  const toggleTheme = btn => setTheme(document.documentElement.getAttribute("data-bs-theme") === "dark" ? "light" : "dark", btn);

  /* ------------------------------------------------------------ motion helpers */
  /** Give cards and rows an index, so CSS can stagger their entrance. */
  function stagger() {
    const groups = [".jt-content .card, .jt-content .kanban-col", ".job-row"];
    groups.forEach(sel => document.querySelectorAll(sel).forEach((el, i) => el.style.setProperty("--i", Math.min(i, 14))));
  }

  /** Numbers in [data-count] roll up from 0 to their value, keeping prefix and suffix ("57%", "$ 1,200"). */
  function countUp() {
    document.querySelectorAll("[data-count]").forEach(el => {
      const raw = el.textContent.trim();
      const m = raw.match(/^([^\d-]*)(-?[\d,]+(?:\.\d+)?)(.*)$/);
      if (!m || reduceMotion()) return;
      const [, pre, num, post] = m;
      const target = parseFloat(num.replace(/,/g, ""));
      const decimals = (num.split(".")[1] || "").length;
      if (!isFinite(target) || target === 0) return;
      const fmt = v => pre + v.toLocaleString("en-US", { minimumFractionDigits: decimals, maximumFractionDigits: decimals }) + post;
      const t0 = performance.now(), dur = 900;
      el.textContent = fmt(0);
      const step = now => {
        const p = Math.min(1, (now - t0) / dur);
        const e = 1 - Math.pow(1 - p, 4);
        el.textContent = fmt(target * e);
        if (p < 1) requestAnimationFrame(step); else el.textContent = raw;
      };
      requestAnimationFrame(step);
    });
  }

  /** Thin bar at the top while the next page loads. */
  function progress() {
    const bar = document.getElementById("jt-progress");
    if (!bar) return;
    const wait = document.getElementById("jt-wait");
    let waitTimer;
    // After 1 s of waiting, Pip shows up with a "still loading" note. Faster pages never see it.
    const start = () => {
      bar.classList.remove("run"); void bar.offsetWidth; bar.classList.add("run");
      clearTimeout(waitTimer);
      if (wait) waitTimer = setTimeout(() => wait.classList.add("show"), 1000);
    };
    document.addEventListener("click", e => {
      const a = e.target.closest("a[href]");
      if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || a.target === "_blank" || a.hasAttribute("download")) return;
      const url = new URL(a.href, location.href);
      if (url.origin !== location.origin || url.hash && url.pathname === location.pathname) return;
      if (a.dataset.bsToggle) return;
      start();
    });
    document.addEventListener("submit", e => { if (!e.defaultPrevented && !e.target.hasAttribute("data-confirm")) start(); });
    window.addEventListener("pageshow", () => { bar.classList.remove("run"); clearTimeout(waitTimer); if (wait) wait.classList.remove("show"); });
  }

  document.addEventListener("DOMContentLoaded", () => {
    document.querySelectorAll("input[data-autocomplete]").forEach(autocomplete);
    // <form data-confirm="Delete this?"> asks before submitting (destructive actions only).
    document.querySelectorAll("form[data-confirm]").forEach(f =>
      f.addEventListener("submit", e => {
        if (f.dataset.confirmed) return;                // second pass, after "Yes"
        e.preventDefault();
        confirmDialog(f.dataset.confirm, f.dataset.confirmOk).then(yes => {
          if (!yes) return;
          f.dataset.confirmed = "1";
          f.requestSubmit(e.submitter || undefined);
        });
      }));
    // Bootstrap tooltips
    document.querySelectorAll('[data-bs-toggle="tooltip"]').forEach(el => new bootstrap.Tooltip(el));
    // Re-open the tab named in ?tab= or #tab
    const tab = new URLSearchParams(location.search).get("tab") || location.hash.slice(1);
    if (tab) { const btn = document.querySelector(`[data-bs-target="#tab-${tab}"]`); if (btn) new bootstrap.Tab(btn).show(); }

    document.querySelectorAll("[data-dismiss-flash]").forEach(b => b.addEventListener("click", () => b.closest(".jt-flash").remove()));
    document.querySelectorAll("[data-theme-toggle]").forEach(b => b.addEventListener("click", () => toggleTheme(b)));
    // Keyboard: "/" focuses the job search, "t" switches the theme (not while typing).
    document.addEventListener("keydown", e => {
      const typing = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName) || document.activeElement.isContentEditable;
      if (typing || e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === "/") { const s = document.getElementById("jt-global-search"); if (s) { e.preventDefault(); s.focus(); s.select(); } }
      if (e.key === "t" || e.key === "T") toggleTheme(document.querySelector("[data-theme-toggle]"));
    });
    // Follow the operating system when the user has not chosen a theme.
    matchMedia("(prefers-color-scheme: dark)").addEventListener("change", e => {
      let saved = null; try { saved = localStorage.getItem("jt-theme"); } catch (err) {}
      if (!saved) { document.documentElement.setAttribute("data-bs-theme", e.matches ? "dark" : "light"); rethemeCharts(); }
    });

    stagger();
    countUp();
    progress();
    chartDefaults();
  });

  return { json, toast, confirmDialog, bar, css, tone, series, chartDefaults };
})();

/* Today: greeting and date from the browser's own clock, so it is right in any time zone */
document.addEventListener("DOMContentLoaded", function () {
  var h = document.querySelector("[data-local-hello]");
  var d = document.querySelector("[data-local-date]");
  var now = new Date();
  if (h) { var n = now.getHours(); h.textContent = n < 12 ? "Good morning" : n < 18 ? "Good afternoon" : "Good evening"; }
  if (d) { d.textContent = now.toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long" }); }
});
