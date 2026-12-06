/* Applications board (Deliverable 16). SortableJS moves the card; the DATABASE
   decides whether the move is legal: on drop we call
   POST /api/applications/<id>/status -> sp_change_application_status, and an
   illegal move comes back as 409 with the trigger's own message, shown as a
   toast while the card goes back to where it was. */
"use strict";

document.addEventListener("DOMContentLoaded", () => {
  const board = document.getElementById("kanban");
  if (!board) return;
  const moves = JSON.parse(document.getElementById("kanban-moves").textContent);   // {from: [to, ...]}

  const counter = col => col.closest(".kanban-col").querySelector(".kanban-count");
  const refreshCounts = () => board.querySelectorAll(".kanban-list").forEach(list => {
    counter(list).textContent = list.querySelectorAll(".kanban-card").length;
  });

  board.querySelectorAll(".kanban-list").forEach(list => {
    Sortable.create(list, {
      group: "applications",
      animation: 220,
      easing: "cubic-bezier(.2, .8, .2, 1)",
      ghostClass: "kanban-ghost",
      sort: false,                     // order inside a column comes from the database
      onStart: evt => {
        // A HINT only: outline the columns the status graph allows. Every column
        // still accepts the drop, so the trigger's rule is what the user meets.
        const from = evt.from.dataset.statusId;
        const allowed = new Set((moves[from] || []).map(String));
        board.classList.add("dragging");
        board.querySelectorAll(".kanban-col").forEach(col => {
          const id = col.querySelector(".kanban-list").dataset.statusId;
          col.classList.toggle("allowed", allowed.has(id));
          col.classList.toggle("not-allowed", id !== from && !allowed.has(id));
        });
      },
      onEnd: async evt => {
        board.classList.remove("dragging");
        board.querySelectorAll(".kanban-col").forEach(c => c.classList.remove("allowed", "not-allowed"));
        if (evt.from === evt.to) return;                       // same column: nothing to do
        const card = evt.item;
        const toStatus = Number(evt.to.dataset.statusId);
        card.classList.add("is-saving");
        const { status, body } = await JT.json(`/api/applications/${card.dataset.id}/status`,
                                               { method: "POST", body: { status_id: toStatus } });
        card.classList.remove("is-saving");
        if (status === 200 && body.ok) {
          card.style.setProperty("--card-color", JT.tone(body.application.status_color));
          card.classList.remove("flash-ok"); void card.offsetWidth; card.classList.add("flash-ok");
          JT.toast(`${body.application.company_name}: ${body.application.status_label}`, "success");
        } else {
          // Put the card back exactly where it was, then show the database's message.
          evt.from.insertBefore(card, evt.from.children[evt.oldIndex] || null);
          card.classList.remove("shake"); void card.offsetWidth; card.classList.add("shake");
          JT.toast(body.message || "That move was refused.", status === 409 ? "danger" : "warning");
        }
        refreshCounts();
      },
    });
  });
});
