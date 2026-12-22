//! What tests/interop/inventory/rust/main.volt imports: a small crate of the everyday kind, with the
//! names Volt can't take as they are (keywords, non-ASCII ones, two types called Point).
use std::fmt;

pub mod geo {
    /// A point like super::Point, by the same name.
    #[derive(Clone, Copy, Debug, PartialEq, Default)]
    pub struct Point {
        pub x: f64,
        pub y: f64,
    }

    impl Point {
        pub fn scale(&mut self, k: f64) {
            self.x *= k;
            self.y *= k;
        }
    }

    pub fn mid(a: Point, b: Point) -> Point {
        Point { x: (a.x + b.x) / 2.0, y: (a.y + b.y) / 2.0 }
    }
}

/// Where an item is kept.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Place {
    Shelf = 1,
    /// at the back
    Back = 4,
}

#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct Point {
    pub x: i32,
    pub y: i32,
}

#[derive(Clone, Debug, PartialEq)]
pub enum InvError {
    NotFound(String),
    Full { max: usize },
    BadName,
}

impl fmt::Display for InvError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for InvError {}

pub type Result<T> = std::result::Result<T, InvError>;

#[derive(Clone, Debug, PartialEq)]
pub struct Item {
    pub id: u32,
    pub name: String,
    pub price: f64,
    pub place: Place,
    pub r#type: i32,
}

pub const MAX_ITEMS: usize = 2;
pub const MOTTO: &str = "hé \"q\" {}";

#[derive(Default)]
pub struct Inventory {
    items: Vec<Item>,
    pub title: String,
}

impl Inventory {
    pub fn named(title: &str) -> Self {
        Self { items: vec![], title: title.into() }
    }

    pub fn add(&mut self, name: &str, price: f64, place: Place) -> Result<u32> {
        if name.is_empty() {
            return Err(InvError::BadName);
        }
        if self.items.len() >= MAX_ITEMS {
            return Err(InvError::Full { max: MAX_ITEMS });
        }
        let id = self.items.len() as u32;
        self.items.push(Item { id, name: name.into(), price, place, r#type: 1 });
        Ok(id)
    }

    pub fn get(&self, name: &str) -> Result<Item> {
        self.items.iter().find(|i| i.name == name).cloned().ok_or_else(|| InvError::NotFound(name.into()))
    }

    pub fn all(&self) -> &[Item] {
        &self.items
    }

    pub fn map_prices(&mut self, f: impl Fn(f64) -> f64) {
        for i in &mut self.items {
            i.price = f(i.price);
        }
    }

    pub fn delete(&mut self, id: u32) -> bool {
        let n = self.items.len();
        self.items.retain(|i| i.id != id);
        n != self.items.len()
    }
}

pub fn quote(s: &str) -> String {
    format!("«{s}»")
}

pub fn r#match(a: i32, r#fn: i32) -> bool {
    a == r#fn
}

pub fn größe(länge: i32) -> i32 {
    länge * 2
}

pub fn swap_point(p: Point) -> Point {
    Point { x: p.y, y: p.x }
}

pub fn geo_len(p: geo::Point) -> f64 {
    p.x.hypot(p.y)
}
