// The website: site/gen, built by the bootstrap compiler, makes every page (the docs under
// site/src/content/docs, a std::FILE page per file in site/src/data/std.json, the landing page and
// 404) for the address it's given, refuses to finish when a link goes nowhere, and loads nothing
// from anywhere else; site/check-live.sh tells a site served where it was made for from one that
// isn't.
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::sync::OnceLock;

const ROOT: &str = env!("CARGO_MANIFEST_DIR");

/// a fresh directory for one test
fn temp(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("volt-site-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// site/gen built once, with the C backend (what the Pages workflow does)
fn generator() -> &'static Path {
    static EXE: OnceLock<PathBuf> = OnceLock::new();
    EXE.get_or_init(|| {
        let exe = temp("gen").join("sitegen");
        let mut srcs: Vec<PathBuf> = std::fs::read_dir(Path::new(ROOT).join("site/gen")).unwrap().map(|e| e.unwrap().path()).collect();
        srcs.sort();
        let b = Command::new(env!("CARGO_BIN_EXE_voltc-bootstrap")).arg("build").args(&srcs).arg("--std").arg(Path::new(ROOT).join("std")).arg("-o").arg(&exe).output().unwrap();
        assert!(b.status.success(), "building site/gen failed:\n{}", String::from_utf8_lossy(&b.stderr));
        exe
    })
}

fn generate(site: &Path, out: &Path) -> Output {
    Command::new(generator()).arg(site).arg(out).output().unwrap()
}

/// the site made for url, in a directory of its own
fn site_for(name: &str, url: &str) -> PathBuf {
    let out = temp(name);
    let r = Command::new(generator()).arg(Path::new(ROOT).join("site")).arg(&out).arg(url).output().unwrap();
    assert!(r.status.success(), "the generator failed:\n{}", String::from_utf8_lossy(&r.stderr));
    out
}

/// the site as it's published, made once
fn dist() -> &'static Path {
    static OUT: OnceLock<PathBuf> = OnceLock::new();
    OUT.get_or_init(|| {
        let out = temp("dist");
        let r = generate(&Path::new(ROOT).join("site"), &out);
        assert!(r.status.success(), "the generator failed:\n{}", String::from_utf8_lossy(&r.stderr));
        out
    })
}

fn read(p: &Path) -> String {
    std::fs::read_to_string(p).unwrap_or_else(|e| panic!("{}: {e}", p.display()))
}

/// every .html file under dir: its path there (guide/basics/index.html) and text
fn html_files(dir: &Path) -> Vec<(String, String)> {
    fn walk(base: &Path, dir: &Path, out: &mut Vec<(String, String)>) {
        for e in std::fs::read_dir(dir).unwrap() {
            let p = e.unwrap().path();
            if p.is_dir() {
                walk(base, &p, out);
            } else if p.extension().is_some_and(|x| x == "html") {
                out.push((p.strip_prefix(base).unwrap().to_string_lossy().replace('\\', "/"), read(&p)));
            }
        }
    }
    let mut out = Vec::new();
    walk(dir, dir, &mut out);
    assert!(out.len() > 60, "only {} pages", out.len());
    out
}

/// the values of an attribute, in order: attr is what's before one, up to its quote
fn values<'a>(html: &'a str, attr: &'a str) -> impl Iterator<Item = &'a str> {
    html.split(attr).skip(1).map(|s| s.split('"').next().unwrap())
}

/// the .md files under dir, as paths relative to base without the extension
fn docs(base: &Path, dir: &Path, out: &mut Vec<String>) {
    for e in std::fs::read_dir(dir).unwrap() {
        let p = e.unwrap().path();
        if p.is_dir() {
            docs(base, &p, out);
        } else if p.extension().is_some_and(|x| x == "md") {
            // (/ between its parts, as the site's paths have them, on Windows too)
            out.push(p.strip_prefix(base).unwrap().with_extension("").to_string_lossy().replace('\\', "/"));
        }
    }
}

fn copy_dir(from: &Path, to: &Path) {
    std::fs::create_dir_all(to).unwrap();
    for e in std::fs::read_dir(from).unwrap() {
        let p = e.unwrap().path();
        let dest = to.join(p.file_name().unwrap());
        if p.is_dir() {
            copy_dir(&p, &dest);
        } else {
            std::fs::copy(&p, &dest).unwrap();
        }
    }
}

