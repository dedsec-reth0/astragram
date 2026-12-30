import Foundation

/// AstraGram: puts `own` into `other`, which Telegram ordered, by falling keys (a date, a price). Telegram's order never
/// changes: an own item goes right before the first of Telegram's with a lower key. One whose key is not known
/// (`otherKey` nil) is passed over. Of equal keys Telegram's come first.
public func astraMergedByKey<T>(_ own: [T], into other: [T], ownKey: (T) -> Int64, otherKey: (T) -> Int64?) -> [T] {
    // Sorted with the place kept, as `sorted` does not promise to.
    var left = own.enumerated().map { (offset: $0.offset, key: ownKey($0.element), item: $0.element) }.sorted(by: { lhs, rhs in
        return lhs.key != rhs.key ? lhs.key > rhs.key : lhs.offset < rhs.offset
    })[...]
    var result: [T] = []
    result.reserveCapacity(own.count + other.count)
    for item in other {
        if let key = otherKey(item) {
            while let first = left.first, first.key > key {
                result.append(first.item)
                left.removeFirst()
            }
        }
        result.append(item)
    }
    result.append(contentsOf: left.map { $0.item })
    return result
}
