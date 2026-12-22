"""What tests/interop/inventory/python/main.volt imports: a small module of the everyday kind, with the
names Volt can't take as they are (keywords, non-ASCII ones) and text of every kind."""
from __future__ import annotations

import enum
from dataclasses import dataclass, field
from typing import Callable, Optional

MAX_ITEMS = 2
MOTTO = 'hé "q" {} 😀'


class Place(enum.Enum):
    """where an item is kept"""

    SHELF = 1
    BACK = 4


class BadName(ValueError):
    pass


@dataclass
class Item:
    id: int
    name: str
    price: float
    place: Place = Place.SHELF
    tags: list[str] = field(default_factory=list)
    match: int = 7


class Inventory:
    """Holds items."""

    title: str
    limit: int

    def __init__(self, title: str, *, limit: int = MAX_ITEMS) -> None:
        self.title = title
        self.limit = limit
        self._items: list[Item] = []

    def add(self, name: str, price: float, place: Place = Place.SHELF) -> int:
        self._items.append(Item(len(self._items), name, price, place, ["a", "ß"]))
        return len(self._items) - 1

    def find(self, name: str) -> Item | None:
        return next((i for i in self._items if i.name == name), None)

    @property
    def total(self) -> float:
        return sum(i.price for i in self._items)

    def map_prices(self, f: Callable[[float], float]) -> None:
        for i in self._items:
            i.price = f(i.price)

    def delete(self, id: int) -> bool:
        return id < len(self._items)


def quote(s: str) -> str:
    return f"«{s}»"


def match(this: int, val: int) -> str:
    return f"{this}:{val}"


def größe(länge: int) -> int:
    return länge * 2


def nul() -> str:
    return "a\0😀"


def split(s: str) -> list[str]:
    return s.split(",")


def rev(b: bytes) -> bytes:
    return b[::-1]


def opt(b: bool) -> Optional[str]:
    return "yes" if b else None