#[test]
fn every_page_in_the_sites_frame() {
    let out = dist();
    let mut pages = Vec::new();
    let base = Path::new(ROOT).join("site/src/content/docs");
    docs(&base, &base, &mut pages);
    let std_json = read(&Path::new(ROOT).join("site/src/data/std.json"));
    let mut files: Vec<&str> = std_json.split("\"file\":\"").skip(1).map(|s| s.split(".volt\"").next().unwrap()).collect();
    files.sort();
    files.dedup();
    assert!(files.len() > 20, "std.json lists {} files", files.len());
    pages.extend(files.iter().map(|f| format!("std/{f}")));

    for page in &pages {
        let path = out.join(page).join("index.html");
        let html = std::fs::read_to_string(&path).unwrap_or_else(|_| panic!("no page for {page}"));
        // header with search and theme, the menu with this page current, table of contents, footer
        assert!(!html.contains("name=\"generator\""), "{page} names a generator");
        for part in ["<header class=\"header", "<site-search", "<theme-select", "<nav id=\"_menu\"", "aria-current=\"page\"", "class=\"pagination\"", "/volt/site.js"] {
            assert!(html.contains(part), "{page}: no {part}");
        }
        // (a page of one section has no contents to list)
        for part in ["class=\"page-toc\"", "class=\"page-bar\""] {
            assert_eq!(html.contains(part), html.contains("<h2 id=") && html.contains("class=\"heading"), "{page}: {part}");
        }
        // each code block has its copy button (what an item's signature is in has none)
        let blocks = html.matches("<pre").count() - html.matches("<pre class=\"signature\"").count();
        assert_eq!(html.matches("<button class=\"copy\"").count(), blocks, "{page}: a code block without its copy button");
    }
    for file in ["index.html", "404.html", "search.json", "sitemap.xml", "robots.txt", "favicon.svg", "favicon.ico", "apple-touch-icon.png", "og.png", "site.css", "site.js", "search.js", "landing.css", "current.js"] {
        assert!(out.join(file).is_file(), "no {file}");
    }
    // the sitemap and the search index list every page
    let sitemap = read(&out.join("sitemap.xml"));
    let search = read(&out.join("search.json"));
    for page in &pages {
        assert!(sitemap.contains(&format!("/volt/{page}/</loc>")), "{page} isn't in the sitemap");
        assert!(search.contains(&format!("\"p\":\"{page}\"")), "{page} isn't in the search index");
    }
}

/// what a screen reader and a link to a part of a page go by: one h1, headings that don't skip a
/// level, no id twice, and every id that's referred to there
#[test]
fn pages_are_sound_documents() {
    for (page, html) in html_files(dist()) {
        assert_eq!(html.matches("<h1").count(), 1, "{page}: h1s");
        // (the table of contents' own heading comes after the content's)
        let mut last = 1;
        for h in html.split("<h").skip(1).filter(|h| h.as_bytes()[0].is_ascii_digit() && matches!(h.as_bytes()[1], b' ' | b'>')) {
            let level = h.as_bytes()[0] - b'0';
            assert!(level <= last + 1, "{page}: an h{level} after an h{last}: {}", h.chars().take(80).collect::<String>());
            last = level;
        }
        let mut ids = HashSet::new();
        for id in values(&html, " id=\"") {
            assert!(ids.insert(id), "{page}: the id {id} twice");
        }
        for attr in [" for=\"", "popovertarget=\"", "aria-labelledby=\"", "<use href=\"#"] {
            for id in values(&html, attr) {
                assert!(ids.contains(id), "{page}: {attr}{id}\" names nothing");
            }
        }
        assert_eq!(html.matches("<main id=\"_main\"").count(), 1, "{page}: main");
        assert!(html.contains("<a class=\"skip\" href=\"#_main\">"), "{page}: no skip link");
    }
}

