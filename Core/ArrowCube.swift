import Foundation

/// Original three-dimensional arrow-clearing puzzle. Each voxel moves along
/// exactly one axis; the entire ray must be empty before it can leave.
public struct ArrowCubeBoard: Codable, Equatable, Sendable {
    public let size: Int
    public let seed: UInt64
    public let directions: [Int]
    public private(set) var removed: [Int] = []

    public init(size: Int, seed: UInt64) {
        let side = min(5, max(3, size))
        self.size = side; self.seed = seed
        let count = side * side * side
        var rng = SeededRandom(seed: seed)
        var occupied = Set(0..<count)
        var arrows = Array(repeating: 0, count: count)
        // Construct a legal clearing order first, assigning each selected
        // voxel a direction that is clear in the remaining configuration.
        while !occupied.isEmpty {
            var candidates: [(Int, Int)] = []
            for id in occupied.sorted() {
                for direction in 0..<6 where Self.clear(id, direction, side, occupied) {
                    candidates.append((id, direction))
                }
            }
            // Every nonempty finite grid has an extreme voxel with an exit.
            let choice = candidates[Int(rng.next() % UInt64(candidates.count))]
            arrows[choice.0] = choice.1
            occupied.remove(choice.0)
        }
        directions = arrows
    }

    public var total: Int { directions.count }
    public var moves: Int { removed.count }
    public var isComplete: Bool { moves == total }
    public var remaining: [Int] {
        let gone = Set(removed)
        return directions.indices.filter { !gone.contains($0) }
    }

    /// Direction order: +X, -X, +Y, -Y, +Z, -Z.
    public static func delta(_ direction: Int) -> (Int, Int, Int) {
        switch direction {
        case 0: return (1,0,0)
        case 1: return (-1,0,0)
        case 2: return (0,1,0)
        case 3: return (0,-1,0)
        case 4: return (0,0,1)
        default: return (0,0,-1)
        }
    }
    public func coordinates(_ id: Int) -> (Int, Int, Int) {
        (id % size, (id / size) % size, id / (size * size))
    }
    private static func clear(_ id: Int, _ direction: Int, _ size: Int, _ occupied: Set<Int>) -> Bool {
        let d = delta(direction)
        var x = id % size + d.0, y = (id / size) % size + d.1, z = id / (size * size) + d.2
        while x >= 0 && x < size && y >= 0 && y < size && z >= 0 && z < size {
            if occupied.contains(x + size * (y + size * z)) { return false }
            x += d.0; y += d.1; z += d.2
        }
        return true
    }
    public func canRemove(_ id: Int) -> Bool {
        guard directions.indices.contains(id), (3...5).contains(size),
              (0..<6).contains(directions[id]), !removed.contains(id) else { return false }
        return Self.clear(id, directions[id], size, Set(remaining))
    }
    @discardableResult public mutating func remove(_ id: Int) -> Bool {
        guard canRemove(id) else { return false }
        removed.append(id)
        return true
    }
    public var isValidSave: Bool {
        guard (3...5).contains(size), directions.count == size * size * size,
              directions.allSatisfy({ (0..<6).contains($0) }),
              removed.count <= total, Set(removed).count == removed.count,
              removed.allSatisfy({ directions.indices.contains($0) }) else { return false }
        // Exact seeded layout plus replay of the actual move history protects
        // against malformed or unsolvable saves without changing other games.
        guard directions == Self(size: size, seed: seed).directions else { return false }
        var occupied = Set(directions.indices)
        for id in removed {
            guard Self.clear(id, directions[id], size, occupied) else { return false }
            occupied.remove(id)
        }
        return true
    }
}
