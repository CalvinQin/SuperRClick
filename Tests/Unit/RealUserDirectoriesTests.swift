import XCTest
@testable import Shared

final class RealUserDirectoriesTests: XCTestCase {
    private func url(_ path: String) -> URL {
        URL(fileURLWithPath: path, isDirectory: true)
    }

    func testExternalVolumeRootsKeepsOnlyTopLevelVolumes() {
        let roots = RealUserDirectories.externalVolumeRoots(from: [
            url("/"),
            url("/Volumes/KIOXIA"),
            url("/System/Volumes/Data"),
            url("/Volumes/.timemachine"),
            url("/Volumes/Backup Disk"),
            url("/Volumes/KIOXIA/nested"),
            url("/Volumes")
        ])

        XCTAssertEqual(roots.map(\.path), ["/Volumes/Backup Disk", "/Volumes/KIOXIA"])
        XCTAssertTrue(roots.allSatisfy(\.hasDirectoryPath))
    }

    func testExternalVolumeRootsRemovesDuplicates() {
        let roots = RealUserDirectories.externalVolumeRoots(from: [
            url("/Volumes/KIOXIA"),
            URL(fileURLWithPath: "/Volumes/KIOXIA/"),
            url("/Volumes/KIOXIA/./")
        ])

        XCTAssertEqual(roots.map(\.path), ["/Volumes/KIOXIA"])
    }

    func testFinderSyncRootsStartWithHomeAndAppendVolumes() {
        let roots = RealUserDirectories.finderSyncRoots(
            homeDirectory: url("/Users/tester"),
            externalVolumes: [url("/Volumes/KIOXIA"), url("/Volumes/SD Card")]
        )

        XCTAssertEqual(roots.map(\.path), ["/Users/tester", "/Volumes/KIOXIA", "/Volumes/SD Card"])
    }

    func testFinderSyncRootsWithoutVolumesIsHomeOnly() {
        let roots = RealUserDirectories.finderSyncRoots(
            homeDirectory: url("/Users/tester"),
            externalVolumes: []
        )

        XCTAssertEqual(roots.map(\.path), ["/Users/tester"])
    }

    func testFinderSyncRootsRemovesDuplicates() {
        let roots = RealUserDirectories.finderSyncRoots(
            homeDirectory: url("/Users/tester"),
            externalVolumes: [url("/Users/tester/"), url("/Volumes/KIOXIA"), URL(fileURLWithPath: "/Volumes/KIOXIA/")]
        )

        XCTAssertEqual(roots.map(\.path), ["/Users/tester", "/Volumes/KIOXIA"])
    }

    /// Smoke test against the live system: whatever is mounted, only direct
    /// children of /Volumes are returned (on CI this is often empty).
    func testMountedExternalVolumesReturnsOnlyVolumesChildren() {
        let roots = RealUserDirectories.mountedExternalVolumes()

        XCTAssertTrue(roots.allSatisfy { $0.pathComponents.count == 3 && $0.path.hasPrefix("/Volumes/") })
    }
}
