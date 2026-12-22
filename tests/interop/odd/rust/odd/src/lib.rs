//! What tests/interop/odd/rust/main.volt imports: a crate with members Volt can't take, or can only
//! take part of, each of which once kept the whole crate out.
use std::borrow::Cow;
use std::collections::{BTreeSet, HashMap};
use std::rc::Rc;

/// Not Clone (nor Copy): only lent.
pub struct Tag {
    pub text: String,
    id: i32,
}

impl Tag {
    pub fn id(&self) -> i32 {
        self.id
    }
}

pub fn tag() -> Tag {
    Tag { text: "kept".into(), id: 19 }
}

/// Not Clone either, but plain: Volt copies it field by field.
#[derive(Debug, PartialEq)]
pub struct Spot {
    pub x: i32,
}

#[derive(Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Kind {
    Big,
    Small,
}

pub type Hook = Box<dyn Fn(i32) -> i32>;

/// A struct Volt holds by a handle (kept is private), with a public field of every kind.
pub struct Bag {
    pub raw: Option<Vec<u8>>,
    pub words: Option<Vec<String>>,
    pub spot: Box<Spot>,
    pub near: Option<Box<Spot>>,
    pub shared: Rc<Tag>,
    pub pair: (i32, Tag),
    pub maybe: Option<(String, i32)>,
    pub counts: Option<HashMap<String, i32>>,
    pub spots: HashMap<String, Spot>,
    pub kinds: BTreeSet<Kind>,
    pub parsed: Result<i32, String>,
    pub label: Cow<'static, str>,
    pub hook: Hook,
    pub hooks: Option<Hook>,
    kept: i32,
}

pub fn bag() -> Bag {
    Bag {
        raw: Some(vec![1, 2, 3]),
        words: Some(vec!["a".into(), "b".into()]),
        spot: Box::new(Spot { x: 4 }),
        near: Some(Box::new(Spot { x: 5 })),
        shared: Rc::new(Tag { text: "shared".into(), id: 6 }),
        pair: (7, Tag { text: "paired".into(), id: 8 }),
        maybe: Some(("maybe".into(), 9)),
        counts: Some(HashMap::from([("ten".into(), 10)])),
        spots: HashMap::from([("here".into(), Spot { x: 11 })]),
        kinds: BTreeSet::from([Kind::Small]),
        parsed: Err("not a number".into()),
        label: Cow::Borrowed("label"),
        hook: Box::new(|x| x + 1),
        hooks: None,
        kept: 12,
    }
}

impl Bag {
    pub fn kept(&self) -> i32 {
        self.kept
    }

    pub fn hooked(&self, x: i32) -> i32 {
        (self.hook)(x)
    }
}

/// A generic type's field, read as what each instance has there.
pub struct Slot<T> {
    pub value: T,
    pub other: Option<T>,
    uses: i32,
}

impl<T> Slot<T> {
    pub fn new(value: T) -> Self {
        Slot { value, other: None, uses: 1 }
    }

    pub fn uses(&self) -> i32 {
        self.uses
    }
}

/// No reference to a field of it can be made.
#[repr(C, packed)]
pub struct Packed {
    pub flag: u8,
    pub size: u32,
    pub spot: Spot,
}

pub fn packed() -> Packed {
    Packed { flag: 1, size: 13, spot: Spot { x: 14 } }
}

/// Methods named by Rust's keywords, and Volt's.
pub trait Piece {
    fn r#move(&self, by: i32) -> i32;
    fn r#match(&self, r#in: i32) -> i32 {
        self.r#move(r#in) + 1
    }
}

pub fn play(p: &dyn Piece) -> i32 {
    p.r#move(2) * 100 + p.r#match(3)
}

/// References to numbers, chars and Strings, which aren't the values themselves.
pub struct Row {
    ints: Vec<i32>,
    name: String,
}

pub fn row() -> Row {
    Row { ints: vec![15, 17, 16], name: "row".into() }
}

impl Row {
    pub fn has(&self, x: &i32) -> bool {
        self.ints.contains(x)
    }

    pub fn top(&self) -> Option<&i32> {
        self.ints.iter().max()
    }

    pub fn first(&self) -> &i32 {
        &self.ints[0]
    }

    pub fn name(&self) -> &String {
        &self.name
    }

    pub fn count(&self, f: impl Fn(&i32) -> bool) -> i32 {
        self.ints.iter().filter(|x| f(x)).count() as i32
    }
}

pub fn starts(word: &String, c: &char) -> bool {
    word.starts_with(*c)
}

pub fn double(x: &mut i32) {
    *x *= 2;
}

/// Named as the crate (and the import) is.
pub fn odd(x: i32) -> bool {
    x % 2 != 0
}

/// Its instances can be copied when T can.
#[derive(Clone)]
pub struct Boxed<T> {
    pub value: T,
}

impl<T> Boxed<T> {
    pub fn new(value: T) -> Self {
        Boxed { value }
    }
}

// Names that are one in Volt: match is a word of its own there, so match_ is what it's called.

#[derive(Clone, Copy, PartialEq)]
#[allow(non_camel_case_types)]
pub enum Word {
    r#match,
    match_,
    Other,
}

pub fn word(w: Word) -> i32 {
    w as i32
}

pub fn next_word(w: Word) -> Word {
    if w == Word::r#match { Word::match_ } else { Word::Other }
}

pub fn minus(r#match: i32, match_: i32) -> i32 {
    r#match - match_
}

#[derive(Clone, Copy)]
pub struct Match {
    pub r#match: i32,
    pub match_: i32,
}

pub fn matched() -> Match {
    Match { r#match: 6, match_: 7 }
}

/// A type and a function, or a module and a function, of one name.
#[allow(non_camel_case_types)]
pub struct token {
    pub at: i32,
}

pub fn token() -> token {
    token { at: 8 }
}

pub fn a_token() -> token {
    token()
}

pub mod spawn {
    pub fn spawn() -> i32 {
        9
    }
}

pub fn spawn(x: i32) -> i32 {
    x
}

/// An error that may get more variants, with an Other of its own (the glue's for those is Other_).
#[derive(Debug)]
#[non_exhaustive]
pub enum Trouble {
    Code(i32),
    Other(String),
}

impl std::fmt::Display for Trouble {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str("trouble")
    }
}

impl std::error::Error for Trouble {}

pub fn trouble(x: i32) -> Result<i32, Trouble> {
    match x {
        0 => Ok(11),
        1 => Err(Trouble::Code(12)),
        _ => Err(Trouble::Other("thirteen".into())),
    }
}

/// try_ forms of the crate's own, where the glue would make one.
pub struct Queue {
    left: i32,
}

impl Queue {
    pub fn new(left: i32) -> Self {
        Queue { left }
    }

    pub fn take(&mut self) -> i32 {
        self.try_take().expect("empty")
    }

    pub fn try_take(&mut self) -> Result<i32, String> {
        if self.left == 0 {
            return Err("nothing left".into());
        }
        self.left -= 1;
        Ok(self.left)
    }
}

pub fn open(x: i32) -> i32 {
    x
}

pub fn try_open(x: i32) -> Option<i32> {
    (x > 0).then_some(x)
}

/// The name of the glue's own error set.
#[allow(non_camel_case_types)]
pub struct rust_error {
    pub text: String,
}
