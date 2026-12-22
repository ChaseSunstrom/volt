// The landing page: site/theme/landing.html with what changes filled in: the code samples from
// site/src/samples and their `// expect:` output, what voltc writes for the hero program, and the
// benchmark chart from the table in internals/benchmarks.md.
use std::fmt;
use std::html;
use std::json;

val HEAD_TITLE: str = "Volt: a systems language that shows its work";
val DESCRIPTION: str = "Volt is a compiled systems language with no runtime: ownership, errors as values, templates and comptime, built as readable C or through LLVM.";

struct sample {
    code: std::string;
    output: std::vec<std::string>;
}

// a sample program: its code without the expect lines, and those lines' text
fn read_sample(path: str) -> !sample {
    val src = try std::fs::read_file(path);
    var s: sample = { code: {}, output: {} };
    var first = true;
    for (l&) in src.as_str().trim_end().lines().items() {
        val e = l.strip_prefix("// expect:");
        if (e) {
            s.output.push(std::string::from(e.trim()));
            continue;
        }
        if (!first) {
            s.code.push('\n');
        }
        s.code.append(*l);
        first = false;
    }
    val trimmed = std::string::from(s.code.as_str().trim_end());
    s.code = move trimmed;
    return s;
}

fn landing(site: str, out: str, th: theme&, pages: std::vec<page>&) -> !std::string {
    val dir = std::format("{}/src/samples", site);
    val hero = try read_sample(std::format("{}/hero.volt", dir.as_str()).as_str());
    val names: str[5] = { "errors", "ownership", "templates", "comptime", "interop" };
    var tabs: std::vec<sample> = {};
    for (n) in names {
        tabs.push(try read_sample(std::format("{}/{}.volt", dir.as_str(), n).as_str()));
    }
    val hero_c = try std::fs::read_file(std::format("{}/hero.c.txt", dir.as_str()).as_str());
    val hero_ll = try std::fs::read_file(std::format("{}/hero.ll.txt", dir.as_str()).as_str());
    val bench_md = try std::fs::read_file(std::format("{}/src/content/docs/internals/benchmarks.md", site).as_str());

    var d = frame_values(th, pages, null);
    // what Volt is, for search engines
    var ld = std::json::object();
    ld.set("@context", std::json::string("https://schema.org"));
    ld.set("@type", std::json::string("SoftwareSourceCode"));
    ld.set("name", std::json::string("Volt"));
    ld.set("description", std::json::string(DESCRIPTION));
    ld.set("url", std::json::string(th.url.as_str()));
    ld.set("codeRepository", std::json::string(REPO));
    var licenses = std::json::array();
    licenses.add(std::json::string("https://spdx.org/licenses/MIT.html"));
    licenses.add(std::json::string("https://spdx.org/licenses/Apache-2.0.html"));
    ld.set("license", move licenses);
    ld.set("image", std::json::string(std::format("{}og.png", th.url.as_str()).as_str()));
    head_values(&d, HEAD_TITLE, HEAD_TITLE, DESCRIPTION, th.url.as_str(), "website", &ld);
    d.set("code0", code_value("volt", hero.code.as_str()));
    d.set("code1", code_value("c", hero_c.as_str().trim_end()));
    d.set("code2", code_value("llvm", hero_ll.as_str().trim_end()));
    var hero_out: std::string = {};
    for (o&, i) in hero.output.items() {
        if (i > 0) {
            hero_out.push('\n');
        }
        hero_out.append(o.as_str());
    }
    d.set("hero_out", std::json::string(hero_out.as_str()));
    // the tabs: code3.. and their output lines out0..
    for (t&, k) in tabs.items() {
        d.set(std::format("code{}", k + 3).as_str(), code_value("volt", t.code.as_str()));
        var lines = std::json::array();
        for (o&, i) in t.output.items() {
            var x = std::json::object();
            x.set("i", std::json::number(@cast<f64>(i)));
            x.set("text", std::json::string(o.as_str()));
            lines.add(move x);
        }
        d.set(std::format("out{}", k).as_str(), move lines);
    }
    d.set("bench_c", std::json::string(pct(1.0).as_str()));
    d.set("bench", bench_rows(bench_md.as_str()));
    var html: std::string = {};
    fill(&th.landing, &d, &html);
    try std::fs::write_file(std::format("{}/index.html", out).as_str(), html.as_str());
    return html;
}

// code as HTML, each line in a span of its own (they come on one by one)
fn code_value(lang: str, code: str) -> std::json::value {
    var h: std::string = {};
    val lines = code.lines();
    code_lines(lang, &lines, true, &h);
    return std::json::string(h.as_str());
}

// a ratio's bar width: 0x to 1.4x of C's time across the chart, as JavaScript prints the number
fn pct(r: f64) -> std::string {
    var x = r;
    if (x > 1.4) {
        x = 1.4;
    }
    return std::format("{}%", x / 1.4 * 100.0);
}

// the chart's rows: each program's Volt times as a fraction of C's, from the benchmark table's
// Volt (C, clang) and Volt (LLVM) columns, found by their headings
fn bench_rows(md: str) -> std::json::value {
    var rows = std::json::array();
    val (_, after) = md.split_once("<!-- bench:start -->") ?? return rows;
    val (table, _) = after.split_once("<!-- bench:end -->") ?? return rows;
    var c_col: usize = 0;
    var llvm_col: usize = 0;
    for (l&) in table.lines().items() {
        if (l.starts_with("| Program")) {
            for (h&, i) in l.split("|").items() {
                if (h.trim() == "Volt (C, clang)") {
                    c_col = i;
                }
                if (h.trim() == "Volt (LLVM)") {
                    llvm_col = i;
                }
            }
            continue;
        }
        // | name | ...: a program's row (lower case, as the header's isn't)
        if (!l.starts_with("| ") || !((*l)[2] >= 'a' && (*l)[2] <= 'z')) {
            continue;
        }
        val cells = l.split("|");
        if (c_col == 0 || llvm_col == 0 || cells.len <= c_col || cells.len <= llvm_col) {
            continue;
        }
        val name = cells.at(1).trim();
        var bars = std::json::array();
        bars.add(bar(ratio(*cells.at(c_col))));
        bars.add(bar(ratio(*cells.at(llvm_col))));
        var row = std::json::object();
        row.set("name", std::json::string(name));
        row.set("bars", move bars);
        rows.add(move row);
    }
    return rows;
}

// the number in a cell's "(0.51x)"
fn ratio(cell: str) -> f64 {
    val (_, after) = cell.split_once("(") ?? return 1.0;
    val (num, _) = after.split_once("x)") ?? return 1.0;
    return num.parse_float() catch 1.0;
}

// a bar: its width, whether Volt beat C, and the ratio shown
fn bar(r: f64) -> std::json::value {
    var b = std::json::object();
    b.set("w", std::json::string(pct(r).as_str()));
    b.set("faster", std::json::boolean(r < 0.97));
    b.set("r", std::json::string(std::format("{:.2}", r).as_str()));
    return b;
}
