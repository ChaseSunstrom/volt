// The second kind of program backends_agree (tests/fuzz.rs) runs: random and always ending, over every
// kind of value a backend lowers: ints of odd and standard widths, the four floats, bools, structs,
// enums with payloads, optionals, arrays, tuples, SIMD vectors, globals, pointers, volatile accesses.
// It prints a hash after each step, so the first step that differs shows where to look

use super::Rng;

/// a type a generated value has
#[derive(Clone, PartialEq)]
enum Ty {
    Int(u32, bool),   // bits, signed
    Size(bool),       // isize, usize
    Float(u32),
    Bool,
    Struct(usize),    // Wide.structs
    Enum(usize),      // Wide.enums
    Array(Box<Ty>, usize),
    Opt(Box<Ty>),
    Tuple(Vec<Ty>),
    Vector(Box<Ty>, usize),
}

const WIDTHS: [u32; 18] = [8, 16, 32, 64, 128, 8, 16, 32, 64, 1, 3, 7, 13, 24, 31, 48, 65, 100];

impl Ty {
    fn bits(&self) -> u32 {
        match self {
            Ty::Int(b, _) | Ty::Float(b) => *b,
            Ty::Size(_) => 64,
            _ => 0,
        }
    }
    fn signed(&self) -> bool {
        matches!(self, Ty::Int(_, true) | Ty::Size(true))
    }
    fn is_int(&self) -> bool {
        matches!(self, Ty::Int(..) | Ty::Size(_))
    }
    fn is_scalar(&self) -> bool {
        self.is_int() || matches!(self, Ty::Float(_) | Ty::Bool)
    }
}

pub struct Wide {
    rng: Rng,
    out: String,
    structs: Vec<Vec<Ty>>,       // fields a0, a1, ...
    enums: Vec<Vec<Vec<Ty>>>,    // variants V0, V1, ..., each with its payload
    vars: Vec<(String, Ty, bool)>, // an expression to read, its type, assignable
    fns: Vec<(String, Vec<Ty>, Ty)>,
    next: usize,
    loops: usize,
    fuel: usize, // how many more nested expressions this statement may have
    traps: bool, // some operators are the checked ones, which stop a debug build
    hashed: Vec<String>, // the types with a hash fn already
    decls: String,
}

