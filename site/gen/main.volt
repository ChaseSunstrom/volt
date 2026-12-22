// The site's generator: the docs (site/src/content/docs, Markdown), the std reference
// (site/src/data/std.json) and the landing page into site/dist, through site/theme's templates
// (std::html), with its stylesheets, scripts and fonts (site/theme/assets) beside them. From the
// repository:
//   voltc run site/gen/*.volt -- [SITE_DIR [OUT_DIR [URL]]]
// URL is where the site will be served (the Pages workflow asks GitHub): every link, asset and
// canonical address follows it, so the pages can't point at a path they aren't under.
use std::io;
use std::fmt;
use std::fs;
use std::html;
use std::json;

// where the site is served when no URL is given
val SITE_URL: str = "https://chasesunstrom.github.io/volt/";
// the site's root as the Markdown writes it (/volt/guide/basics/), whatever the URL's is
val ROOT: str = "/volt/";
val REPO: str = "https://github.com/ChaseSunstrom/volt";

// a page: a doc or a std reference page
struct page {
    path: std::string;        // under the root, no slashes at the ends: guide/basics
    file: std::string;        // its source: under the docs directory (guide/basics.md), or std's (vec.volt)
    section: std::string;     // the docs directory it's in (what the header marks)
    title: std::string;
    description: std::string;
    order: i64 = 1000000;
    group: usize = 0;         // its place in GROUPS
    body: std::string;        // the Markdown after the frontmatter
    reference: bool = false;  // a std reference page: html, headings and found are made already
    html: std::string = {};
    headings: std::vec<heading> = {};
    found: std::vec<finding> = {};
}

// what search finds on a page: its top, a heading's section or a std item
struct finding {
    id: std::string;    // its anchor, or "" for the page's top
    title: std::string;
    text: std::string;  // its prose
    code: std::string;  // the names in its code blocks that the prose doesn't have
}

// where the site is served, and site/theme's templates, read once
struct theme {
    url: std::string;    // with the slash at its end: https://chasesunstrom.github.io/volt/
    base: std::string;   // url's path without it: /volt, or "" at a host's root
    page: std::html::template;     // a docs or std reference page
    landing: std::html::template;  // the landing page
    lost: std::html::template;     // 404.html
    stdref: std::html::template;   // a std reference page's content
    heading: std::html::template;  // an h2 or h3 with its anchor link
    code: std::html::template;     // a code block
    sitemap: std::html::template;
}

fn load_theme(site: str, url: str) -> !theme {
    var full = std::string::from(url);
    if (!url.ends_with("/")) {
        full.push('/');
    }
    // the path after https://host
    val (_, after) = full.as_str().split_once("://") ?? ("", full.as_str());
    val path = after[(after.find("/") ?? 0)..after.len];
    val base = std::string::from(path[0..path.len - 1]);
    return {
        url: move full,
        base: move base,
        page: try read_template(site, "page.html"),
        landing: try read_template(site, "landing.html"),
        lost: try read_template(site, "404.html"),
        stdref: try read_template(site, "stdref.html"),
        heading: try read_template(site, "heading.html"),
        code: try read_template(site, "code.html"),
        sitemap: try read_template(site, "sitemap.xml"),
    };
}

// a template, with the parts it includes ({{include header.html}}) in place
fn read_template(site: str, name: str) -> !std::html::template {
    val src = try with_parts(site, name);
    val t = std::html::template::parse(src.as_str()) catch |e| {
        std::eprintln("site/theme/{}: {}: {}", name, e, std::html::why());
        return e;
    };
    return t;
}

fn with_parts(site: str, name: str) -> !std::string {
    val src = try std::fs::read_file(std::format("{}/theme/{}", site, name).as_str());
    var out: std::string = {};
    var rest = src.as_str();
    loop {
        val (before, after) = rest.split_once("{{include ") ?? break;
        val (part, more) = after.split_once("}}") ?? break;
        out.append(before);
        out.append((try with_parts(site, part)).as_str());
        rest = more;
    }
    out.append(rest);
    return out;
}

