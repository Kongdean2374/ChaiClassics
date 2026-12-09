import XCTest
@testable import ChaiCore

final class ArrowCubeTests: XCTestCase {
    func testSeededBoardsAlwaysClearAndRoundTrip() throws {
        for size in 3...5 {
            for seed in [UInt64(0), 42, 999] {
                var board = ArrowCubeBoard(size: size, seed: seed)
                XCTAssertEqual(board, ArrowCubeBoard(size: size, seed: seed))
                XCTAssertTrue(board.isValidSave)
                while !board.isComplete {
                    let id = try XCTUnwrap(board.remaining.first(where: board.canRemove))
                    XCTAssertTrue(board.remove(id))
                    XCTAssertFalse(board.remove(id))
                }
                XCTAssertEqual(board.moves, size * size * size)
                XCTAssertTrue(board.isValidSave)
                XCTAssertEqual(try JSONDecoder().decode(ArrowCubeBoard.self, from: JSONEncoder().encode(board)), board)
            }
        }
    }
    func testBlockedMoveAndPartialProgress() throws {
        var board = ArrowCubeBoard(size: 4, seed: 42)
        let blocked = try XCTUnwrap(board.remaining.first(where: { !board.canRemove($0) }))
        let original = board
        XCTAssertFalse(board.remove(blocked))
        XCTAssertFalse(board.remove(-1))
        XCTAssertEqual(board, original)
        XCTAssertTrue(board.remove(try XCTUnwrap(board.remaining.first(where: board.canRemove))))
        XCTAssertTrue(board.isValidSave)
        XCTAssertEqual(try JSONDecoder().decode(ArrowCubeBoard.self, from: JSONEncoder().encode(board)), board)
    }
    func testOld25GameArchivePreservesArrowCube() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try SaveStore(directory: directory)
        let board = try XCTUnwrap(ExpandedGameSave(game: .arrowCube, seed: 42, difficulty: .easy))
        try store.save(board, namespace: "arrowcube")
        let transfer = try GameDataTransferStore(directory: directory)
        let old = GameDataArchive(scope: .all, preferences: .init(), games: GameID.released25Games.map { GameArchiveEntry(gameID: $0, payload: nil) }, metadata: .init())
        try transfer.applyArchive(JSONEncoder().encode(old))
        XCTAssertEqual(try store.load(ExpandedGameSave.self, namespace: "arrowcube"), board)
    }
}
