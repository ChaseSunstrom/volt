"""A module with members Volt can't take, or takes only part of: each once kept the whole module out
(or lost more than itself)."""

from __future__ import annotations

import enum
import typing

if typing.TYPE_CHECKING:
    from nowhere import Unknown

# what a module prints while it's imported isn't a declaration
print("func\todd\tfn", end="")

HUGE = 2**70
TINY = 1e-7
LAST = -(2**63)


class Wide(enum.IntEnum):
    SMALL = 1
    TOP = 2**64 - 1


class Wider(enum.Enum):
    LOW = -1
    TOP = 2**64 - 1


class Named(str, enum.Enum):
    """No values: only a base."""

    def label(self) -> str:
        return self.value.upper()


class Word(Named):
    match = "a"
    match_ = "b"
    größe = "c"


class match:
    """Named as a Volt keyword is, with methods one in Volt."""

    type: int = 5
    later: Unknown

    def go(self, match: int, match_: int, items: list[int], items_l: int) -> int:
        items.append(0)
        return match * 1000 + match_ * 100 + items[0] * 10 + items_l

    def new(self) -> int:
        return 6

    def is_null(self) -> bool:
        return True

    @staticmethod
    def made() -> match:
        return match()


class match_(match):
    pass


class größe(match):
    """made is here too, as it is in match."""


class Pair(typing.NamedTuple):
    a: int
    b: str = "b"


def odd(x: int) -> bool:
    """Named as the module (and the import) is."""
    return x % 2 != 0


def wide(x: Wide) -> Wide:
    return x


def wider(x: Wider) -> Wider:
    return x


def word(x: Word) -> str:
    return x.label()


def defaults(a: int, b: int = None, c: float = 1e-3, d: int = 2**70) -> float:
    return a + c


def checked(x: typing.Annotated[int, []], y: Unknown) -> int:
    return x


def noted(x: typing.Annotated[int, "a note"]) -> int:
    return x