// t with d's values, after out's text; a failure is a value the template names and site/gen doesn't
// give it, a bug in one or the other
fn fill(t: std::html::template&, d: std::json::value&, out: std::string&) -> void {
    t.render(d, out) catch |e| {
        std::eprintln("site/theme: {}", std::html::why());
        @panic("a site/theme template names a value site/gen doesn't give it");
    };
}

// the menu's groups, in order: a docs directory and its label (the std reference is std's second)
val GROUPS: (str, str)[9] = {
    ("start", "Start here"),
    ("guide", "Language guide"),
    ("std", "Standard library"),
    ("", "std reference"),
    ("voltc", "voltc"),
    ("bolt", "bolt"),
    ("interop", "Interop"),
    ("editors", "Editors"),
    ("internals", "Internals"),
};
val REFERENCE: usize = 3;

error site_error {
    BROKEN_LINKS,
}

fn main() -> !void {
    val site = std::process::arg(1) ?? "site";
    val out = std::process::arg(2) ?? "site/dist";
    val docs = std::format("{}/src/content/docs", site);
    val th = try load_theme(site, std::process::arg(3) ?? SITE_URL);

    // the docs, grouped and ordered as the menu shows them
    var pages: std::vec<page> = {};
    for (g&, gi) in GROUPS {
        if (gi == REFERENCE) {
            continue;
        }
        val dir = std::format("{}/{}", docs.as_str(), g.0);
        for (f&) in (try std::fs::walk(dir.as_str())).items() {
            if (f.as_str().ends_with(".md")) {
                var p = try read_page(docs.as_str(), f.as_str(), g.0);
                p.group = gi;
                pages.push(move p);
            }
        }
    }
    try std_pages(site, &th, &pages);
    pages.items().sort_by(|| (a: page&, b: page&) -> i32 {
        if (a.group != b.group) {
            return @cast<i32>(a.group) - @cast<i32>(b.group);
        }
        if (a.order != b.order) {
            return @cast<i32>(a.order - b.order);
        }
        return a.path.as_str().cmp(b.path.as_str());
    });

    val dates = file_dates(site);
    // every page's HTML, its last change (for the sitemap) and what search finds on it
    var written: std::vec<(std::string, std::string)> = {};
    var changed: std::vec<std::string> = {};
    var finds: std::vec<std::vec<finding>> = {};
    for (p&, i) in pages.items() {
        var found: std::vec<finding> = {};
        var html = fill_page(&th, &pages, i, &found);
        try write_page(out, p.path.as_str(), html.as_str());
        written.push((copy p.path, move html));
        changed.push(date_of(&dates, either(p.reference, "std/", "site/src/content/docs/"), p.file.as_str()));
        finds.push(move found);
    }
    written.push((std::string::from(""), try landing(site, out, &th, &pages)));
    changed.push(date_of(&dates, "site/theme/", "landing.html"));
    try write_sitemap(&th, out, &written, &changed);
    written.push((std::string::from("404.html"), try lost(out, &th, &pages)));
    try write_search(out, &pages, &finds);
    // for a host's root (a domain of the site's own); under github.io only the user's root is read
    try std::fs::write_file(std::format("{}/robots.txt", out).as_str(), std::format("User-agent: *\nAllow: /\nSitemap: {}sitemap.xml\n", th.url.as_str()).as_str());
    // the files beside the pages, as links name them
    var files = try copy_assets(std::format("{}/theme/assets", site).as_str(), out);
    val made: str[4] = { "404.html", "sitemap.xml", "search.json", "robots.txt" };
    for (f) in made {
        files.push(std::string::from(f));
    }
    val broken = check_links(&th, &written, &files);
    if (broken > 0) {
        std::eprintln("{} broken link(s)", broken);
        return site_error::BROKEN_LINKS;
    }
    std::println("{} pages for {}", written.len, th.url.as_str());
}

// ---------- when each page last changed ----------

