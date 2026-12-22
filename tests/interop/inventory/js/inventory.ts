/**
 * What tests/interop/inventory/js/main.volt imports: a small module of the everyday kind, with the
 * names Volt can't take as they are (keywords, non-ASCII ones) and text of every kind.
 */
export enum Place { Shelf = 1, Back = 4 }

export interface Item {
  id: number;
  name: string;
  price: number;
  place: Place;
  match: number;
  fn: string;
}

export const MAX_ITEMS = 2;
export const MOTTO = "hé \"q\" {} 😀";

export class BadName extends Error {}

/** Holds items. */
export class Inventory {
  #items: Item[] = [];
  readonly title: string;
  limit: number = MAX_ITEMS;
  private secret = 1;

  constructor(title: string) {
    this.title = title;
  }

  add(name: string, price: number, place: Place = Place.Shelf): number {
    this.#items.push({ id: this.#items.length, name, price, place, match: 7, fn: "ß" });
    return this.#items.length - 1;
  }

  all(): readonly Item[] {
    return this.#items;
  }

  get total(): number {
    return this.#items.reduce((a, i) => a + i.price, 0);
  }

  mapPrices(f: (x: number) => number): void {
    for (const i of this.#items) {
      i.price = f(i.price);
    }
  }

  delete(id: number): boolean {
    return id < this.#items.length;
  }

  static named(title: string): Inventory {
    return new Inventory(title);
  }
}

export function quote(s: string): string {
  return `«${s}»`;
}

export function match(val: number, fn: number): string {
  return `${val}:${fn}`;
}

export function größe(länge: number): number {
  return länge * 2;
}

export function nul(): string {
  return "a\0😀";
}

export function split(s: string): string[] {
  return s.split(",");
}

export async function later(n: number): Promise<number> {
  return n + 1;
}
