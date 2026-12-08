/* Apply in three short steps. Without JavaScript the whole form simply shows at
   once and "Save application" works, so nothing depends on this file. */
"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const form = document.getElementById("apply");
  if (!form) return;
  const steps = [...form.querySelectorAll("[data-step]")];
  const dots = [...form.querySelectorAll("[data-dot]")];
  const back = form.querySelector("[data-back]"), next = form.querySelector("[data-next]");
  const save = form.querySelector("[data-save]"), cancel = form.querySelector("[data-cancel]");
  const review = document.getElementById("review");
  let i = 0;
  form.classList.add("is-stepped");
  form.querySelector(".stepper").hidden = false;

  const text = el => el.tagName === "SELECT" ? el.options[el.selectedIndex].text : el.value.trim();
  const label = id => form.querySelector(`label[for="${id}"]`).textContent.replace("*", "").trim();

  function buildReview() {
    const rows = [["f-resume_id", "Resume"], ["f-channel_id", "Applied through"], ["f-referral_contact_id", "Referred by"],
                  ["f-applied_date", "Applied on"], ["f-priority", "Priority"], ["f-cover_letter", "Cover letter"], ["f-notes", "Notes"]];
    review.replaceChildren();
    rows.forEach(([id, name]) => {
      const el = document.getElementById(id);
      if (!el) return;
      let v = text(el);
      if (!v && id === "f-applied_date") v = "Today";
      if (!v && (id === "f-cover_letter" || id === "f-notes")) v = "None";
      const row = document.createElement("div");
      const dt = document.createElement("dt"), dd = document.createElement("dd");
      dt.textContent = name; dd.textContent = v.length > 140 ? v.slice(0, 140) + "…" : v;
      row.append(dt, dd); review.append(row);
    });
  }

  function show(n) {
    i = Math.max(0, Math.min(steps.length - 1, n));
    steps.forEach((s, k) => { s.hidden = k !== i; });
    dots.forEach((d, k) => { d.classList.toggle("on", k === i); d.classList.toggle("past", k < i); });
    back.hidden = i === 0; next.hidden = i === steps.length - 1; save.hidden = i !== steps.length - 1;
    cancel.hidden = i !== 0;
    if (i === steps.length - 1) buildReview();
    const first = steps[i].querySelector("select, input, textarea, button");
    if (first && n !== 0) first.focus();
  }

  next.addEventListener("click", () => show(i + 1));
  back.addEventListener("click", () => show(i - 1));
  // Enter in a text box moves to the next step instead of saving too early.
  form.addEventListener("keydown", e => {
    if (e.key === "Enter" && e.target.tagName === "INPUT" && i < steps.length - 1) { e.preventDefault(); show(i + 1); }
  });
  show(0);
});
