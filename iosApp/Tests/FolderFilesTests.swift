import XCTest

final class FolderFilesTests: XCTestCase {
    private var folder: URL!
    private var files: FolderFiles!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        files = FolderFiles(bookmark: try FolderFiles.bookmark(for: folder)) { $0.hasPrefix("sync-") && $0.hasSuffix(".json") }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testEachDeviceSeesItsOwnFileAndTheOthers() throws {
        XCTAssertNil(try files.read(own: "sync-a.json").own)
        try files.write("mine", to: "sync-a.json")
        try files.write("theirs", to: "sync-b.json")
        try Data("other".utf8).write(to: folder.appendingPathComponent("Notes.json"))
        let listing = try files.read(own: "sync-a.json")
        XCTAssertEqual(listing.own, "mine")
        XCTAssertEqual(listing.others, ["theirs"])
        try files.write("mine again", to: "sync-a.json")
        XCTAssertEqual(try files.read(own: "sync-a.json").own, "mine again")
    }

    func testOnlyAnotherDevicesChangeShows() throws {
        try files.write("mine", to: "sync-a.json")
        try files.write("theirs", to: "sync-b.json")
        let before = try files.read(own: "sync-a.json").signature
        XCTAssertEqual(try files.signature(except: "sync-a.json"), before)
        try files.write("mine, longer", to: "sync-a.json")
        XCTAssertEqual(try files.signature(except: "sync-a.json"), before)
        try files.write("theirs, longer", to: "sync-b.json")
        XCTAssertNotEqual(try files.signature(except: "sync-a.json"), before)
    }

    func testDeletesOnlyTheFileNamed() throws {
        try files.write("mine", to: "sync-a.json")
        try files.write("theirs", to: "sync-b.json")
        try files.delete("sync-a.json")
        try files.delete("sync-c.json")
        let listing = try files.read(own: "sync-a.json")
        XCTAssertNil(listing.own)
        XCTAssertEqual(listing.others, ["theirs"])
    }

    func testLeavingReadsOnlyThisDevicesFile() throws {
        try files.write("mine", to: "sync-a.json")
        try files.write("theirs", to: "sync-b.json")
        let own = try files.read(own: "sync-a.json", others: false)
        XCTAssertEqual(own.own, "mine")
        XCTAssertEqual(own.others, [])
        XCTAssertEqual(own.unread, 0)

        // Stopped: the others aren't waited for, and count as not read yet.
        let reads = FolderFiles.Reads()
        reads.stop()
        let stopped = try files.read(own: "sync-a.json", reads: reads)
        XCTAssertEqual(stopped.own, "mine")
        XCTAssertEqual(stopped.others, [])
        XCTAssertEqual(stopped.unread, 1)
        reads.reset()
        XCTAssertEqual(try files.read(own: "sync-a.json", reads: reads).others, ["theirs"])
    }

    func testAFileOutsideICloudIsNotUploading() throws {
        try files.write("mine", to: "sync-a.json")
        XCTAssertFalse(try files.isUploading("sync-a.json"))
    }

    func testAFolderThatIsGoneIsAnError() throws {
        try FileManager.default.removeItem(at: folder)
        XCTAssertThrowsError(try files.read(own: "sync-a.json"))
    }
}