// the date of the last commit to each file of the docs, std and the landing page, newest first (as
// git lists them); nothing outside a repository, or in a shallow clone, whose one commit would date
// every file
fn file_dates(site: str) -> std::vec<(std::string, std::string)> {
    var dates: std::vec<(std::string, std::string)> = {};
    val shallow: str[5] = { "git", "-C", site, "rev-parse", "--is-shallow-repository" };
    val s = std::process::capture(shallow, "") catch return dates;
    if (s.code != 0 || s.out.as_str().trim() != "false") {
        return dates;
    }
    val log: str[12] = { "git", "-C", site, "log", "--format=@%cs", "--name-only", "--no-renames", "--", "src/content/docs", "theme/landing.html", "src/samples", "../std" };
    val l = std::process::capture(log, "") catch return dates;
    var date = std::string::from("");
    for (line&) in l.out.as_str().lines().items() {
        val d = line.strip_prefix("@");
        if (d) {
            date = std::string::from(d.trim());
        } else if (line.trim().len > 0) {
            dates.push((std::string::from(line.trim()), copy date));
        }
    }
    return dates;
}

// the date of dir + file's last change, or ""
fn date_of(dates: std::vec<(std::string, std::string)>&, dir: str, file: str) -> std::string {
    for (d&) in dates.items() {
        val rest = d.0.as_str().strip_prefix(dir) ?? continue;
        if (rest == file) {
            return copy d.1;
        }
    }
    return std::string::from("");
}

// sitemap.xml (site/theme/sitemap.xml): every page, in order of URL, with its last change
fn write_sitemap(th: theme&, out: str, pages: std::vec<(std::string, std::string)>&, changed: std::vec<std::string>&) -> !void {
    var urls: std::vec<(std::string, std::string)> = {};
    for (p&, i) in pages.items() {
        urls.push((page_url(th, p.0.as_str()), copy *changed.at(i)));
    }
    urls.items().sort_by(|| (a: (std::string, std::string)&, b: (std::string, std::string)&) -> i32 {
        return a.0.as_str().cmp(b.0.as_str());
    });
    var us = std::json::array();
    for (u&) in urls.items() {
        var x = std::json::object();
        x.set("loc", std::json::string(u.0.as_str()));
        x.set("lastmod", std::json::string(u.1.as_str()));
        us.add(move x);
    }
    var d = std::json::object();
    d.set("urls", move us);
    var xml: std::string = {};
    fill(&th.sitemap, &d, &xml);
    try std::fs::write_file(std::format("{}/sitemap.xml", out).as_str(), xml.as_str());
}

// a page's address
fn page_url(th: theme&, path: str) -> std::string {
    if (path.len == 0) {
        return copy th.url;
    }
    return std::format("{}{}/", th.url.as_str(), path);
}

// a docs file: its frontmatter and body
fn read_page(docs: str, file: str, section: str) -> !page {
    val text = try std::fs::read_file(file);
    // guide/basics.md, with / between its parts on Windows too
    val rel = file[docs.len + 1..file.len].replace("\\", "/");
    var p: page = { path: std::string::from(rel.as_str()[0..rel.len() - 3]), file: std::string::from(rel.as_str()), section: std::string::from(section), title: {}, description: {}, body: {} };
    var body = text.as_str();
    if (body.starts_with("---\n")) {
        val (front, rest) = body[4..body.len].split_once("\n---\n") ?? ("", body);
        for (l&) in front.lines().items() {
            val (key, value) = l.split_once(":") ?? continue;
            val v = unquote(value.trim());
            if (key == "title") {
                p.title = std::string::from(v);
            } else if (key == "description") {
                p.description = std::string::from(v);
            } else if (key.trim() == "order") {
                p.order = v.parse_int() catch 1000000;
            }
        }
        body = rest;
    }
    p.body = std::string::from(body);
    return p;
}

fn unquote(s: str) -> str {
    if (s.len >= 2 && ((s[0] == '"' && s[s.len - 1] == '"') || (s[0] == '\'' && s[s.len - 1] == '\''))) {
        return s[1..s.len - 1];
    }
    return s;
}