/// every page says where it is, what it's about and how a link to it looks, and the picture it's
/// shared with is there, as big as it says
#[test]
fn heads_describe_the_pages() {
    let out = dist();
    let mut titles = HashSet::new();
    for (page, html) in html_files(out) {
        let head = html.split("</head>").next().unwrap();
        let title = head.split("<title>").nth(1).unwrap().split("</title>").next().unwrap();
        assert!(title.contains("Volt") && titles.insert(title.to_string()), "{page}: the title {title}");
        let description = values(head, "<meta name=\"description\" content=\"").next().unwrap();
        let shown = description.replace("&#39;", "'").replace("&quot;", "'").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").chars().count();
        assert!((10..=160).contains(&shown), "{page}: a description of {shown} characters: {description}");
        if page == "404.html" {
            assert!(head.contains("name=\"robots\" content=\"noindex\"") && !head.contains("canonical"), "404.html asks to be indexed");
            continue;
        }
        let url = format!("https://chasesunstrom.github.io/volt/{}", page.strip_suffix("index.html").unwrap());
        assert_eq!(values(head, "rel=\"canonical\" href=\"").next(), Some(url.as_str()), "{page}");
        assert_eq!(values(head, "property=\"og:url\" content=\"").next(), Some(url.as_str()), "{page}");
        assert_eq!(values(head, "property=\"og:image\" content=\"").next(), Some("https://chasesunstrom.github.io/volt/og.png"), "{page}");
        // the structured data is a script no text in it can end
        let data = head.split("<script type=\"application/ld+json\">").nth(1).unwrap().split("</script>").next().unwrap();
        assert!(data.starts_with('{') && data.ends_with('}') && !data.contains('<'), "{page}: {data}");
    }
    // a PNG's width and height, big-endian, are at 16 and 20
    let png = std::fs::read(out.join("og.png")).unwrap();
    let size = |at: usize| u32::from_be_bytes(png[at..at + 4].try_into().unwrap());
    assert_eq!((size(16), size(20)), (1200, 630), "og.png");
    assert!(read(&out.join("index.html")).contains("og:image:width\" content=\"1200\""));
    // dates are left out where git can't say (a shallow clone); one that's there is a date
    let sitemap = read(&out.join("sitemap.xml"));
    for date in sitemap.split("<lastmod>").skip(1).map(|s| s.split("</lastmod>").next().unwrap()) {
        assert!(date.len() == 10 && date.bytes().enumerate().all(|(i, c)| if i == 4 || i == 7 { c == b'-' } else { c.is_ascii_digit() }), "{date} in the sitemap");
    }
    assert!(read(&out.join("robots.txt")).contains("Sitemap: https://chasesunstrom.github.io/volt/sitemap.xml"));
}