impl Wide {
    fn name(&mut self, p: &str) -> String {
        self.next += 1;
        format!("{p}{}", self.next)
    }
    fn pick<'a>(&mut self, xs: &[&'a str]) -> &'a str {
        xs[self.rng.below(xs.len())]
    }
    fn ty(&self, t: &Ty) -> String {
        match t {
            Ty::Int(b, s) => format!("{}{b}", if *s { "i" } else { "u" }),
            Ty::Size(s) => (if *s { "isize" } else { "usize" }).into(),
            Ty::Float(b) => format!("f{b}"),
            Ty::Bool => "bool".into(),
            Ty::Struct(i) => format!("rec{i}"),
            Ty::Enum(i) => format!("alt{i}"),
            Ty::Array(x, n) => format!("{}[{n}]", self.ty(x)),
            Ty::Opt(x) => format!("{}?", self.ty(x)),
            Ty::Tuple(xs) => format!("({})", xs.iter().map(|x| self.ty(x)).collect::<Vec<_>>().join(", ")),
            Ty::Vector(x, n) => format!("std::simd::vec({}, {n})", self.ty(x)),
        }
    }
    fn int(&mut self) -> Ty {
        if self.rng.below(12) == 0 {
            return Ty::Size(self.rng.below(2) == 0);
        }
        Ty::Int(WIDTHS[self.rng.below(WIDTHS.len())], self.rng.below(2) == 0)
    }
    fn scalar(&mut self) -> Ty {
        match self.rng.below(9) {
            0..=5 => self.int(),
            6 | 7 => Ty::Float([16, 32, 64, 128][self.rng.below(4)]),
            _ => Ty::Bool,
        }
    }
    /// how many scalars a value of t holds
    fn size(&self, t: &Ty) -> usize {
        match t {
            Ty::Struct(i) => self.structs[*i].iter().map(|f| self.size(f)).sum(),
            Ty::Enum(i) => self.enums[*i].iter().flatten().map(|f| self.size(f)).sum(),
            Ty::Tuple(xs) => xs.iter().map(|x| self.size(x)).sum(),
            Ty::Array(x, n) | Ty::Vector(x, n) => self.size(x) * n,
            Ty::Opt(x) => self.size(x),
            _ => 1,
        }
    }
    fn any(&mut self, depth: usize) -> Ty {
        let t = self.any_size(depth);
        if self.size(&t) > 20 { self.scalar() } else { t }
    }
    fn any_size(&mut self, depth: usize) -> Ty {
        if depth == 0 {
            return self.scalar();
        }
        match self.rng.below(12) {
            0 | 1 if !self.structs.is_empty() => Ty::Struct(self.rng.below(self.structs.len())),
            2 if !self.enums.is_empty() => Ty::Enum(self.rng.below(self.enums.len())),
            3 => Ty::Array(Box::new(self.any(depth - 1)), 1 + self.rng.below(5)),
            4 => {
                // (an optional's payload: a T?? has two nulls, which `null` picks between)
                let t = self.any(depth - 1);
                if matches!(t, Ty::Opt(_)) { t } else { Ty::Opt(Box::new(t)) }
            }
            5 => {
                let n = 2 + self.rng.below(2);
                Ty::Tuple((0..n).map(|_| self.any(depth - 1)).collect())
            }
            6 => {
                let lane = match self.rng.below(4) {
                    0 => Ty::Float(32),
                    1 => Ty::Float(64),
                    _ => Ty::Int([8, 16, 32, 64][self.rng.below(4)], self.rng.below(2) == 0),
                };
                Ty::Vector(Box::new(lane), [2, 4, 8][self.rng.below(3)])
            }
            _ => self.scalar(),
        }
    }

    /// hNN(h, x): x mixed into the hash h; the fn for it is made once for each type
    fn hash(&mut self, t: &Ty) -> String {
        let ty = self.ty(t);
        let f = format!("hash_{}", ty.chars().map(|c| if c.is_alphanumeric() { c } else { '_' }).collect::<String>());
        let f = match t {
            Ty::Opt(_) => format!("{f}o"),
            _ => f,
        };
        if self.hashed.contains(&f) {
            return f;
        }
        self.hashed.push(f.clone());
        let mix = |x: &str| format!("    h = (h ^ {x}) *% 1099511628211;\n");
        let mut body = String::new();
        match t {
            Ty::Int(b, _) if *b > 64 => {
                body += &mix("@cast<u64>(x)");
                body += &mix("@cast<u64>(x >> 64)");
            }
            Ty::Int(..) | Ty::Size(_) => body += &mix("@cast<u64>(x)"),
            Ty::Bool => body += &mix("(if (x) @cast<u64>(1) else @cast<u64>(0))"),
            // a NaN's sign and payload depend on how it was made
            Ty::Float(128) => body += "    if (x != x) { return h *% 31; }\n    val b = @bitcast<u128>(x);\n    h = (h ^ @cast<u64>(b)) *% 1099511628211;\n    h = (h ^ @cast<u64>(b >> 64)) *% 1099511628211;\n",
            Ty::Float(b) => body += &format!("    if (x != x) {{ return h *% 31; }}\n    h = (h ^ @cast<u64>(@bitcast<u{b}>(x))) *% 1099511628211;\n"),
            Ty::Struct(i) => {
                for (k, f) in self.structs[*i].clone().iter().enumerate() {
                    let g = self.hash(f);
                    body += &format!("    h = {g}(h, x.a{k});\n");
                }
            }
            Ty::Tuple(xs) => {
                for (k, f) in xs.iter().enumerate() {
                    let g = self.hash(f);
                    body += &format!("    h = {g}(h, x.{k});\n");
                }
            }
            Ty::Enum(i) => {
                body += "    match (x) {\n";
                for (k, p) in self.enums[*i].clone().iter().enumerate() {
                    let names: Vec<String> = (0..p.len()).map(|j| format!("p{j}")).collect();
                    let pat = if p.is_empty() { String::new() } else { format!("({})", names.join(", ")) };
                    body += &format!("        .V{k}{pat} => {{\n            h = (h ^ {k}) *% 1099511628211;\n");
                    for (j, f) in p.iter().enumerate() {
                        let g = self.hash(f);
                        body += &format!("            h = {g}(h, p{j});\n");
                    }
                    body += "        },\n";
                }
                body += "    }\n";
            }
            Ty::Array(e, n) | Ty::Vector(e, n) => {
                let g = self.hash(e);
                body += &format!("    for (i) in 0..{n} {{\n        h = {g}(h, x[i]);\n    }}\n");
            }
            Ty::Opt(e) => {
                let g = self.hash(e);
                body += &format!("    if (x) {{\n        h = {g}(h, x);\n    }} else {{\n        h = h *% 37;\n    }}\n");
            }
        }
        let _ = std::fmt::Write::write_fmt(&mut self.decls, format_args!("fn {f}(h0: u64, x: {ty}) -> u64 {{\n    var h = h0;\n{body}    return h;\n}}\n\n"));
        f
    }

    fn lit(&mut self, t: &Ty) -> String {
        let ty = self.ty(t);
        match t {
            Ty::Bool => self.pick(&["true", "false"]).into(),
            Ty::Float(b) => {
                let l = match self.rng.below(14) {
                    0 => "0.0",
                    1 => "1.0",
                    2 => "-1.0",
                    3 => "0.1",
                    4 => "2.5",
                    5 => "-0.75",
                    6 => "1000.0",
                    7 => "3.0e10",
                    8 => "-1.0e-5",
                    9 => "255.5",
                    10 => "65504.0",
                    11 => return format!("@bitcast<{ty}>(@cast<u{b}>({}))", self.rng.next() as u128 * self.rng.next() as u128 & u128::MAX >> (128 - b)),
                    12 => return format!("(@cast<{ty}>({}) / @cast<{ty}>(0.0))", self.pick(&["1.0", "-1.0", "0.0"])),
                    _ => "7.0",
                };
                format!("@cast<{ty}>({l})")
            }
            _ => {
                let b = t.bits();
                let max: u128 = if t.signed() { (1u128 << (b - 1)) - 1 } else { u128::MAX >> (128 - b) };
                let r = (self.rng.next() as u128) << 64 | self.rng.next() as u128;
                match self.rng.below(8) {
                    // (bare: it takes its type from where it is)
                    0 => max.min(r % 17).to_string(),
                    1 => format!("@cast<{ty}>({})", max.min(r % 17)),
                    2 => format!("@cast<{ty}>({max})"),
                    3 if t.signed() => format!("(@cast<{ty}>(-{max}) -% @cast<{ty}>(1))"),
                    4 if t.signed() => format!("@cast<{ty}>(-{})", (r & max).max(1)),
                    5 => format!("@cast<{ty}>({})", max.min(1 << self.rng.below(b as usize))),
                    _ => format!("@cast<{ty}>({})", r & max),
                }
            }
        }
    }

    /// a place inside a variable of type `from`, found by walking down at random until it has a type
    /// `want` accepts
    fn inside(&mut self, path: String, from: &Ty, want: &dyn Fn(&Ty) -> bool, idx: bool) -> Option<(String, Ty)> {
        if want(from) {
            return Some((path, from.clone()));
        }
        let (step, t) = match from {
            Ty::Struct(i) => {
                let k = self.rng.below(self.structs[*i].len());
                (format!(".a{k}"), self.structs[*i][k].clone())
            }
            Ty::Tuple(xs) => {
                let k = self.rng.below(xs.len());
                (format!(".{k}"), xs[k].clone())
            }
            Ty::Array(e, n) | Ty::Vector(e, n) => {
                if idx && self.rng.below(3) == 0 {
                    let i = self.expr(&Ty::Int(64, false), 1);
                    (format!("[@cast<usize>({i} % {n})]"), (**e).clone())
                } else {
                    (format!("[{}]", self.rng.below(*n)), (**e).clone())
                }
            }
            _ => return None,
        };
        self.inside(path + &step, &t, want, idx)
    }
    fn place(&mut self, want: &dyn Fn(&Ty) -> bool, assign: bool) -> Option<(String, Ty)> {
        for _ in 0..6 {
            if self.vars.is_empty() {
                return None;
            }
            let (v, t, w) = self.vars[self.rng.below(self.vars.len())].clone();
            if assign && !w {
                continue;
            }
            if let Some(p) = self.inside(v, &t, want, true) {
                return Some(p);
            }
        }
        None
    }

    /// an expression whose type shows without its context (a bare literal's or a union's doesn't)
    fn typed(&mut self, t: &Ty, d: usize) -> String {
        let e = self.expr(t, d);
        if t.is_scalar() && *t != Ty::Bool { format!("@cast<{}>({e})", self.ty(t)) } else { e }
    }
    fn cond(&mut self, d: usize) -> String {
        self.expr(&Ty::Bool, d)
    }

    fn expr(&mut self, t: &Ty, depth: usize) -> String {
        let depth = if self.fuel == 0 { 0 } else { depth };
        self.fuel = self.fuel.saturating_sub(1);
        let d = depth.saturating_sub(1);
        if self.rng.below(if depth == 0 { 2 } else { 5 }) == 0 {
            if let Some((p, _)) = self.place(&|x| x == t, false) {
                return p;
            }
        }
        if t.is_scalar() && depth == 0 {
            // some other scalar in reach, cast, else a literal
            if self.rng.below(3) == 0 && !matches!(t, Ty::Bool) {
                if let Some((p, _)) = self.place(&|x| x.is_int() || matches!(x, Ty::Float(_)), false) {
                    return format!("@cast<{}>({p})", self.ty(t));
                }
            }
            return self.lit(t);
        }
        // what every type has: a call, an if, a temporary's part
        if depth > 0 {
            match self.rng.below(16) {
                0 => {
                    let (c, a, b) = (self.cond(d), self.typed(t, d), self.typed(t, d));
                    return format!("(if ({c}) {a} else {b})");
                }
                1 | 2 if self.loops == 0 => {
                    let can: Vec<_> = self.fns.iter().filter(|f| f.2 == *t).cloned().collect();
                    if !can.is_empty() {
                        let (f, ps, _) = can[self.rng.below(can.len())].clone();
                        let args: Vec<String> = ps.iter().map(|p| self.expr(p, d)).collect();
                        return format!("{f}({})", args.join(", "));
                    }
                }
                3 if t.is_scalar() => {
                    let o = self.expr(&Ty::Opt(Box::new(t.clone())), d);
                    return format!("({o} ?? {})", self.expr(t, d));
                }
                _ => {}
            }
        }
        let ty = self.ty(t);
        match t {
            Ty::Bool => match self.rng.below(6) {
                0 => format!("({} && {})", self.expr(t, d), self.expr(t, d)),
                1 => format!("({} || {})", self.expr(t, d), self.expr(t, d)),
                2 => format!("(!{})", self.expr(t, d)),
                _ => {
                    let s = loop {
                        let s = self.scalar();
                        if s != Ty::Bool {
                            break s;
                        }
                    };
                    let op = self.pick(&["<", "<=", "==", "!=", ">", ">="]);
                    let st = self.ty(&s);
                    format!("(@cast<{st}>({}) {op} @cast<{st}>({}))", self.expr(&s, d), self.expr(&s, d))
                }
            },
            Ty::Float(b) => match self.rng.below(8) {
                0..=3 => {
                    let op = self.pick(&["+", "-", "*", "/", "+", "-", "*", "%"]);
                    format!("(@cast<{ty}>({}) {op} @cast<{ty}>({}))", self.expr(t, d), self.expr(t, d))
                }
                4 => format!("(-@cast<{ty}>({}))", self.expr(t, d)),
                5 => format!("@bitcast<{ty}>(@cast<u{b}>({}))", self.expr(&Ty::Int(*b, false), d)),
                6 => {
                    let f = Ty::Float([16, 32, 64, 128][self.rng.below(4)]);
                    let e = self.expr(&f, d);
                    // (through a fn: @cast<f128> would ask an `if` between its parentheses for f128s)
                    if *b == 128 { format!("@cast<{ty}>({})", self.made(&f, e)) } else { format!("@cast<{ty}>({e})") }
                }
                _ => {
                    let i = self.int();
                    let e = self.expr(&i, d);
                    if *b == 128 { format!("@cast<{ty}>({})", self.made(&i, e)) } else { format!("@cast<{ty}>({e})") }
                }
            },
            Ty::Int(..) | Ty::Size(_) => {
                let b = t.bits();
                match self.rng.below(12) {
                    0..=3 => {
                        let check = self.traps && self.rng.below(20) == 0;
                        let op = if check { self.pick(&["+", "-", "*"]) } else { self.pick(&["+%", "-%", "*%", "&", "|", "^"]) };
                        format!("(@cast<{ty}>({}) {op} @cast<{ty}>({}))", self.expr(t, d), self.expr(t, d))
                    }
                    4 | 5 => {
                        let op = self.pick(&[">>", "<<"]);
                        let by = if self.rng.below(2) == 0 { self.rng.below(b as usize).to_string() } else { format!("(@cast<u32>({}) % {b})", self.expr(&Ty::Int(32, false), d)) };
                        format!("(@cast<{ty}>({}) {op} {by})", self.expr(t, d))
                    }
                    6 if b >= 8 => {
                        let op = self.pick(&["/", "%"]);
                        // never 0; -1, whose quotient can overflow, only where a panic may stop the program
                        let by = if t.signed() && !self.traps { format!("((@cast<{ty}>({}) & {}) +% 1)", self.expr(t, d), (1u128 << (b - 2)) - 1) } else { format!("(@cast<{ty}>({}) | 1)", self.expr(t, d)) };
                        format!("(@cast<{ty}>({}) {op} @cast<{ty}>({by}))", self.expr(t, d))
                    }
                    7 => format!("(~@cast<{ty}>({}))", self.expr(t, d)),
                    8 => {
                        let f = Ty::Float([16, 32, 64, 128][self.rng.below(4)]);
                        format!("@cast<{ty}>({})", self.expr(&f, d))
                    }
                    9 if [16, 32, 64, 128].contains(&b) && matches!(t, Ty::Int(..)) => {
                        // a float's bits, a NaN's made one
                        let f = self.expr(&Ty::Float(b), d);
                        format!("@cast<{ty}>(bits{b}({f}))")
                    }
                    10 => format!("@cast<{ty}>(if ({}) 1 else 0)", self.cond(d)),
                    _ => {
                        let i = self.int();
                        format!("@cast<{ty}>({})", self.expr(&i, d))
                    }
                }
            }
            Ty::Struct(i) => {
                let fs = self.structs[*i].clone();
                let xs: Vec<String> = fs.iter().enumerate().map(|(k, f)| format!("a{k}: {}", self.expr(f, d))).collect();
                self.made(t, format!("{{ {} }}", xs.join(", ")))
            }
            Ty::Array(e, n) => {
                let xs: Vec<String> = (0..*n).map(|_| self.expr(e, d.min(1))).collect();
                self.made(t, format!("{{ {} }}", xs.join(", ")))
            }
            Ty::Vector(e, n) => {
                if depth == 0 || self.rng.below(2) == 0 {
                    let xs: Vec<String> = (0..*n).map(|_| self.expr(e, 0)).collect();
                    return self.made(t, format!("{{ {} }}", xs.join(", ")));
                }
                let ops: &[&str] = if e.is_int() { &["+", "-", "*", "&", "|", "^"] } else { &["+", "-", "*", "/"] };
                if e.is_int() && self.rng.below(3) == 0 {
                    return format!("({} {} {})", self.expr(t, d), self.pick(&["<<", ">>"]), self.rng.below(e.bits() as usize));
                }
                format!("({} {} {})", self.expr(t, d), self.pick(ops), self.expr(t, d))
            }
            Ty::Tuple(xs) => {
                let xs: Vec<String> = xs.iter().map(|x| self.expr(x, d)).collect();
                self.made(t, format!("({})", xs.join(", ")))
            }
            Ty::Opt(e) => {
                if self.rng.below(3) == 0 {
                    return self.made(t, "null".into());
                }
                let e = self.expr(e, d);
                self.made(t, e)
            }
            Ty::Enum(i) => {
                let vs = self.enums[*i].clone();
                let k = self.rng.below(vs.len());
                if vs[k].is_empty() {
                    return format!("alt{i}::V{k}");
                }
                let xs: Vec<String> = vs[k].iter().map(|x| self.expr(x, d)).collect();
                format!("alt{i}::V{k}({})", xs.join(", "))
            }
        }
    }
    /// a literal of t given its type by an identity fn's parameter
    fn made(&mut self, t: &Ty, lit: String) -> String {
        let ty = self.ty(t);
        let f = format!("is_{}{}", ty.chars().map(|c| if c.is_alphanumeric() { c } else { '_' }).collect::<String>(), if matches!(t, Ty::Opt(_)) { "o" } else { "" });
        if !self.hashed.contains(&f) {
            self.hashed.push(f.clone());
            let inline = ["", "@attributes([@noinline])\n"][self.rng.below(2)];
            self.decls += &format!("{inline}fn {f}(x: {ty}) -> {ty} {{ return x; }}\n\n");
        }
        format!("{f}({lit})")
    }

    fn line(&mut self, indent: usize, s: &str) {
        self.out.push_str(&"    ".repeat(indent));
        self.out.push_str(s);
        self.out.push('\n');
    }
    fn mix(&mut self, indent: usize, what: &str, t: &Ty) {
        let f = self.hash(t);
        self.line(indent, &format!("h = {f}(h, {what});"));
    }
    fn block(&mut self, indent: usize) {
        let k = 1 + self.rng.below(3);
        let was = self.vars.len();
        self.stmts(indent, k);
        self.vars.truncate(was);
    }
    fn stmts(&mut self, indent: usize, n: usize) {
        for _ in 0..n {
            self.fuel = 40;
            match self.rng.below(if indent > 3 { 6 } else { 14 }) {
                0 | 1 => {
                    let t = self.any(2);
                    let (v, e, ty) = (self.name("v"), self.expr(&t, 3), self.ty(&t));
                    self.line(indent, &format!("var {v}: {ty} = {e};"));
                    self.vars.push((v, t, true));
                }
                2 | 3 => {
                    let any = self.rng.below(3) == 0;
                    if let Some((p, t)) = self.place(&move |x| any || x.is_scalar(), true) {
                        let e = self.expr(&t, 3);
                        self.line(indent, &format!("{p} = {e};"));
                    }
                }
                4 | 5 => {
                    let t = self.any(1);
                    let e = self.expr(&t, 3);
                    self.mix(indent, &e, &t);
                }
                6 => {
                    if let Some((p, t)) = self.place(&|x| x.is_int(), true) {
                        let op = self.pick(&["+%=", "-%=", "*%=", "&=", "|=", "^="]);
                        let e = self.expr(&t, 2);
                        let ty = self.ty(&t);
                        self.line(indent, &format!("{p} {op} @cast<{ty}>({e});"));
                    }
                }
                7 => {
                    // through a pointer or a reference, and a volatile access
                    if let Some((p, t)) = self.place(&|x| x.is_scalar() && *x != Ty::Bool, true) {
                        let (q, e) = (self.name("q"), self.expr(&t, 2));
                        self.line(indent, &format!("val {q} = &{p};"));
                        if self.rng.below(2) == 0 {
                            self.line(indent, &format!("@volatile_write({q}, {e});"));
                            self.mix(indent, &format!("@volatile_read({q})"), &t);
                        } else {
                            self.line(indent, &format!("*{q} = {e};"));
                            self.mix(indent, &format!("*{q}"), &t);
                        }
                    }
                }
                8 | 9 => {
                    let c = self.cond(2);
                    self.line(indent, &format!("if ({c}) {{"));
                    self.block(indent + 1);
                    if self.rng.below(2) == 0 {
                        self.line(indent, "} else {");
                        self.block(indent + 1);
                    }
                    self.line(indent, "}");
                }
                10 | 11 => {
                    let i = self.name("at");
                    let n = 1 + self.rng.below(4);
                    self.line(indent, &format!("for ({i}) in 0..{n} {{"));
                    let was = self.vars.len();
                    self.vars.push((i, Ty::Int(32, true), false));
                    self.loops += 1;
                    if self.rng.below(3) == 0 {
                        let (c, w) = (self.cond(1), self.pick(&["break", "continue"]));
                        self.line(indent + 1, &format!("if ({c}) {{ {w}; }}"));
                    }
                    self.block(indent + 1);
                    self.loops -= 1;
                    self.vars.truncate(was);
                    self.line(indent, "}");
                }
                12 => {
                    // match on an int
                    let t = self.int();
                    let ty = self.ty(&t);
                    let e = self.expr(&t, 2);
                    self.line(indent, &format!("match (@cast<{ty}>({e})) {{"));
                    let top = if t.signed() { (1u128 << (t.bits() - 1)) - 1 } else { u128::MAX >> (128 - t.bits()) };
                    let mut seen = Vec::new();
                    for _ in 0..1 + self.rng.below(3) {
                        let v = [0, 1, 2, top, top / 2][self.rng.below(5)].min(top);
                        if !seen.contains(&v) {
                            seen.push(v);
                            self.line(indent + 1, &format!("{v} => {{"));
                            self.block(indent + 2);
                            self.line(indent + 1, "},");
                        }
                    }
                    self.line(indent + 1, "default => {");
                    self.block(indent + 2);
                    self.line(indent + 1, "},");
                    self.line(indent, "}");
                }
                _ => {
                    // an enum's payload, or an optional's value, bound
                    if let Some((p, t)) = self.place(&|x| matches!(x, Ty::Opt(_)), false) {
                        let Ty::Opt(e) = t else { continue };
                        let w = self.name("w");
                        self.line(indent, &format!("val {w}: {}? = {p};", self.ty(&e)));
                        self.line(indent, &format!("if ({w}) {{"));
                        let was = self.vars.len();
                        self.vars.push((w, *e, false));
                        self.block(indent + 1);
                        self.vars.truncate(was);
                        self.line(indent, "}");
                    }
                }
            }
        }
    }

    /// the program for a seed, and whether an overflow may stop its debug build
    pub fn program(seed: u64) -> (String, bool) {
        let mut g = Wide { rng: Rng(seed | 1), out: String::new(), structs: Vec::new(), enums: Vec::new(), vars: Vec::new(), fns: Vec::new(), next: 0, loops: 0, fuel: 0, traps: seed % 3 == 0, hashed: Vec::new(), decls: String::new() };
        g.rng.next();
        let mut types = String::from("use std::io;\nuse std::simd;\n\n");
        for b in [16, 32, 64, 128] {
            types += &format!("fn bits{b}(x: f{b}) -> u{b} {{\n    if (x != x) {{ return 1; }}\n    return @bitcast<u{b}>(x);\n}}\n");
        }
        types += "\n";
        for i in 0..2 + g.rng.below(3) {
            let n = 1 + g.rng.below(6);
            let fs: Vec<Ty> = (0..n).map(|_| g.any(1)).collect();
            types += &format!("struct rec{i} {{\n");
            for (k, f) in fs.iter().enumerate() {
                types += &format!("    a{k}: {};\n", g.ty(f));
            }
            types += "}\n\n";
            g.structs.push(fs);
            if g.rng.below(3) > 0 {
                let e = g.enums.len();
                let n = 2 + g.rng.below(3);
                let vs: Vec<Vec<Ty>> = (0..n).map(|_| (0..g.rng.below(3)).map(|_| g.any(1)).collect()).collect();
                types += &format!("enum alt{e} {{\n");
                for (k, p) in vs.iter().enumerate() {
                    types += &match p.len() {
                        0 => format!("    V{k},\n"),
                        1 => format!("    V{k}: {},\n", g.ty(&p[0])),
                        _ => format!("    V{k}: ({}),\n", p.iter().map(|x| g.ty(x)).collect::<Vec<_>>().join(", ")),
                    };
                }
                types += "}\n\n";
                g.enums.push(vs);
            }
        }
        // globals: a constant and a variable of a few types
        let mut globals = String::new();
        let mut all = Vec::new();
        for _ in 0..3 + g.rng.below(5) {
            let t = g.scalar();
            let (v, mut e, var) = (g.name("g"), g.lit(&t), g.rng.below(2) == 0);
            while e.contains("@bitcast") {
                e = g.lit(&t); // (not a constant a global can start with)
            }
            globals += &format!("{} {v}: {} = {e};\n", if var { "var" } else { "val" }, g.ty(&t));
            all.push((v, t, var));
        }
        globals += "\n";
        for _ in 0..3 + g.rng.below(5) {
            let f = g.name("f");
            let ps: Vec<Ty> = (0..g.rng.below(5)).map(|_| g.any(2)).collect();
            let ret = g.any(2);
            let params: Vec<String> = ps.iter().enumerate().map(|(i, p)| format!("p{i}: {}", g.ty(p))).collect();
            let attr = ["", "", "@attributes([@noinline])\n"][g.rng.below(3)];
            let rt = g.ty(&ret);
            g.line(0, &format!("{attr}fn {f}({}) -> {rt} {{", params.join(", ")));
            g.vars = all.clone();
            g.vars.extend(ps.iter().enumerate().map(|(i, p)| (format!("p{i}"), p.clone(), false)));
            g.line(1, "var h: u64 = 14695981039346656037;");
            g.vars.push(("h".into(), Ty::Int(64, false), false));
            let k = 2 + g.rng.below(5);
            g.stmts(1, k);
            g.line(1, "sum = sum ^ h;");
            let e = g.expr(&ret, 3);
            g.line(1, &format!("return {e};"));
            g.line(0, "}\n");
            g.fns.push((f, ps, ret));
        }
        g.vars = all;
        g.line(0, "fn main() -> void {");
        g.line(1, "var h: u64 = 14695981039346656037;");
        for i in 0..10 + g.rng.below(14) {
            g.stmts(1, 1);
            g.line(1, &format!("std::println(\"{i} {{}} {{}}\", h, sum);"));
        }
        for (v, t, _) in g.vars.clone() {
            g.mix(1, &v, &t);
        }
        g.line(1, "std::println(\"end {}\", h);");
        g.line(0, "}");
        (format!("{types}{globals}var sum: u64 = 0;\n\n{}{}", g.decls, g.out), g.traps)
    }
}
