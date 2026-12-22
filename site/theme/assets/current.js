// The landing page is one circuit. On load the hero's mark draws itself and its spark lights (CSS,
// under :root[data-intro]). From that spark a trace runs down the page's right edge and into the
// terminal at the end, and scrolling carries a spark along it: whatever it passes comes on
// (headings fill with light, the runtime's breakers switch off, benchmark bars charge, the interop
// network lights up, the first command types itself).
//
// Things are drawn as they end, and only wait (.wait) for the spark once the reader scrolls, and
// only those still below the window then: a page that's printed, captured or read some other way,
// without a scroll, is whole. With reduced motion nothing here runs.
const root = document.documentElement;
const landing = document.querySelector(".landing");

for (const out of landing.querySelectorAll(".stage-out .out")) {
  out.querySelectorAll(".line").forEach((line, i) => line.style.setProperty("--i", i));
}
// once the load sequence has run, switching backends replays only the lines
setTimeout(() => delete root.dataset.intro, 3500);

const smooth = (t) => {
  t = Math.min(1, Math.max(0, t));
  return t * t * (3 - 2 * t);
};
function add(tag, cls, parent, attributes = {}) {
  const e = document.createElementNS("http://www.w3.org/2000/svg", tag);
  e.setAttribute("class", cls);
  for (const [k, v] of Object.entries(attributes)) e.setAttribute(k, v);
  parent.append(e);
  return e;
}