// the values every page's head, header and menu show; at is the page's place in pages, if it's one
// of them
fn frame_values(th: theme&, pages: std::vec<page>&, at: usize?) -> std::json::value {
    var d = std::json::object();
    d.set("site_url", std::json::string(th.url.as_str()));
    d.set("base", std::json::string(th.base.as_str()));
    d.set("repo", std::json::string(REPO));
    // the header's section: the page's directory
    var section = std::json::object();
    // the menu: each group's pages, this one current, and this one's group open
    var groups = std::json::array();
    for (g&, gi) in GROUPS {
        var ps = std::json::array();
        var open = false;
        for (p&, i) in pages.items() {
            if (p.group == gi) {
                var x = link(p);
                val here = i == (at ?? pages.len);
                if (here) {
                    open = true;
                    section.set(p.section.as_str(), std::json::boolean(true));
                }
                x.set("current", std::json::boolean(here));
                ps.add(move x);
            }
        }
        var gv = std::json::object();
        gv.set("label", std::json::string(g.1));
        gv.set("open", std::json::boolean(open));
        gv.set("pages", move ps);
        groups.add(move gv);
    }
    d.set("section", move section);
    d.set("groups", move groups);
    return d;
}

// what a page's head says about it to search engines and link previews
fn head_values(d: std::json::value&, head_title: str, title: str, description: str, url: str, og_type: str, jsonld: std::json::value&) -> void {
    d.set("head_title", std::json::string(head_title));
    d.set("title", std::json::string(title));
    d.set("description", std::json::string(description));
    d.set("url", std::json::string(url));
    d.set("og_type", std::json::string(og_type));
    // inside a <script>, where < could end it
    d.set("jsonld", std::json::string(jsonld.text().as_str().replace("<", "\\u003c").as_str()));
}

// one docs page: page.html rendered with its values; what search finds on it goes in found
fn fill_page(th: theme&, pages: std::vec<page>&, at: usize, found: std::vec<finding>&) -> std::string {
    val p = pages.at(at);
    var r: rendered = { html: copy p.html, headings: copy p.headings, found: copy p.found };
    if (!p.reference) {
        r = render_md(p.body.as_str(), th);
    }
    val url = page_url(th, p.path.as_str());
    val group = GROUPS[p.group].1;
    var d = frame_values(th, pages, at);
    // the way here, as search engines show it
    var crumbs = std::json::array();
    crumbs.add(crumb(1, "Volt", th.url.as_str()));
    crumbs.add(crumb(2, group, ""));
    crumbs.add(crumb(3, p.title.as_str(), url.as_str()));
    var ld = std::json::object();
    ld.set("@context", std::json::string("https://schema.org"));
    ld.set("@type", std::json::string("BreadcrumbList"));
    ld.set("itemListElement", move crumbs);
    head_values(&d, std::format("{} | Volt", p.title.as_str()).as_str(), p.title.as_str(), summary(p.description.as_str()).as_str(), url.as_str(), "article", &ld);
    var lede: std::string = {};
    smart_text(p.description.as_str(), ' ', &lede);
    d.set("lede", std::json::string(lede.as_str()));
    d.set("group", std::json::string(group));
    d.set("file", std::json::string(p.file.as_str()));
    d.set("reference", std::json::boolean(p.reference));
    d.set("edit", std::json::string(std::format("{}/{}{}", REPO, either(p.reference, "blob/main/std/", "edit/main/site/src/content/docs/"), p.file.as_str()).as_str()));
    // the Markdown's links under the root go where the site is
    val content = r.html.as_str().replace("href=\"/volt/", std::format("href=\"{}/", th.base.as_str()).as_str());
    d.set("content", std::json::string(content.as_str()));
    d.set("toc", toc(&r.headings));
    if (at > 0) {
        d.set("prev", link(pages.at(at - 1)));
    }
    if (at + 1 < pages.len) {
        d.set("next", link(pages.at(at + 1)));
    }
    var html: std::string = {};
    fill(&th.page, &d, &html);
    *found = copy r.found;
    return html;
}

