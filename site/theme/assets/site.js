// What every page needs a script for: choosing a theme, opening search, copying code, the menu on a
// narrow screen, and marking where the reader is in the page's contents. Without it the pages read
// the same, in the system's theme.
const root = document.documentElement;
const $$ = (s, at = document) => [...at.querySelectorAll(s)];

// ---------- the theme: the system's, or the one chosen here (kept in volt-theme) ----------

const THEME = "volt-theme";
const theme = () => root.dataset.theme ?? "";

function setTheme(t) {
  if (t) root.dataset.theme = t;
  else delete root.dataset.theme;
  for (const s of $$("theme-select select")) s.value = t;
  // the browser's own bars follow a choice too
  for (const m of $$('meta[name="theme-color"]')) {
    m.dataset.system ??= m.content;
    m.content = t ? (t === "light" ? "#f7f5ff" : "#0c0920") : m.dataset.system;
  }
}

setTheme(theme());
for (const s of $$("theme-select select")) {
  s.addEventListener("change", () => {
    setTheme(s.value);
    try {
      s.value ? localStorage.setItem(THEME, s.value) : localStorage.removeItem(THEME);
    } catch {} // no storage: the choice lasts as long as the page
  });
}
// chosen in another tab
addEventListener("storage", (e) => {
  if (e.key === THEME) setTheme(e.newValue ?? "");
});

// ---------- search: the button, Ctrl or Cmd+K, or / ----------

const searchButton = document.querySelector(".search-open");
const mac = /Mac|iPhone|iPad/.test(navigator.platform);
if (mac) searchButton.querySelector("kbd").textContent = "⌘ K";

const search = () => import("./search.js"); // the dialog comes on first use
searchButton.addEventListener("pointerenter", search, { once: true });
searchButton.addEventListener("click", async () => (await search()).open());
addEventListener("keydown", async (e) => {
  const typing = e.target.closest?.("input, select, textarea, [contenteditable]");
  const command = (e.metaKey || e.ctrlKey) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === "k";
  if (command || (e.key === "/" && !typing && !e.metaKey && !e.ctrlKey && !e.altKey)) {
    e.preventDefault();
    (await search()).toggle();
  }
});

// ---------- the menu ----------

const menu = document.getElementById("_menu");
const main = document.getElementById("_main");
// open over the page on a narrow screen, it's all there is to reach but the header
menu.addEventListener("toggle", (e) => {
  for (const el of $$(".page, body > .layout > main")) el.inert = e.newState === "open";
});
matchMedia("(min-width: 50rem)").addEventListener("change", () => menu.matches(":popover-open") && menu.hidePopover());

// on a docs page it keeps its place, and the groups that were open, from page to page
const MENU = "volt-menu";
const groups = $$("details", menu);
try {
  const was = JSON.parse(sessionStorage.getItem(MENU));
  groups.forEach((d, i) => (d.open ||= !!was?.open[i]));
  menu.scrollTop = was?.top ?? 0;
} catch {}
const here = menu.querySelector("[aria-current]");
if (here && menu.offsetParent) {
  const m = menu.getBoundingClientRect();
  const h = here.getBoundingClientRect();
  if (h.top < m.top || h.bottom > m.bottom) menu.scrollTop += h.top - m.top - m.height / 3;
}
addEventListener("pagehide", () => {
  try {
    sessionStorage.setItem(MENU, JSON.stringify({ open: groups.map((d) => d.open), top: menu.scrollTop }));
  } catch {}
});

// ---------- code: copied, and reached with the keyboard where it scrolls ----------

const said = document.createElement("p"); // what a screen reader hears
said.className = "visually-hidden";
said.setAttribute("role", "status");
document.body.append(said);

for (const b of $$(".copy")) {
  const icon = b.innerHTML;
  let back;
  b.addEventListener("click", async () => {
    let done = true;
    try {
      await navigator.clipboard.writeText(b.parentElement.querySelector("code").textContent);
    } catch {
      done = false;
    }
    b.textContent = said.textContent = done ? "Copied" : "Couldn’t copy";
    b.dataset.done = "";
    clearTimeout(back);
    back = setTimeout(() => {
      b.innerHTML = icon;
      delete b.dataset.done;
      said.textContent = "";
    }, 1600);
  });
}

const scrollers = $$("pre, .table");
const reach = () => {
  // read, then write: one layout for all of them
  const over = scrollers.map((el) => el.scrollWidth > el.clientWidth + 1);
  scrollers.forEach((el, i) => (over[i] ? (el.tabIndex = 0) : el.removeAttribute("tabindex")));
};
new ResizeObserver(reach).observe(main);
document.fonts?.ready.then(reach);

// ---------- where the reader is in the page's contents ----------

const links = new Map();
for (const a of $$(".toc a")) {
  const id = decodeURIComponent(a.hash.slice(1));
  links.set(id, [...(links.get(id) ?? []), a]);
}
if (links.size) {
  const heads = [...links.keys()].map((id) => document.getElementById(id));
  const shown = document.querySelector(".page-bar .here");
  const column = document.querySelector(".page-toc");
  let current;
  let frame = 0;
  const mark = () => {
    frame = 0;
    const line = innerHeight * 0.25;
    // the last heading above a quarter of the window, or the page's last at its end
    let at = heads.findLastIndex((h) => h.getBoundingClientRect().top < line);
    if (innerHeight + scrollY >= root.scrollHeight - 2 && scrollY > 0) {
      const last = heads.findLastIndex((h) => h.getBoundingClientRect().top < innerHeight);
      at = Math.max(at, last);
    }
    const next = at < 0 ? null : heads[at].id;
    if (next === current) return;
    for (const a of links.get(current) ?? []) a.removeAttribute("aria-current");
    for (const a of links.get(next) ?? []) {
      a.setAttribute("aria-current", "true");
      // keep it in sight in a long column
      const c = column.getBoundingClientRect();
      const r = a.getBoundingClientRect();
      if (column.contains(a) && (r.top < c.top + 40 || r.bottom > c.bottom - 40)) column.scrollTop += r.top - c.top - c.height / 2;
    }
    current = next;
    shown.textContent = next ? links.get(next)[0].textContent : "";
  };
  const soon = () => (frame ||= requestAnimationFrame(mark));
  addEventListener("scroll", soon, { passive: true });
  addEventListener("resize", soon);
  mark();

  // the bar's list closes when it's done with
  const bar = document.querySelector(".page-bar");
  bar.addEventListener("click", (e) => {
    if (e.target.closest("a")) bar.open = false;
  });
  addEventListener("click", (e) => {
    if (!bar.contains(e.target)) bar.open = false;
  });
  bar.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && bar.open) {
      bar.open = false;
      bar.querySelector("summary").focus();
    }
  });
}
