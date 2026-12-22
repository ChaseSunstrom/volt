// The site's search: site/gen writes search.json (each page's path p, title t, group g, description
// d and findings s: an anchor, title, prose and the names in its code), read when the dialog first
// opens. site.js loads this then.
const base = new URL(".", import.meta.url).pathname;
let index = null;

// ---------- what matches ----------

// words that say nothing about what's wanted
const SKIP = new Set("a an and are can do does handling how i in is it keyword management my of or statement the to volt what with you".split(" "));

// things with names of two words
const PAIRS = [
  [/\bhash (map|set|table)\b/g, "hash$1"], [/\barray list\b/g, "arraylist"], [/\bpriority queue\b/g, "priorityqueue"],
  [/\bunit test/g, "unittest"], [/\b(package manager|build (tool|system))\b/g, "bolt"], [/\bvs code\b/g, "vscode"],
  [/\b(str|string) to (int|integer|number|float)\b/g, "parse_int"], [/\b(int|integer|number|float) to (str|string)\b/g, "format"],
  [/\bcommand line\b/g, "command-line"], [/\bconst generics?\b/g, "templates"],
];

// what newcomers call things, and what Volt does
const ALSO = {
  arraylist: "vec", vector: "vec", list: "vec",
  dictionary: "map", dict: "map", hashmap: "map", hashtable: "map",
  hashset: "set", queue: "deque", priorityqueue: "heap",
  generic: "template", generics: "template", polymorphism: "trait", interface: "trait", inheritance: "trait",
  lambda: "closure", callback: "closure", switch: "match", case: "match", union: "enum", class: "struct", object: "struct",
  exception: "error", exceptions: "error", throw: "error", raise: "error", result: "error",
  null: "optional", nullable: "optional", none: "optional", maybe: "optional",
  macro: "comptime", macros: "comptime", constexpr: "comptime", reflection: "typeinfo", introspection: "typeinfo",
  gc: "garbage", malloc: "allocator", free: "delete", destructor: "delete", raii: "ownership", borrow: "reference",
  print: "println", printf: "println", log: "println", input: "stdin",
  wasm: "webassembly", browser: "webassembly", embedded: "microcontroller", arduino: "microcontroller", freestanding: "bare",
  coroutine: "async", generator: "async", goroutine: "thread", concurrency: "thread", parallel: "thread", lock: "mutex",
  npm: "dependencies", cargo: "bolt", import: "packages", include: "packages", module: "namespaces", ide: "editors", intellisense: "lsp", vscode: "vs", neovim: "lsp", vim: "lsp",
  csharp: "c#", golang: "go", javascript: "js", typescript: "ts", ffi: "interop", bindings: "interop",
  download: "install", setup: "install", tutorial: "tour", started: "hello", beginner: "tour", example: "hello",
  mutable: "var", immutable: "val", constant: "val", const: "val", variable: "variables",
  cast: "@cast", convert: "@cast", concatenate: "append", concat: "append", join: "append", loop: "for", while: "loop", sizeof: "@sizeof", regex: "text", substring: "slice", sha: "sha256", rand: "random",
  http: "networking", socket: "networking", tcp: "networking", env: "environment", argv: "arguments", stacktrace: "panic", segfault: "safety",
  debugger: "debug", assert: "testing", unittest: "test", performance: "benchmarks", speed: "benchmarks",
};

// a word without the ending that keeps "strings" from finding "string"
const stem = (w) => (w.length > 3 && w.endsWith("s") && !w.endsWith("ss") ? w.slice(0, -1) : w);

