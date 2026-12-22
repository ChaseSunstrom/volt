// The std reference: a page per std source file, from site/src/data/std.json (`voltc doc std`, kept
// in sync by tests/docs.rs), through site/theme/stdref.html. Each type gets its fields or variants
// and the methods attached to it; then the file's functions (overloads together), methods on other
// types and globals. Every one has an anchor, and a finding for search.
use std::fmt;
use std::html;
use std::json;

// the std reference's pages
fn std_pages(site: str, th: theme&, pages: std::vec<page>&) -> !void {
    val text = try std::fs::read_file(std::format("{}/src/data/std.json", site).as_str());
    var doc = try std::json::parse(text.as_str());
    val files = doc.get("files");
    val items = doc.get("items");
    for (k) in 0..files.len() {
        val f = files.at(k);
        val file = f.get("file").as_str() ?? "";
        val name = file[0..file.len - 5];
        var p: page = { path: std::format("std/{}", name), file: std::string::from(file), section: std::string::from("std"), title: std::format("std::{}", name), description: {}, body: {} };
        p.order = @cast<i64>(k);
        p.group = REFERENCE;
        p.reference = true;
        std_page(th, name, f.get("doc").as_str() ?? "", items, &p);
        pages.push(move p);
    }
}

// a file's doc comment without its package note and "std::name:" lead
fn file_doc(doc: str) -> std::string {
    var s: std::string = {};
    for (l&) in doc.lines().items() {
        if (!l.starts_with("(Part of package std")) {
            s.append(*l);
            s.push('\n');
        }
    }
    var t = s.as_str();
    val (lead, rest) = t.split_once(": ") ?? ("", t);
    if (lead.starts_with("std::") && !lead.contains(" ")) {
        t = rest;
    }
    var out = std::string::from(t.trim());
    val c = out.as_str()[0..either_len(out.len() > 0, 1, 0)];
    if (c.len > 0 && c[0] >= 'a' && c[0] <= 'z' && !out.as_str().starts_with("std::")) {
        var capital: std::string = {};
        capital.push(c[0] - 32);
        capital.append(out.as_str()[1..out.len()]);
        return capital;
    }
    return out;
}

// a doc's first sentence, and the rest
fn first_sentence(doc: str) -> (std::string, str) {
    for (i) in 0..doc.len {
        val ends = i + 1 == doc.len || doc[i + 1] == ' ' || doc[i + 1] == '\n';
        if (doc[i] == '.' && ends) {
            return (doc[0..i + 1].replace("\n", " "), doc[i + 1..doc.len].trim());
        }
    }
    return (doc.replace("\n", " "), "");
}

fn kind_of(it: std::json::value&) -> str {
    return it.get("kind").as_str() ?? "";
}

fn is_type_kind(k: str) -> bool {
    return k == "struct" || k == "enum" || k == "error" || k == "trait";
}

fn name_of(it: std::json::value&) -> str {
    return it.get("name").as_str() ?? "";
}

// what an item's name is in: std::a::b::
fn path_of(it: std::json::value&) -> std::string {
    var out = std::string::from("std::");
    val ns = it.get("namespace");
    for (i) in 0..ns.len() {
        out.append(ns.at(i).as_str() ?? "");
        out.append("::");
    }
    return out;
}

// an anchor for s: lower case, runs of anything but [a-z0-9_] as one -; when the page has it
// already, the same after path's names (hex-decode_error)
fn anchor(path: str, s: str, ids: std::vec<std::string>&) -> std::string {
    var out: std::string = {};
    var dash = false;
    for (i) in 0..s.len {
        var c = s[i];
        if (c >= 'A' && c <= 'Z') {
            c += 32;
        }
        if ((c >= 'a' && c <= 'z') || digit(c) || c == '_') {
            out.push(c);
            dash = false;
        } else if (!dash) {
            out.push('-');
            dash = true;
        }
    }
    val inner = path.strip_prefix("std::") ?? "";
    if (inner.len > 0 && taken(ids, out.as_str())) {
        return anchor("", std::format("{}{}", inner, s).as_str(), ids);
    }
    return slug(out.as_str(), ids);
}

// a doc comment: escaped, `code` as <code>, a blank line between paragraphs, wrapped lines joined,
// and lines indented by two spaces as they are
fn prose(doc: str) -> std::string {
    var out: std::string = {};
    var block = "";
    for (l&) in doc.lines().items() {
        val now = either(l.trim().len == 0, "", either(l.starts_with("  "), "pre", "p"));
        if (now != block) {
            close_block(block, &out);
            if (now == "p") {
                out.append("<p>");
            } else if (now == "pre") {
                out.append("<pre class=\"signature\"><code>");
            }
            block = now;
        } else if (now.len > 0) {
            out.push(either_u8(now == "p", ' ', '\n'));
        }
        if (now == "p") {
            prose_line(*l, &out);
        } else if (now == "pre") {
            std::html::escape(l[2..l.len], &out);
        }
    }
    close_block(block, &out);
    return out;
}