// a step of a BreadcrumbList; a menu group has no page of its own, so no address
fn crumb(n: i32, name: str, url: str) -> std::json::value {
    var c = std::json::object();
    c.set("@type", std::json::string("ListItem"));
    c.set("position", std::json::number(@cast<f64>(n)));
    c.set("name", std::json::string(name));
    if (url.len > 0) {
        c.set("item", std::json::string(url));
    }
    return c;
}

// a description cut to what search engines show: whole words, up to 160 bytes
fn summary(s: str) -> std::string {
    if (s.len <= 160) {
        return std::string::from(s);
    }
    var end = s[0..157].rfind(" ") ?? 157;
    while (end > 0 && (s[end - 1] == ',' || s[end - 1] == ':' || s[end - 1] == ';')) {
        end -= 1;
    }
    return std::format("{}…", s[0..end]);
}

// 404.html, which the host answers with at any address the site doesn't have
fn lost(out: str, th: theme&, pages: std::vec<page>&) -> !std::string {
    var d = frame_values(th, pages, null);
    var none = std::json::object();
    head_values(&d, "Page not found | Volt", "Page not found", "There's no page at this address on Volt's site.", "", "website", &none);
    d.set("jsonld", std::json::string(""));
    var html: std::string = {};
    fill(&th.lost, &d, &html);
    try std::fs::write_file(std::format("{}/404.html", out).as_str(), html.as_str());
    return html;
}

// what search finds in a page's HTML: its top, then each h2's and h3's section
fn findings(html: str) -> std::vec<finding> {
    var found: std::vec<finding> = {};
    var id: std::string = {};
    var title: std::string = {};
    var rest = html;
    loop {
        val h2 = rest.find("<h2 id=\"") ?? rest.len;
        val h3 = rest.find("<h3 id=\"") ?? rest.len;
        val next = either_len(h2 < h3, h2, h3);
        var f: finding = { id: copy id, title: copy title, text: {}, code: {} };
        // its prose and its code blocks' names apart
        var part = rest[0..next];
        var code: std::string = {};
        loop {
            val (before, after) = part.split_once("<pre") ?? break;
            val (block, more) = after.split_once("</pre>") ?? break;
            // (a block's caption isn't prose)
            val caption = either_len(before.ends_with("</figcaption>"), before.rfind("<figcaption>") ?? before.len, before.len);
            strip_tags(before[0..caption], &f.text);
            space(&f.text);
            strip_tags(block[(block.find(">") ?? 0) + 1..block.len], &code);
            code.push(' ');
            part = more;
        }
        strip_tags(part, &f.text);
        f.text = std::string::from(f.text.as_str().trim());
        code_names(code.as_str(), f.text.as_str(), &f.code);
        found.push(move f);
        if (next == rest.len) {
            break;
        }
        // the heading: its id and text
        val h = rest[next + 8..rest.len];
        val (hid, after) = h.split_once("\"") ?? break;
        val gt = after.find(">") ?? 0;
        val (inner, more) = after[gt + 1..after.len].split_once("</h") ?? break;
        id = std::string::from(hid);
        title.clear();
        strip_tags(inner, &title);
        rest = more[(more.find(">") ?? 0) + 1..more.len];
        // its anchor's #
        val (_, body) = rest.split_once("</div>") ?? ("", rest);
        rest = body;
    }
    return found;
}

// a page to link to: its path and title
fn link(p: page&) -> std::json::value {
    var x = std::json::object();
    x.set("path", std::json::string(p.path.as_str()));
    x.set("title", std::json::string(p.title.as_str()));
    return x;
}

// the table of contents: the h2s with their h3s
fn toc(hs: std::vec<heading>&) -> std::json::value {
    var top = std::json::array();
    for (h&) in hs.items() {
        if (h.depth == 2 || top.len() == 0) {
            top.add(toc_item(h.id.as_str(), h.text.as_str()));
        } else {
            top.at(top.len() - 1).get("subs").add(toc_item(h.id.as_str(), h.text.as_str()));
        }
    }
    return top;
}