function words(query) {
  let q = query.toLowerCase();
  for (const [pair, one] of PAIRS) q = q.replace(pair, one);
  const all = q.match(/[@\w+#]+/g) ?? [];
  const kept = all.filter((w) => !SKIP.has(w));
  return (kept.length ? kept : all).map((w) => {
    const also = ALSO[w] ?? ALSO[stem(w)];
    return { w: stem(w), also: also && also !== w ? also : null };
  });
}

const letter = /[a-z0-9_]/;

// how well text has word: 3 as a word, 2 at a word's start, 1 inside one, 0 not
function has(text, word) {
  let best = 0;
  for (let i = text.indexOf(word); i >= 0; i = text.indexOf(word, i + 1)) {
    if (i > 0 && letter.test(text[i - 1]) && letter.test(word[0])) {
      best = Math.max(best, word.length > 2 ? 1 : 0);
      continue;
    }
    const after = text.slice(i + word.length, i + word.length + 2);
    if (!letter.test(after[0] ?? " ") || /^s\b/.test(after)) return 3;
    best = 2;
  }
  return best;
}

// a finding's score for one word: its title first, then its page's, its prose, its code
function score(word, f, page) {
  const title = has(f.title, word);
  const top = f.id ? 0 : [0, 0, 6, 12][title]; // a page about it, before a section
  if (title && f.name === word) return 60 + top;
  const from = top + [0, 6, 20, 34][title] || [0, 3, 9, 14][has(page.title, word)];
  return from + [0, 1, 3, 6][has(f.text, word)] + [0, 1, 3, 5][has(f.code, word)] + (has(page.about, word) > 1 ? 4 : 0);
}

// the site's own machinery, in the std reference: after everything that programs use
const INNER = /^std\/(bare|softfloat|softint|math_portable|platform)$/;

export function find(pages, query) {
  const ws = words(query);
  if (ws.length === 0) return [];
  const phrase = ws.map((x) => x.w).join(" ");
  const name = ws.map((x) => x.w).join("_"); // read file: read_file
  const hits = [];
  for (const p of pages) {
    const found = [];
    for (const f of p.s) {
      let s = 0;
      let met = 0;
      for (const { w, also } of ws) {
        const one = Math.max(score(w, f, p), also ? score(also, f, p) * 0.8 : 0);
        if (one > 0) met++;
        s += one;
      }
      if (met === 0) continue;
      if (ws.length > 1 && f.name === name) s += 90;
      else if (ws.length > 1 && f.title.includes(phrase)) s += 40;
      else if (ws.length > 1 && f.text.includes(phrase)) s += 10;
      // a finding with only some of the words is worth much less
      s *= (met / ws.length) ** 3;
      if (INNER.test(p.p)) s *= 0.3;
      else if (p.g === "Internals") s *= 0.6;
      else if (p.g === "std reference") s *= 0.85;
      else if (p.g === "Language guide") s *= 1.15;
      found.push({ f, s });
    }
    if (found.length === 0) continue;
    found.sort((a, b) => b.s - a.s);
    hits.push({ page: p, found, best: found[0].s + (found[1]?.s ?? 0) * 0.15 });
  }
  hits.sort((a, b) => b.best - a.best);
  // the long tail of pages that only mention a word somewhere
  const least = (hits[0]?.best ?? 0) * 0.12;
  return hits.filter((h) => h.best >= least).slice(0, 30);
}

// search.json made ready: a page's first finding is its top; lower case to compare
export function prepare(pages) {
  for (const p of pages) {
    p.title = p.t.toLowerCase();
    p.about = p.d.toLowerCase();
    p.s = p.s.map(([id, title, text, code]) => {
      const t = (title || p.t).toLowerCase();
      return { id, show: title || p.t, text: text.toLowerCase(), prose: text, code: code.toLowerCase(), title: t, name: t.split(/::|\./).pop() };
    });
  }
  return pages;
}

// ---------- what's shown ----------

const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

// s with the words marked
function marked(s, ws) {
  const terms = ws.flatMap((x) => [x.w, x.also]).filter((w) => w && w.length > 1);
  if (terms.length === 0) return esc(s);
  const re = new RegExp(`(${terms.map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")})`, "gi");
  return s.split(re).map((part, i) => (i % 2 ? `<mark>${esc(part)}</mark>` : esc(part))).join("");
}

// a line of its prose around the first word found
function excerpt(f, page, ws) {
  const text = f.prose || page.d;
  const low = text.toLowerCase();
  const spots = ws.flatMap((x) => [x.w, x.also]).filter(Boolean).map((w) => low.search(new RegExp(`(?<![a-z0-9_])${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}`))).filter((i) => i >= 0);
  let from = Math.max(0, Math.min(...spots, Infinity) - 50);
  if (!Number.isFinite(from)) from = 0;
  if (from > 0) from = text.indexOf(" ", from) + 1;
  const cut = text.slice(from, from + 150);
  const end = from + 150 < text.length ? cut.lastIndexOf(" ") : cut.length;
  return (from > 0 ? "…" : "") + marked(cut.slice(0, end), ws) + (from + 150 < text.length ? "…" : "");
}

function result(h, ws) {
  const url = `${base}${h.page.p}/`;
  const subs = h.found.filter((x) => x.f.id && x.s >= h.found[0].s * 0.35).slice(0, 4);
  const top = h.found.find((x) => !x.f.id)?.f ?? h.page.s[0];
  const about = subs.length ? "" : `<span class="excerpt">${excerpt(top, h.page, ws)}</span>`;
  // each page's best match: its top, or the part listed first
  const best = (f) => (f === h.found[0].f ? " data-best" : "");
  const inner = subs.map(({ f }) => `<li><a href="${url}#${esc(f.id)}"${best(f)}>${marked(f.show, ws)}<span class="excerpt">${excerpt(f, h.page, ws)}</span></a></li>`).join("");
  return `<li><a href="${url}"${best(top)}>${marked(h.page.t, ws)} <span class="where">${esc(h.page.g)}</span>${about}</a>${inner ? `<ul>${inner}</ul>` : ""}</li>`;
}

// ---------- the dialog ----------

const host = document.querySelector("site-search");
host.insertAdjacentHTML("beforeend", `<dialog aria-label="Search">
<form class="search-field" role="search" method="dialog"><svg class="icon" aria-hidden="true"><use href="#i-search"/></svg>
<input type="text" placeholder="Search the docs and std" aria-label="Search the docs and std" autocomplete="off" autocapitalize="none" spellcheck="false" enterkeyhint="search">
<button class="search-close" type="button">Close</button></form>
<p class="search-status" role="status">Pages, headings and everything in std: try “read a file”, “vec.push” or “generics”.</p>
<ul class="search-results"></ul>
</dialog>`);
const dialog = host.querySelector("dialog");
const input = host.querySelector("input");
const status = host.querySelector(".search-status");
const list = host.querySelector(".search-results");
const hint = status.textContent;

async function run() {
  const query = input.value.trim();
  let hits = [];
  if (query) {
    try {
      index ??= fetch(`${base}search.json`).then((r) => {
        if (!r.ok) throw new Error(r.status);
        return r.json();
      }).then(prepare);
      hits = find(await index, query);
    } catch {
      index = null;
      status.textContent = "The search index didn’t load. Check the connection and try again.";
      list.innerHTML = "";
      return;
    }
    if (input.value.trim() !== query) return; // typed on meanwhile
  }
  const ws = words(query);
  list.innerHTML = hits.map((h) => result(h, ws)).join("");
  list.scrollTop = 0;
  status.textContent = !query ? hint : hits.length === 0 ? `Nothing found for “${query}”. Try one word, or a name from std.` : `${hits.length} page${hits.length === 1 ? "" : "s"}`;
}

export function open() {
  if (dialog.open) return;
  dialog.showModal();
  input.focus();
  input.select();
}
export function toggle() {
  dialog.open ? dialog.close() : open();
}

input.addEventListener("input", run);
host.querySelector(".search-close").addEventListener("click", () => dialog.close());
// Enter goes to the best result (the first page, or the part of it that matched); the arrows go
// through them all
host.querySelector("form").addEventListener("submit", (e) => {
  e.preventDefault();
  list.querySelector("a[data-best]")?.click();
});
dialog.addEventListener("keydown", (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (!step) return;
  e.preventDefault();
  const stops = [input, ...list.querySelectorAll("a")];
  stops[Math.max(0, Math.min(stops.length - 1, stops.indexOf(document.activeElement) + step))].focus();
});
// a result, or a click outside, closes it
dialog.addEventListener("click", (e) => {
  if (e.target === dialog || e.target.closest("a")) dialog.close();
});
// the page at the back button may still have a word typed in
if (input.value) run();
