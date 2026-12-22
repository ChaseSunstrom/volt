// std::path: file paths as text ("/"-separated; on Windows "\" separates too, and "C:\" or a network
// share's "\\server\share\" is a root). Pure string work: nothing here touches the disk.
// (Part of package std: the package loader wraps every file in `namespace std`.)

namespace path {
    // whether c separates a path's parts
    fn is_sep(c: u8) -> bool {
        comptime if (@cfg("os", "windows")) {
            return c == '/' || c == '\\';
        } else {
            return c == '/';
        }
    }

    // what join and normalize put between parts
    fn sep() -> u8 {
        comptime if (@cfg("os", "windows")) {
            return '\\';
        } else {
            return '/';
        }
    }

    // how long p's root is: 1 for "/", 0 for a relative path. On Windows also 3 for "C:\" or "C:/", 2
    // for the "C:" of "C:x" (relative to the directory drive C is at), and for a network path all of
    // "\\server\share\", since nothing is above a share; "\\?\C:\" and "\\?\UNC\server\share\", how the
    // system spells paths of any length, count the same way
    fn root_len(p: str) -> usize {
        comptime if (@cfg("os", "windows")) {
            if (p.len >= 2 && p[1] == ':' && ((p[0] | 0x20) >= 'a' && (p[0] | 0x20) <= 'z')) {
                if (p.len >= 3 && is_sep(p[2])) {
                    return 3;
                }
                return 2;
            }
            if (p.len >= 2 && is_sep(p[0]) && is_sep(p[1])) {
                var end = part_end(p, 2);
                val verbatim = p[2..end] == "?";
                var share = part_end(p, end);
                if (verbatim && p[end..share].len == 4 && p[end + 1..share].eq_ignore_case("UNC")) {
                    end = part_end(p, share);
                    share = part_end(p, end);
                }
                if (share < p.len) {
                    share += 1; // the separator after it
                }
                return share;
            }
        }
        if (p.len > 0 && is_sep(p[0])) {
            return 1;
        }
        return 0;
    }

    // where the part of p that starts at from (or after the separator there) ends
    fn part_end(p: str, from: usize) -> usize {
        var i = from;
        if (i < p.len && is_sep(p[i])) {
            i += 1;
        }
        while (i < p.len && !is_sep(p[i])) {
            i += 1;
        }
        return i;
    }

    // where p's last separator is
    fn last_sep(p: str) -> usize? {
        var i = p.len;
        while (i > 0) {
            i -= 1;
            if (is_sep(p[i])) {
                return i;
            }
        }
        return null;
    }

    // whether p starts at the root
    public fn is_absolute(p: str) -> bool {
        val n = root_len(p);
        return n > 0 && !(n == 2 && p[1] == ':'); // "C:x" starts wherever drive C is
    }

    // b inside a ("a/b"); an absolute b replaces a. On Windows a b on a drive ("C:x") does too, and a
    // b at the root ("\x") keeps a's drive or share
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn join(a: str, b: str, allocator: A = {}) -> std::string<A> {
        comptime if (@cfg("os", "windows")) {
            if (root_len(b) == 1) {
                var keep = root_len(a);
                while (keep > 0 && is_sep(a[keep - 1])) {
                    keep -= 1;
                }
                var out = std::string::from(a[0..keep], move allocator);
                out.append(b);
                return out;
            }
        }
        if (a.len == 0 || root_len(b) > 0) {
            return std::string::from(b, move allocator);
        }
        var out = std::string::from(a, move allocator);
        // ("C:" and "x" are "C:x": a separator would make it the drive's root)
        if (!is_sep(a[a.len - 1]) && !(a.len == 2 && root_len(a) == 2)) {
            out.push(sep());
        }
        out.append(b);
        return out;
    }

    // p without the separators it ends with (its root stays)
    fn trimmed(p: str) -> str {
        var keep = root_len(p);
        if (keep == 0) {
            keep = 1;
        }
        var end = p.len;
        while (end > keep && is_sep(p[end - 1])) {
            end -= 1;
        }
        return p[0..end];
    }

    // the directory p is in: "a/b" for "a/b/c", "/" for "/a", "" for "a"
    public fn parent(p: str) -> str {
        val t = trimmed(p);
        val root = root_len(t);
        val slash = last_sep(t) ?? return t[0..root];
        if (slash < root) {
            return t[0..root];
        }
        return trimmed(t[0..slash]);
    }

    // the last part: "b.txt" for "a/b.txt", "b" for "a/b/", "" for "/"
    public fn file_name(p: str) -> str {
        val t = trimmed(p);
        val root = root_len(t);
        val slash = last_sep(t) ?? return t[root..t.len];
        if (slash < root) {
            return t[root..t.len]; // right under the root ("" for the root itself)
        }
        return t[slash + 1..t.len];
    }

    // the file name after its last dot: "gz" for "b.tar.gz"; null without one, or for a dotfile like ".bashrc"
    public fn extension(p: str) -> str? {
        val name = file_name(p);
        val dot = name.rfind(".") ?? return null;
        if (dot == 0 || name == "..") {
            return null;
        }
        return name[dot + 1..name.len];
    }

    // the file name without its extension: "b.tar" for "a/b.tar.gz"
    public fn stem(p: str) -> str {
        val name = file_name(p);
        val dot = name.rfind(".") ?? return name;
        if (dot == 0 || name == "..") {
            return name;
        }
        return name[0..dot];
    }

    // p with "." parts, repeated slashes and "x/.." pairs removed, by the text alone (it doesn't
    // follow symlinks): "a/c" for "a/./b/../c/". A relative path keeps its leading ".."s; "" is "."
    <A: std::mem::allocator = std::mem::default_allocator>
    public fn normalize(p: str, allocator: A = {}) -> std::string<A> {
        val root = root_len(p);
        val abs = is_absolute(p);
        var parts: std::vec<str, A> = { allocator: copy allocator };
        var start = root;
        var i = root;
        while (i <= p.len) {
            if (i < p.len && !is_sep(p[i])) {
                i += 1;
                continue;
            }
            val part = p[start..i];
            start = i + 1;
            i += 1;
            if (part.len == 0 || part == ".") {
                continue;
            }
            if (part == "..") {
                val last = parts.last();
                if (last != null && *last != "..") {
                    parts.pop();
                    continue;
                }
                if (abs) {
                    continue; // nothing is above the root
                }
            }
            parts.push(part) catch @panic("out of memory");
        }
        var out = std::string::new_in(move allocator);
        out.append(p[0..root]);
        for (part, k) in parts.items() {
            if (k > 0) {
                out.push(sep());
            }
            out.append(part);
        }
        if (out.len() == 0) {
            out.push('.');
        }
        return out;
    }
}