/// the sitemap dates each page by its file's last commit
#[test]
fn the_sitemap_dates_pages() {
    let dir = temp("dated");
    let site = dir.join("site");
    copy_dir(&Path::new(ROOT).join("site/theme"), &site.join("theme"));
    copy_dir(&Path::new(ROOT).join("site/src"), &site.join("src"));
    let git = |date: &str, args: &[&str]| {
        let r = Command::new("git").arg("-C").arg(&dir).args(["-c", "user.name=t", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false"]).args(args).env("GIT_COMMITTER_DATE", date).output().unwrap();
        assert!(r.status.success(), "git {args:?}: {}", String::from_utf8_lossy(&r.stderr));
    };
    git("", &["init", "-q"]);
    for (date, page) in [("2024-01-02T12:00:00Z", "guide/errors.md"), ("2025-03-04T12:00:00Z", "guide/basics.md")] {
        let page = site.join("src/content/docs").join(page);
        std::fs::write(&page, read(&page) + "\nMore.\n").unwrap();
        git(date, &["add", "-A"]);
        git(date, &["commit", "-q", "-m", "pages"]);
    }
    let out = dir.join("dist");
    let r = generate(&site, &out);
    assert!(r.status.success(), "the generator failed:\n{}", String::from_utf8_lossy(&r.stderr));
    let sitemap = read(&out.join("sitemap.xml"));
    for (page, date) in [("guide/errors/", "2024-01-02"), ("guide/basics/", "2025-03-04"), ("", "2024-01-02")] {
        assert!(sitemap.contains(&format!("/volt/{page}</loc><lastmod>{date}</lastmod>")), "/{page} isn't dated {date}");
    }
}

/// fonts, styles and scripts are the site's own: reading it tells no one else
#[test]
fn nothing_is_loaded_from_elsewhere() {
    let out = dist();
    for (page, html) in html_files(out) {
        for tag in ["<link ", "<script ", "<img ", "<iframe ", "<source "] {
            for t in html.split(tag).skip(1).map(|t| t.split('>').next().unwrap()) {
                assert!(!t.contains("//") || t.contains("rel=\"canonical\""), "{page} loads {tag}{t}>");
            }
        }
    }
    for file in ["site.css", "landing.css", "site.js", "search.js", "current.js"] {
        let text = read(&out.join(file)).replace("http://www.w3.org/2000/svg", "");
        assert!(!text.contains("http://") && !text.contains("https://") && !text.contains("@import"), "{file} loads something");
        for url in text.split("url(").skip(1).map(|s| s.split(')').next().unwrap().trim_matches('"')) {
            assert!(out.join(url).is_file(), "{file}: no {url}");
        }
    }
    // the fonts' licence goes where they go
    for font in ["bricolage-grotesque", "jetbrains-mono"] {
        assert!(out.join(format!("fonts/{font}.woff2")).is_file() && read(&out.join(format!("fonts/{font}.OFL.txt"))).contains("SIL OPEN FONT LICENSE"), "{font}");
    }
}

/// links into the repository's files go to files that are there
#[test]
fn links_to_the_repository_are_right() {
    let mut seen = HashSet::new();
    for (page, html) in html_files(dist()) {
        for kind in ["blob", "tree", "edit"] {
            for path in values(&html, &format!("href=\"https://github.com/ChaseSunstrom/volt/{kind}/main/")) {
                let path = path.split('#').next().unwrap();
                if seen.insert(path.to_string()) {
                    let p = Path::new(ROOT).join(path);
                    assert!(if kind == "tree" { p.is_dir() } else { p.is_file() }, "{page} links {kind}/main/{path}, which isn't there");
                }
            }
        }
    }
    assert!(seen.len() > 60, "only {} links", seen.len());
}

/// the pages are made for the address they're given: a repository's new name, or a domain of its own
#[test]
fn links_follow_the_address() {
    for (name, url, base) in [("moved", "https://example.org/other-name", "/other-name/"), ("domain", "https://example.org/", "/")] {
        for (page, html) in html_files(&site_for(name, url)) {
            for link in values(&html, "href=\"").chain(values(&html, "src=\"")).filter(|l| l.starts_with('/')) {
                assert!(link.starts_with(base) && !link.starts_with("/volt/") && !link.starts_with("//"), "{page} for {url} links {link}");
            }
            assert!(!html.contains("chasesunstrom.github.io"), "{page} for {url} names the usual address");
        }
    }
}

/// site/check-live.sh, which the Pages workflow runs on what it deployed, passes a site served where
/// it was made for and fails one that's served somewhere else (as it was when the repository's name
/// changed) or lacks a file
#[cfg(unix)]
#[test]
fn check_live_tells_a_misplaced_site() {
    use std::io::{BufRead, BufReader, Write};
    // what GitHub Pages does with a site under /volt/: files, a directory's index.html, else 404.html
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let host = format!("http://{}", listener.local_addr().unwrap());
    let served = temp("served");
    let dir = served.clone();
    std::thread::spawn(move || {
        for stream in listener.incoming() {
            let (mut stream, dir) = (stream.unwrap(), dir.clone());
            std::thread::spawn(move || {
                let mut lines = BufReader::new(stream.try_clone().unwrap()).lines().map_while(Result::ok);
                let Some(request) = lines.next() else { return };
                for _ in lines.take_while(|l| !l.is_empty()) {}
                let path = request.split(' ').nth(1).unwrap().split('?').next().unwrap();
                let file = path.strip_prefix("/volt/").map(|p| dir.join(if p.is_empty() || p.ends_with('/') { format!("{p}index.html") } else { p.to_string() }));
                let (status, body) = match file.and_then(|f| std::fs::read(f).ok()) {
                    Some(body) => ("200 OK", body),
                    None => ("404 Not Found", std::fs::read(dir.join("404.html")).unwrap()),
                };
                let _ = write!(stream, "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len()).and_then(|_| stream.write_all(&body));
            });
        }
    });
    let check = |build: &str| {
        let r = Command::new("sh").arg(Path::new(ROOT).join("site/check-live.sh")).arg(format!("{host}/volt/")).arg(build).env("NO_PROXY", "127.0.0.1").output().unwrap();
        (r.status.success(), format!("{}{}", String::from_utf8_lossy(&r.stdout), String::from_utf8_lossy(&r.stderr)))
    };

    copy_dir(&site_for("placed", &format!("{host}/volt")), &served);
    std::fs::write(served.join("build.txt"), "1234abc\n").unwrap();
    let (ok, said) = check("1234abc");
    assert!(ok, "a good site failed:\n{said}");

    std::fs::remove_file(served.join("site.css")).unwrap();
    let (ok, said) = check("");
    assert!(!ok && said.contains(&format!("404 {host}/volt/site.css")), "a site without its stylesheet passed:\n{said}");

    copy_dir(&site_for("misplaced", &format!("{host}/volt-bootstrap")), &served);
    let (ok, said) = check("");
    assert!(!ok && said.contains(&format!("404 {host}/volt-bootstrap/site.css")) && said.contains("says it's at"), "a misplaced site passed:\n{said}");
}

#[test]
fn broken_links_fail_the_build() {
    let dir = temp("broken");
    let site = dir.join("site");
    copy_dir(&Path::new(ROOT).join("site/theme"), &site.join("theme"));
    copy_dir(&Path::new(ROOT).join("site/src"), &site.join("src"));
    let page = site.join("src/content/docs/guide/basics.md");
    let mut md = std::fs::read_to_string(&page).unwrap();
    md.push_str("\n[a](/volt/guide/nope/) [b](/volt/guide/basics/#nope) [c](#nope) [d](/elsewhere/) [e](/volt/stale.css) [f](/volt/guide/basics/#variables) [g](/volt/site.css)\n");
    std::fs::write(&page, md).unwrap();
    // a file an earlier build left in the output directory doesn't count
    std::fs::create_dir_all(dir.join("dist")).unwrap();
    std::fs::write(dir.join("dist/stale.css"), "").unwrap();
    let r = generate(&site, &dir.join("dist"));
    // (stage 0 builds the generator, whose stderr stays in the C runtime's text mode on Windows: \r\n)
    let err = String::from_utf8_lossy(&r.stderr).replace("\r\n", "\n");
    assert!(!r.status.success(), "a broken link passed:\n{err}");
    for link in ["/volt/guide/nope/", "/volt/guide/basics/#nope", "#nope", "/elsewhere/", "/volt/stale.css"] {
        assert!(err.contains(&format!("/guide/basics: broken link {link}\n")), "{link} wasn't reported:\n{err}");
    }
    assert!(err.contains("5 broken link(s)"), "{err}");
}

/// the landing page's chart shows each program's Volt (C, clang) and Volt (LLVM) ratios from the
/// benchmarks table, whatever columns the table has
/// Volt in a code block has the colours the VS Code grammar gives it (editors/vscode/tests/grammar):
/// k a keyword or an operator, t a type, f a function, s a string
#[test]
fn volt_code_is_coloured_as_the_editor_does() {
    let site = temp("colours");
    copy_dir(&Path::new(ROOT).join("site"), &site.join("site"));
    let page = site.join("site/src/content/docs/guide/basics.md");
    let code = [
        "fn pick() -> fn(u3) -> i24 {",
        "    val f: fn(i32) -> bool = same;",
        "attach source<i32> -> circle {",
        "<S: geom::source<i32>, F: fn(i32) -> u7, Args: type...>",
        "    val i1 = 3;",
        "    val a = \"half",
        "    val b = r\"half",
        "    val c = 1;",
    ];
    std::fs::write(&page, format!("{}\n```volt ignore\n{}\n```\n", read(&page), code.join("\n"))).unwrap();
    let r = generate(&site.join("site"), &site.join("dist"));
    assert!(r.status.success(), "{}", String::from_utf8_lossy(&r.stderr));
    let html = read(&site.join("dist/guide/basics/index.html"));
    for line in [
        "<span class=\"k\">fn </span><span class=\"f\">pick</span>() <span class=\"k\">-&gt; fn</span>(<span class=\"t\">u3</span>) <span class=\"k\">-&gt; </span><span class=\"t\">i24 </span>{",
        "<span class=\"k\">val </span>f: <span class=\"k\">fn</span>(<span class=\"t\">i32</span>) <span class=\"k\">-&gt; </span><span class=\"t\">bool </span><span class=\"k\">= </span>same;",
        "<span class=\"k\">attach </span><span class=\"t\">source</span><span class=\"k\">&lt;</span><span class=\"t\">i32</span><span class=\"k\">&gt; -&gt; </span><span class=\"t\">circle </span>{",
        "&lt;<span class=\"t\">S</span>: <span class=\"t\">geom::source</span><span class=\"k\">&lt;</span><span class=\"t\">i32</span><span class=\"k\">&gt;</span>, <span class=\"t\">F</span>: <span class=\"k\">fn</span>(<span class=\"t\">i32</span>) <span class=\"k\">-&gt; </span><span class=\"t\">u7</span>, <span class=\"t\">Args</span>: <span class=\"t\">type</span><span class=\"k\">...</span>&gt;",
        "<span class=\"k\">val </span>i1 <span class=\"k\">= </span><span class=\"n\">3</span>;",
        // a string left open ends with its line
        "<span class=\"k\">val </span>a <span class=\"k\">= </span><span class=\"s\">&quot;half</span>",
        "<span class=\"k\">val </span>b <span class=\"k\">= </span><span class=\"s\">r&quot;half</span>",
        "<span class=\"k\">val </span>c <span class=\"k\">= </span><span class=\"n\">1</span>;",
    ] {
        let at = html.rfind("pick</span>").expect("the block");
        assert!(html[at - 60..].contains(line), "no {line}\nin {}", &html[at - 60..(at + 1800).min(html.len())]);
    }
    let _ = std::fs::remove_dir_all(&site);
}

#[test]
fn landing_chart_shows_the_volt_columns() {
    let html = read(&dist().join("index.html"));
    let md = std::fs::read_to_string(Path::new(ROOT).join("site/src/content/docs/internals/benchmarks.md")).unwrap();
    let measured = md.split("<!-- bench:start -->").nth(1).and_then(|s| s.split("<!-- bench:end -->").next()).expect("the measured table");
    let table: Vec<&str> = measured.lines().filter(|l| l.starts_with("| ")).collect();
    let head: Vec<&str> = table[0].split('|').map(str::trim).collect();
    let col = |name: &str| head.iter().position(|h| *h == name).unwrap_or_else(|| panic!("no {name} column"));
    let (c, llvm) = (col("Volt (C, clang)"), col("Volt (LLVM)"));
    let ratio = |cell: &str| cell.split('(').nth(1).and_then(|s| s.split("x)").next()).unwrap_or("").to_string();
    let mut rows = 0;
    for row in table.iter().filter(|l| l.as_bytes()[2].is_ascii_lowercase()) {
        let cells: Vec<&str> = row.split('|').map(str::trim).collect();
        let at = html.find(&format!("role=\"rowheader\">{}</span>", cells[1])).unwrap_or_else(|| panic!("no chart row for {}", cells[1]));
        let shown: Vec<&str> = html[at..].split("<span class=\"num\">").skip(1).take(2).map(|s| s.split('×').next().unwrap()).collect();
        assert_eq!(shown, [ratio(cells[c]), ratio(cells[llvm])], "{}'s bars", cells[1]);
        rows += 1;
    }
    assert!(rows > 20, "only {rows} rows");
}

/// the landing page's "Code that writes code" section links every example on the metaprogramming
/// page (the generator fails on a link to an anchor that isn't there)
#[test]
fn landing_links_each_metaprogramming_example() {
    let html = read(&dist().join("index.html"));
    let md = std::fs::read_to_string(Path::new(ROOT).join("site/src/content/docs/guide/metaprogramming.md")).unwrap();
    let headings: Vec<&str> = md.lines().filter_map(|l| l.strip_prefix("## ")).collect();
    assert!(headings.len() >= 6, "only {} examples", headings.len());
    for h in headings {
        // slug() for a heading of letters, digits and spaces (the page's are)
        let anchor = h.to_lowercase().replace(' ', "-");
        assert!(html.contains(&format!("href=\"/volt/guide/metaprogramming/#{anchor}\"")), "the landing page doesn't link {h}");
    }
}
