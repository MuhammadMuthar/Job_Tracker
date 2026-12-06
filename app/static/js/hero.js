/* The dot field behind the log-in and sign-up screens: a grid of small squares
   whose brightness follows two slow waves, and lifts around the pointer.
   Pure canvas, no library. Paused when the tab is hidden; static for
   prefers-reduced-motion. */
"use strict";

(() => {
  const canvas = document.getElementById("hero-dots");
  if (!canvas) return;
  const ctx = canvas.getContext("2d");
  const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const GAP = 18, SIZE = 2;
  let w = 0, h = 0, dpr = 1, cols = 0, rows = 0, raf = 0;
  const mouse = { x: -9999, y: -9999, tx: -9999, ty: -9999 };

  function resize() {
    const r = canvas.getBoundingClientRect();
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    w = r.width; h = r.height;
    canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    cols = Math.ceil(w / GAP) + 1; rows = Math.ceil(h / GAP) + 1;
  }

  function frame(t) {
    const time = t / 1000;
    ctx.clearRect(0, 0, w, h);
    mouse.x += (mouse.tx - mouse.x) * .12;
    mouse.y += (mouse.ty - mouse.y) * .12;
    // the wave centre drifts slowly across the lower right
    const cx = w * (.62 + .12 * Math.sin(time * .21)), cy = h * (.58 + .1 * Math.cos(time * .17));
    for (let j = 0; j < rows; j++) {
      for (let i = 0; i < cols; i++) {
        const x = i * GAP, y = j * GAP;
        const d = Math.hypot(x - cx, y - cy);
        const wave = Math.sin(d / 46 - time * 1.4) * .5 + .5;
        const sweep = Math.sin((x + y) / 140 + time * .6) * .5 + .5;
        const md = Math.hypot(x - mouse.x, y - mouse.y);
        const lift = md < 140 ? (1 - md / 140) : 0;
        const fall = Math.max(0, 1 - d / (Math.max(w, h) * .75));     // fade towards the edges
        const a = Math.min(1, (wave * .55 + sweep * .2) * fall * .55 + lift * .6);
        if (a < .04) continue;
        ctx.fillStyle = `rgba(255,255,255,${a.toFixed(3)})`;
        const s = SIZE + lift * 1.5;
        ctx.fillRect(x - s / 2, y - s / 2, s, s);
      }
    }
    if (!still) raf = requestAnimationFrame(frame);
  }

  resize();
  window.addEventListener("resize", () => { resize(); if (still) frame(0); });
  canvas.parentElement.addEventListener("pointermove", e => {
    const r = canvas.getBoundingClientRect();
    mouse.tx = e.clientX - r.left; mouse.ty = e.clientY - r.top;
  });
  canvas.parentElement.addEventListener("pointerleave", () => { mouse.tx = mouse.ty = -9999; });
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) cancelAnimationFrame(raf); else if (!still) raf = requestAnimationFrame(frame);
  });
  if (still) frame(0); else raf = requestAnimationFrame(frame);
})();
