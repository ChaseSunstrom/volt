// What tests/interop/inventory/swift/main.volt imports: a small library of the everyday kind, with the
// names Volt can't take as they are (keywords, Swift's own in backticks, non-ASCII ones).

/// Where an item is kept.
public enum Place: Int { case shelf = 1; case back = 4 }

public struct Point { public var x: Int32; public var y: Int32 }

public struct Item {
  public var id: Int
  public var name: String
  public var price: Double
  public var `func`: Int = 7
}

public enum InvError: Error { case badName, full(max: Int) }

public let maxItems = 2
public let motto = "hé \"q\" {}"

/// Holds items.
public final class Inventory {
  private var items: [Item] = []
  public let title: String

  public init(title: String) { self.title = title }

  public func add(_ name: String, price: Double, at place: Place = .shelf) throws -> Int {
    if name.isEmpty { throw InvError.badName }
    if items.count >= maxItems { throw InvError.full(max: maxItems) }
    items.append(Item(id: items.count, name: name, price: price)); return items.count - 1
  }

  public func find(_ name: String) -> Item? { items.first { $0.name == name } }
  public var total: Double { items.reduce(0) { $0 + $1.price } }
  public func delete(id: Int) -> Bool { id < items.count }
}

public func quote(_ s: String) -> String { "«\(s)»" }
public func größe(_ länge: Int) -> Int { länge * 2 }
public func `match`(fn: Int, val: Int) -> String { "\(fn):\(val)" }
public func swapPoint(_ p: Point) -> Point { Point(x: p.y, y: p.x) }
public func nul() -> String { "a\0😀" }
public func one() -> Int { 1 }; public func two() -> Int { 2 }