// a heading in the table of contents (its text escaped already)
fn toc_item(id: str, text: str) -> std::json::value {
    var x = std::json::object();
    x.set("id", std::json::string(id));
    x.set("text", std::json::string(text));
    x.set("subs", std::json::array());
    return x;
}

fn write_page(out: str, path: str, html: str) -> !void {
    var dir = std::format("{}/{}", out, path);
    if (path.len == 0) {
        dir = std::string::from(out);
    }
    try std::fs::create_dir_all(dir.as_str());
    try std::fs::write_file(std::format("{}/index.html", dir.as_str()).as_str(), html);
}

// site/theme/assets as it is, into out; the paths it copied
fn copy_assets(from: str, out: str) -> !std::vec<std::string> {
    var copied: std::vec<std::string> = {};
    for (f&) in (try std::fs::walk(from)).items() {
        // as links name it: / between its parts (walk joins them with \ on Windows)
        val rel = f.as_str()[from.len + 1..f.len()].replace("\\", "/");
        val to = std::format("{}/{}", out, rel.as_str());
        try std::fs::create_dir_all(std::path::parent(to.as_str()));
        try std::fs::copy_file(f.as_str(), to.as_str());
        copied.push(move rel);
    }
    return copied;
}

// search.json, for search.js: per page its path, title, group and findings, each an anchor, title,
// prose and the names its code has
fn write_search(out: str, pages: std::vec<page>&, finds: std::vec<std::vec<finding>>&) -> !void {
    var all = std::json::array();
    for (p&, i) in pages.items() {
        var fs = std::json::array();
        for (f&) in finds.at(i).items() {
            var x = std::json::array();
            x.add(std::json::string(f.id.as_str()));
            x.add(std::json::string(f.title.as_str()));
            x.add(std::json::string(f.text.as_str()));
            x.add(std::json::string(f.code.as_str()));
            fs.add(move x);
        }
        var entry = std::json::object();
        entry.set("p", std::json::string(p.path.as_str()));
        entry.set("t", std::json::string(p.title.as_str()));
        entry.set("g", std::json::string(GROUPS[p.group].1));
        entry.set("d", std::json::string(p.description.as_str()));
        entry.set("s", move fs);
        all.add(move entry);
    }
    try std::fs::write_file(std::format("{}/search.json", out).as_str(), all.text().as_str());
}

// the names in code (three characters or more) that text and out don't have yet, after out's
fn code_names(code: str, text: str, out: std::string&) -> void {
    var i: usize = 0;
    while (i < code.len) {
        val end = ident_at(code, i) ?? i;
        if (end >= i + 3) {
            val w = code[i..end];
            if (!text.contains(w) && !out.as_str().contains(w)) {
                space(out);
                out.append(w);
            }
        }
        i = either_len(end > i, end, i + 1);
    }
}

fn either_len(c: bool, a: usize, b: usize) -> usize {
    if (c) {
        return a;
    }
    return b;
}

// HTML's text: tags dropped, entities decoded, white space as single spaces, a space at the end of
// a block
fn strip_tags(s: str, out: std::string&) -> void {
    val blocks: str[12] = { "</p", "</li", "</td", "</th", "</div", "</h", "</pre", "<br", "</tr", "</figcaption", "</blockquote", "</dd" };
    var i: usize = 0;
    while (i < s.len) {
        val c = s[i];
        if (c == '<') {
            val end = s[i..s.len].find(">") ?? (s.len - i - 1);
            val tag = s[i..i + end + 1];
            i += end + 1;
            for (b) in blocks {
                if (tag.starts_with(b)) {
                    space(out);
                }
            }
            continue;
        }
        if (c == ' ' || c == '\n' || c == '\t') {
            space(out);
            i += 1;
            continue;
        }
        if (c == '&') {
            val semi = s[i..s.len].find(";") ?? 0;
            if (semi > 0 && semi < 10) {
                val ch = decode_entity(s[i + 1..i + semi]);
                if (ch) {
                    out.push(ch);
                    i += semi + 1;
                    continue;
                }
            }
        }
        out.push(c);
        i += 1;
    }
}

