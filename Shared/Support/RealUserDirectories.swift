import Darwin
import Foundation

public enum RealUserDirectories {
    public static func homeDirectory(fileManager: FileManager = .default) -> URL {
        if let passwdEntry = getpwuid(getuid()) {
            return URL(fileURLWithPath: String(cString: passwdEntry.pointee.pw_dir), isDirectory: true)
                .standardizedFileURL
        }

        return fileManager.homeDirectoryForCurrentUser.standardizedFileURL
    }

    public static func desktop(fileManager: FileManager = .default) -> URL {
        homeDirectory(fileManager: fileManager).appendingPathComponent("Desktop", isDirectory: true)
    }

    public static func documents(fileManager: FileManager = .default) -> URL {
        homeDirectory(fileManager: fileManager).appendingPathComponent("Documents", isDirectory: true)
    }

    public static func downloads(fileManager: FileManager = .default) -> URL {
        homeDirectory(fileManager: fileManager).appendingPathComponent("Downloads", isDirectory: true)
    }

    public static func knownRoots(fileManager: FileManager = .default) -> [MonitoredFolderPreset: URL] {
        [
            .desktop: desktop(fileManager: fileManager),
            .documents: documents(fileManager: fileManager),
            .downloads: downloads(fileManager: fileManager)
        ]
    }

    public static func url(for preset: MonitoredFolderPreset, fileManager: FileManager = .default) -> URL? {
        knownRoots(fileManager: fileManager)[preset]
    }

    /// Volumes currently mounted under `/Volumes`, such as USB disks, SD cards,
    /// network shares and disk images. The startup volume (`/`) is not included,
    /// because the user's home directory is already registered on its own.
    public static func mountedExternalVolumes(fileManager: FileManager = .default) -> [URL] {
        let mounted = fileManager.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: [.skipHiddenVolumes]
        ) ?? []
        return externalVolumeRoots(from: mounted)
    }

    /// Keeps only top-level mount points directly under `/Volumes`, skipping hidden
    /// entries (for example `.timemachine`), removing duplicates and sorting by path.
    public static func externalVolumeRoots(from mountedVolumeURLs: [URL]) -> [URL] {
        var seenPaths = Set<String>()
        return mountedVolumeURLs
            .map { $0.standardizedFileURL }
            .filter { url in
                let components = url.pathComponents
                guard components.count == 3,
                      components[0] == "/",
                      components[1] == "Volumes",
                      !components[2].hasPrefix(".") else {
                    return false
                }
                return seenPaths.insert(url.path).inserted
            }
            .map { URL(fileURLWithPath: $0.path, isDirectory: true) }
            .sorted { $0.path < $1.path }
    }

    /// Directories the Finder Sync extension registers with `FIFinderSyncController`:
    /// the user's home directory plus every mounted external volume.
    public static func finderSyncRoots(
        homeDirectory: URL = homeDirectory(),
        externalVolumes: [URL] = mountedExternalVolumes()
    ) -> [URL] {
        var seenPaths = Set<String>()
        return ([homeDirectory] + externalVolumes)
            .map { URL(fileURLWithPath: $0.standardizedFileURL.path, isDirectory: true) }
            .filter { seenPaths.insert($0.path).inserted }
    }

    public static func migrateSandboxedURLIfNeeded(_ url: URL, fileManager: FileManager = .default) -> URL {
        let normalizedURL = url.standardizedFileURL.resolvingSymlinksInPath()
        let normalizedPath = normalizedURL.path(percentEncoded: false)

        guard normalizedPath.contains("/Library/Containers/"),
              normalizedPath.contains("/Data/") else {
            return normalizedURL
        }

        for (_, realURL) in knownRoots(fileManager: fileManager) {
            let suffix = "/Data/\(realURL.lastPathComponent)"
            if normalizedPath.hasSuffix(suffix) || normalizedPath.hasSuffix(suffix + "/") {
                return realURL.standardizedFileURL
            }
        }

        return normalizedURL
    }
}
