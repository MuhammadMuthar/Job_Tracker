/* Shared browser helpers. No business rules here: every decision is made by
   the database, and this file only shows its answer. */
"use strict";

const JT = (() => {
  const csrf = () => document.querySelector('meta[name="csrf-token"]').content;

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

  /** Bootstrap toast in the bottom-right corner. kind: success | danger | warning | info */
  function toast(message, kind = "info") {
    const icons = { success: "check-circle", danger: "x-octagon", warning: "exclamation-triangle", info: "info-circle" };
    const el = document.createElement("div");
    el.className = `toast align-items-center text-bg-${kind} border-0`;
    el.setAttribute("role", kind === "danger" ? "alert" : "status");
    el.innerHTML = `<div class="d-flex"><div class="toast-body"><i class="bi bi-${icons[kind] || "info-circle"} me-2"></i></div>
      <button type="button" class="btn-close btn-close-white me-2 m-auto" data-bs-dismiss="toast" aria-label="Close"></button></div>`;
    el.querySelector(".toast-body").append(document.createTextNode(message));   // text, never HTML
    document.getElementById("toasts").append(el);
    const t = new bootstrap.Toast(el, { delay: kind === "danger" ? 7000 : 3500 });
    el.addEventListener("hidden.bs.toast", () => el.remove());
    t.show();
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

  /** Bar chart helper for the insights and market pages. */
  function bar(canvasId, labels, datasets, { horizontal = false, percent = false, stacked = false } = {}) {
    const el = document.getElementById(canvasId);
    if (!el) return null;
    return new Chart(el, {
      type: "bar",
      data: { labels, datasets },
      options: {
        indexAxis: horizontal ? "y" : "x", responsive: true, maintainAspectRatio: false,
        plugins: { legend: { display: datasets.length > 1 }, tooltip: { callbacks: percent ? { label: c => `${c.dataset.label}: ${c.formattedValue}%` } : {} } },
        scales: {
          x: { stacked, beginAtZero: true, ticks: { precision: 0 } },
          y: { stacked, beginAtZero: true, ticks: { precision: 0 } },
        },
      },
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    document.querySelectorAll("input[data-autocomplete]").forEach(autocomplete);
    // <form data-confirm="Delete this?"> asks before submitting (destructive actions only).
    document.querySelectorAll("form[data-confirm]").forEach(f =>
      f.addEventListener("submit", e => { if (!window.confirm(f.dataset.confirm)) e.preventDefault(); }));
    // Bootstrap tooltips
    document.querySelectorAll('[data-bs-toggle="tooltip"]').forEach(el => new bootstrap.Tooltip(el));
    // Re-open the tab named in ?tab= or #tab
    const tab = new URLSearchParams(location.search).get("tab") || location.hash.slice(1);
    if (tab) { const btn = document.querySelector(`[data-bs-target="#tab-${tab}"]`); if (btn) new bootstrap.Tab(btn).show(); }
  });

  return { json, toast, bar };
})();