fn close_block(block: str, out: std::string&) -> void {
    if (block == "p") {
        out.append("</p>");
    } else if (block == "pre") {
        out.append("</code></pre>");
    }
}

fn prose_line(l: str, out: std::string&) -> void {
    var code = false;
    for (i) in 0..l.len {
        // a lone backtick stays: only a pair makes code
        if (l[i] == '`' && (code || l[i + 1..l.len].contains("`"))) {
            out.append(either(code, "</code>", "<code>"));
            code = !code;
        } else {
            escape_char(l[i], out);
        }
    }
}

// what's kept while a page is made
struct std_state {
    ids: std::vec<std::string>;
    found: std::vec<finding>;
}

// one std page: its content (site/theme/stdref.html), table of contents and findings
fn std_page(th: theme&, name: str, doc: str, items: std::json::value&, p: page&) -> void {
    val file = std::format("{}.volt", name);
    val own = std::format("std::{}::", name);
    // what's in this file
    var types: std::vec<usize> = {};
    var fns: std::vec<usize> = {};
    var globals: std::vec<usize> = {};
    var others: std::vec<usize> = {};
    for (i) in 0..items.len() {
        val it = items.at(i);
        if ((it.get("file").as_str() ?? "") != file.as_str()) {
            continue;
        }
        val k = kind_of(it);
        if (is_type_kind(k)) {
            types.push(i);
        } else if (k == "fn") {
            fns.push(i);
        } else if (k == "global") {
            globals.push(i);
        } else if (k == "method" && !is_std_type(items, it.get("receiver").as_str() ?? "")) {
            others.push(i);
        }
    }
    var st: std_state = { ids: {}, found: {} };
    val sections: str[4] = { "types", "functions", "methods-on-other-types", "globals" };
    for (s) in sections {
        st.ids.push(std::string::from(s));
    }
    val whole = file_doc(doc);
    val (lede, more) = first_sentence(whole.as_str());
    st.found.push({ id: {}, title: {}, text: more.replace("\n", " "), code: {} });
    p.description = move lede;

    // the values, in the page's order
    var d = std::json::object();
    d.set("intro", std::json::string(prose(more).as_str()));
    var tv = std::json::array();
    if (types.len > 0) {
        p.headings.push({ depth: 2, id: std::string::from("types"), text: std::string::from("Types") });
    }
    for (ti&) in types.items() {
        val t = items.at(*ti);
        val tname = name_of(t);
        val path = path_of(t);
        val id = anchor(path.as_str(), tname, &st.ids);
        var x = std::json::object();
        x.set("id", std::json::string(id.as_str()));
        x.set("path", std::json::string(path.as_str()));
        x.set("name", std::json::string(tname));
        // (a signature that's only the heading again isn't shown)
        if ((t.get("signature").as_str() ?? "") != std::format("{} {}", kind_of(t), tname).as_str()) {
            x.set("sig", signature(t));
        }
        x.set("doc", doc_value(t));
        x.set("kind", std::json::string(kind_of(t)));
        var impls = std::json::array();
        for (i) in 0..items.len() {
            val m = items.at(i);
            if (kind_of(m) == "impl" && name_of(m) == tname) {
                impls.add(std::json::string(m.get("trait").as_str() ?? ""));
            }
        }
        x.set("impls", move impls);
        // fields or variants
        var members = t.get("fields");
        var label = "Field";
        if (members.is_null()) {
            members = t.get("variants");
            label = "Variant";
        }
        x.set("label", std::json::string(label));
        var names: std::string = {};
        var ms = std::json::array();
        for (m) in 0..members.len() {
            val msig = members.at(m).get("signature").as_str() ?? "";
            code_names(msig, "", &names);
            var mv = std::json::object();
            mv.set("sig", std::json::string(msig));
            var mdoc: std::string = {};
            prose_line((members.at(m).get("doc").as_str() ?? "").replace("\n", " ").as_str(), &mdoc);
            mv.set("doc", std::json::string(mdoc.as_str()));
            ms.add(move mv);
        }
        x.set("members", move ms);
        st.found.push({ id: copy id, title: std::format("{}{}", path.as_str(), tname), text: doc_text(t), code: move names });
        // a trait's required functions
        val req = t.get("methods");
        var rs = std::json::array();
        for (m) in 0..req.len() {
            rs.add(method_value(req.at(m), tname, &st));
        }
        x.set("required", move rs);
        // methods attached to it, from any file
        var methods = std::json::array();
        for (i) in 0..items.len() {
            val m = items.at(i);
            if (kind_of(m) == "method" && (m.get("receiver").as_str() ?? "") == tname) {
                methods.add(method_value(m, tname, &st));
            }
        }
        x.set("methods", move methods);
        tv.add(move x);
        p.headings.push({ depth: 3, id: copy id, text: toc_name(path.as_str(), own.as_str(), tname) });
    }
    d.set("types", move tv);

    if (fns.len > 0) {
        p.headings.push({ depth: 2, id: std::string::from("functions"), text: std::string::from("Functions") });
    }
    // overloads (one name in one namespace) are one entry
    var fv = std::json::array();
    var seen: std::vec<std::string> = {};
    for (fi&, k) in fns.items() {
        val f = items.at(*fi);
        val fname = name_of(f);
        val path = path_of(f);
        val full = std::format("{}{}", path.as_str(), fname);
        if (taken(&seen, full.as_str())) {
            continue;
        }
        val id = anchor(path.as_str(), fname, &st.ids);
        var sigs = std::json::array();
        var says: std::string = {};
        var names: std::string = {};
        for (j) in k..fns.len {
            val o = items.at(*fns.at(j));
            if (name_of(o) == fname && path_of(o).as_str() == path.as_str()) {
                var s = std::json::object();
                s.set("sig", signature(o));
                s.set("doc", doc_value(o));
                sigs.add(move s);
                space(&says);
                says.append(doc_text(o).as_str());
                code_names(o.get("signature").as_str() ?? "", fname, &names);
            }
        }
        var x = std::json::object();
        x.set("id", std::json::string(id.as_str()));
        x.set("path", std::json::string(path.as_str()));
        x.set("name", std::json::string(fname));
        x.set("sigs", move sigs);
        fv.add(move x);
        p.headings.push({ depth: 3, id: copy id, text: toc_name(path.as_str(), own.as_str(), fname) });
        st.found.push({ id: copy id, title: copy full, text: move says, code: move names });
        seen.push(move full);
    }
    d.set("functions", move fv);

    if (others.len > 0) {
        p.headings.push({ depth: 2, id: std::string::from("methods-on-other-types"), text: std::string::from("Methods on other types") });
    }
    var ov = std::json::array();
    for (i&) in others.items() {
        val m = items.at(*i);
        ov.add(method_value(m, m.get("receiver").as_str() ?? "", &st));
    }
    d.set("others", move ov);

    if (globals.len > 0) {
        p.headings.push({ depth: 2, id: std::string::from("globals"), text: std::string::from("Globals") });
    }
    var gv = std::json::array();
    for (i&) in globals.items() {
        val g = items.at(*i);
        val path = path_of(g);
        gv.add(entry_value(g, anchor(path.as_str(), name_of(g), &st.ids), std::format("{}{}", path.as_str(), name_of(g)), &st));
    }
    d.set("globals", move gv);
    var out: std::string = {};
    fill(&th.stdref, &d, &out);
    p.html = move out;
    p.found = copy st.found;
}