if (matchMedia("(prefers-reduced-motion: no-preference)").matches) {
  root.dataset.motion = "";

  const svg = add("svg", "current", landing, { "aria-hidden": "true" });
  const track = add("path", "track", svg);
  const taps = add("g", "taps", svg);
  const lit = add("path", "lit", svg);
  const tail = add("path", "tail", svg);
  const spark = add("circle", "spark", svg, { r: 4.5 });
  const lamps = [...landing.querySelectorAll(".charge, .breakers li, .chart-row, .network, .shell")];
  const passed = new Set(); // what the spark has turned on

  let pts = []; // the trace's corners, in the landing page's coordinates
  let total = 0; // and its length
  let pageTop = 0; // the landing page's top, in the document
  let start = 0; // the trace's height at its start, and at its end
  let end = 0;
  let stops = []; // what's still to pass: an element, the height it's at and its tap
  let cur = 0; // how far along the spark is, and where it's going
  let goal = 0;
  let frame = 0;
  let last = 0;
  let scrolled = false;

  // the length along the trace at which it first reaches height y; a level run counts once y is
  // past it, so the spark crosses it in one go
  function lengthAt(y) {
    let len = 0;
    for (let i = 1; i < pts.length; i++) {
      const [x0, y0] = pts[i - 1];
      const [x1, y1] = pts[i];
      const seg = Math.hypot(x1 - x0, y1 - y0);
      if (y1 === y0) {
        if (y < y0 + 2) return len;
      } else if (y < y1) {
        return len + (seg * Math.max(0, y - y0)) / (y1 - y0);
      }
      len += seg;
    }
    return len;
  }

  function pointAt(len) {
    for (let i = 1; i < pts.length; i++) {
      const [x0, y0] = pts[i - 1];
      const [x1, y1] = pts[i];
      const seg = Math.hypot(x1 - x0, y1 - y0);
      if (len <= seg) return [x0 + ((x1 - x0) * len) / (seg || 1), y0 + ((y1 - y0) * len) / (seg || 1)];
      len -= seg;
    }
    return pts[pts.length - 1];
  }

  function layout() {
    const box = landing.getBoundingClientRect();
    pageTop = box.top + scrollY;
    const at = (el) => {
      const r = el.getBoundingClientRect();
      return { left: r.left - box.left, right: r.right - box.left, top: r.top - box.top, width: r.width, height: r.height };
    };

    // the trace leaves the mark's spark, runs out to the right margin, down it, and into the
    // terminal; on a screen too narrow for the mark, it comes down from the header
    const right = box.width - parseFloat(getComputedStyle(landing.querySelector(".hero")).paddingRight);
    const rail = right + Math.min(32, (box.width - right) / 2);
    const shell = at(landing.querySelector(".shell"));
    const ey = shell.top + 30;
    const mark = at(landing.querySelector(".hero-mark"));
    if (mark.width > 0) {
      const k = mark.width / 100; // its viewBox is 0 22 100 56, the spark's right edge at (96.5, 32)
      const sx = mark.left + 96.5 * k;
      const sy = mark.top + 10 * k;
      const c = Math.min(14, (rail - sx) / 2);
      pts = [[sx, sy], [rail - c, sy], [rail, sy + c], [rail, ey - 14], [rail - 14, ey], [shell.right, ey]];
    } else {
      pts = [[rail, 0], [rail, ey - 6], [rail - 6, ey], [shell.right, ey]];
    }
    start = pts[0][1];
    end = ey;
    total = pts.slice(1).reduce((n, p, i) => n + Math.hypot(p[0] - pts[i][0], p[1] - pts[i][1]), 0);
    // what the spark turns on as it passes
    stops = lamps.map((el) => {
      const r = at(el);
      return { el, y: Math.min(r.top + Math.min(r.height / 2, 48), ey), right: r.right };
    });

    const d = "M" + pts.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join(" L");
    for (const p of [track, lit, tail]) p.setAttribute("d", d);
    // each breaker's tap off the trace
    taps.replaceChildren();
    for (const s of stops) {
      if (!s.el.matches(".breakers li")) continue;
      s.tap = add("g", passed.has(s.el) ? "tap lit" : "tap", taps);
      add("line", "", s.tap, { x1: rail, x2: s.right, y1: s.y, y2: s.y });
      add("circle", "", s.tap, { cx: rail, cy: s.y, r: 3.5 });
    }
    stops = stops.filter((s) => !passed.has(s.el)).sort((a, b) => a.y - b.y);
    aim();
    cur = Math.min(cur, total);
    draw();
  }

  // where the spark should be: on the mark at the top of the page, then a little below the middle
  // of the window as it scrolls, and at the trace's end by the bottom of the page
  function aim() {
    const vh = innerHeight;
    const s = scrollY;
    const from = start + pageTop;
    let v = from + (0.6 * vh - from) * smooth(s / (0.6 * vh));
    const most = root.scrollHeight - vh;
    const atEnd = end + pageTop + 4 - most;
    // over the last window's worth of scrolling, or all of it on a page that's barely taller than the window
    if (s > 0 && atEnd > v) v += (atEnd - v) * smooth(1 - (most - s) / Math.max(1, Math.min(vh, most)));
    goal = lengthAt(s - pageTop + v);
  }

  function draw() {
    lit.style.strokeDasharray = `${cur} ${total + 1}`;
    const t = Math.min(cur, 90);
    tail.style.strokeDasharray = `0 ${cur - t} ${t} ${total + 1}`;
    const [x, y] = pointAt(cur);
    spark.setAttribute("cx", x.toFixed(1));
    spark.setAttribute("cy", y.toFixed(1));
    spark.style.opacity = cur > 3 ? "1" : "0";
    while (stops.length && stops[0].y <= y + 1) {
      const s = stops.shift();
      passed.add(s.el);
      // (what was in the window before the first scroll is on already)
      if (s.el.classList.replace("wait", "on")) s.el.addEventListener("animationend", (e) => e.target === s.el && s.el.matches(".charge") && s.el.classList.remove("on"));
      s.tap?.classList.add("lit");
    }
  }

  function tick(t) {
    const dt = last ? Math.min(64, t - last) : 16;
    last = t;
    cur += (goal - cur) * (1 - Math.exp(-dt / 110));
    if (Math.abs(goal - cur) < 0.5) cur = goal;
    draw();
    frame = cur === goal ? 0 : requestAnimationFrame(tick);
    if (!frame) last = 0;
  }

  function kick() {
    aim();
    if (!frame) frame = requestAnimationFrame(tick);
  }

  addEventListener("scroll", () => {
    if (!scrolled) {
      scrolled = true;
      for (const s of stops) {
        if (s.el.getBoundingClientRect().top > innerHeight) s.el.classList.add("wait");
      }
    }
    kick();
  }, { passive: true });
  addEventListener("beforeprint", () => {
    for (const el of lamps) el.classList.remove("wait", "on");
  });

  layout();
  new ResizeObserver(() => {
    layout();
    if (scrolled) kick();
  }).observe(landing);
}
