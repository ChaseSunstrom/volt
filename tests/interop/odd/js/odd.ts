// A module with members Volt can't take, or takes only part of, in the forms TypeScript has: each
// once kept the whole module out (or lost more than itself). See main.volt.
import type { Unknown } from "./nowhere"

// a lone default, with no name to call it by
export default class {
  x = 1
}

// a quote, a brace and a slash in regular expressions and templates
const quotes = /["'`{]/g
const slash = /[/"]\//
const nested = `${[1, 2].map((x) => { return `<${x}>` }).join("}")}`

export function clean(s: string): string {
  return s.replace(quotes, "-") + nested + slash.test("//")
}

// enums: text, members made from others, names from values, and one that isn't exported
export enum Text { A = "a", B = "b" }
export enum Flags { None = 0, Read = 1 << 0, Write = 1 << 1, Both = Read | Write, Next }
export enum Kind { Low = 0x10, High, Same = 16, match = 40, match_ }
export enum Never {}
enum Own { P = 3, Q }

export function texts(): string {
  return Text.A + Text.B + Flags.Both + Flags.Next + Own.Q
}

export function named(k: Kind): string {
  return Kind[k]
}

// parameter properties and a namespace, which node's type stripping alone refuses
namespace Inner {
  export const base = 5
}

export class Rect {
  static made: number = 0
  sides: number[] = []
  square: boolean = 1 < 2

  constructor(public width: number, readonly name: string = "rect", private inset?: number) {
    Rect.made++
  }

  area(): number { return this.width * Inner.base - (this.inset ?? 0) }

  *each(): Generator<number> { yield this.width }

  is_null(): boolean { return true }

  match(match: number, match_: number): number { return match - match_ }
}

// types and names that are one in Volt, or Volt's own words
export class match {
  type: number = 6
}
export class match_ {}
export interface Pair { match: number; match_: number }

export interface Point { x: number; y: number }
export function Point(x: number): Point {
  return { x, y: 0 }
}
export function moved(p: Point): Point {
  return { x: p.x + 1, y: p.y }
}

// overloads, a generator, a this parameter, types Volt doesn't have
export function same(x: number): number
export function same(x: string): string
export function same(x: any): any {
  return x
}
export function* counting(): Generator<number> { yield 1 }
export function later(this: unknown, x: number): number { return x }
export function shape(): { x: number } { return { x: 1 } }
export function other(x: Unknown): number { return 1 }
export const { left, right } = { left: 1, right: 2 }

// named as the import is
export function odd(x: number): boolean { return x % 2 === 1 }

// exported by a list
function listed(x: number): number { return x + 1 }
class Local {
  n: number = 7
  self(): Local { return this }
}
export { listed, Local as Shown }
export { one, two as three } from "./nowhere"
export * from "./nowhere"