// a name in the table of contents, escaped: with its path only when that isn't the page's own
fn toc_name(path: str, own: str, name: str) -> std::string {
    var out: std::string = {};
    if (path != own && path != "std::") {
        std::html::escape(path.strip_prefix("std::") ?? path, &out);
    }
    std::html::escape(name, &out);
    return out;
}

// a method of receiver's: vec-push, found as vec.push
fn method_value(m: std::json::value&, receiver: str, st: std_state&) -> std::json::value {
    return entry_value(m, anchor("", std::format("{}-{}", receiver, name_of(m)).as_str(), &st.ids), std::format("{}.{}", receiver, name_of(m)), st);
}

// an item's anchor, signature and doc, and its finding
fn entry_value(it: std::json::value&, id: std::string, title: std::string, st: std_state&) -> std::json::value {
    var x = std::json::object();
    x.set("id", std::json::string(id.as_str()));
    x.set("sig", signature(it));
    x.set("doc", doc_value(it));
    var names: std::string = {};
    code_names(it.get("signature").as_str() ?? "", name_of(it), &names);
    st.found.push({ id: move id, title: move title, text: doc_text(it), code: move names });
    return x;
}

fn signature(it: std::json::value&) -> std::json::value {
    var h: std::string = {};
    val lines = (it.get("signature").as_str() ?? "").lines();
    code_lines("volt", &lines, false, &h);
    return std::json::string(h.as_str());
}

fn doc_value(it: std::json::value&) -> std::json::value {
    return std::json::string(prose(it.get("doc").as_str() ?? "").as_str());
}

// a doc comment as search has it: one line, no backticks
fn doc_text(it: std::json::value&) -> std::string {
    return (it.get("doc").as_str() ?? "").replace("\n", " ").as_str().replace("`", "");
}

fn is_std_type(items: std::json::value&, name: str) -> bool {
    for (i) in 0..items.len() {
        val x = items.at(i);
        if (is_type_kind(kind_of(x)) && name_of(x) == name) {
            return true;
        }
    }
    return false;
}