fn space(out: std::string&) -> void {
    val t = out.as_str();
    if (t.len > 0 && t[t.len - 1] != ' ') {
        out.push(' ');
    }
}

// an entity's character: the named ones the generator writes, or &#N; &#xN; below 128
fn decode_entity(e: str) -> u8? {
    val named: (str, u8)[6] = { ("lt", '<'), ("gt", '>'), ("amp", '&'), ("quot", '"'), ("apos", '\''), ("nbsp", ' ') };
    for (n&) in named {
        if (e == n.0) {
            return n.1;
        }
    }
    if (e.len < 2 || e[0] != '#') {
        return null;
    }
    var v: u32 = 0;
    val hex = e[1] == 'x' || e[1] == 'X';
    var start: usize = 1;
    var radix: u32 = 10;
    if (hex) {
        start = 2;
        radix = 16;
    }
    for (c) in e[start..e.len] {
        var d: u32 = 0;
        if (c >= '0' && c <= '9') {
            d = c - '0';
        } else if (hex && c >= 'a' && c <= 'f') {
            d = c - 'a' + 10;
        } else if (hex && c >= 'A' && c <= 'F') {
            d = c - 'A' + 10;
        } else {
            return null;
        }
        v = v * radix + d;
        if (v >= 128) {
            return null;
        }
    }
    return @cast<u8>(v);
}

// every href and src on the pages, and the addresses under the site's own in their heads: a page under
// the root (and an id on it, after a #), a file this build wrote there (not whatever an earlier one
// left in the output directory), or somewhere else (http, mailto); prints each that isn't, and
// returns how many
fn check_links(th: theme&, pages: std::vec<(std::string, std::string)>&, files: std::vec<std::string>&) -> usize {
    var broken: usize = 0;
    val attrs: str[3] = { "href=\"", "src=\"", "content=\"" };
    for (p&) in pages.items() {
        for (a) in attrs {
            var rest = p.1.as_str();
            loop {
                val (_, after) = rest.split_once(a) ?? break;
                val (link, more) = after.split_once("\"") ?? break;
                rest = more;
                if (a == attrs[2] && !link.starts_with(th.url.as_str())) {
                    continue;
                }
                if (!link_ok(th, pages, files, p.1.as_str(), link)) {
                    std::eprintln("/{}: broken link {}", p.0.as_str(), link);
                    broken += 1;
                }
            }
        }
    }
    return broken;
}

fn link_ok(th: theme&, pages: std::vec<(std::string, std::string)>&, files: std::vec<std::string>&, here: str, link: str) -> bool {
    if (link.starts_with("#")) {
        return link.len == 1 || has_id(here, link[1..link.len]);
    }
    var rel = "";
    val own = link.strip_prefix(th.url.as_str());
    if (own) {
        rel = own;
    } else if (link.starts_with("https://") || link.starts_with("http://") || link.starts_with("mailto:")) {
        return true;
    } else {
        val under = link.strip_prefix(th.base.as_str()) ?? return false;
        rel = under.strip_prefix("/") ?? return false;
    }
    var path = rel;
    var frag = "";
    val hash = rel.find("#");
    if (hash) {
        path = rel[0..hash];
        frag = rel[hash + 1..rel.len];
    }
    // a page: its directory, with the slash
    if (path.len == 0 || path.ends_with("/")) {
        val dir = path.strip_suffix("/") ?? path;
        for (p&) in pages.items() {
            if (p.0.as_str() == dir) {
                return frag.len == 0 || has_id(p.1.as_str(), frag);
            }
        }
        return false;
    }
    if (frag.len > 0) {
        return false;
    }
    for (f&) in files.items() {
        if (f.as_str() == path) {
            return true;
        }
    }
    return false;
}

fn has_id(html: str, id: str) -> bool {
    return html.contains(std::format("id=\"{}\"", id).as_str());
}
