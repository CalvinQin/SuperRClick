import AppKit
import FinderSync
import Foundation
import Shared
import UserNotifications

public final class SuperRClickFinderSync: FIFinderSync {
    private enum Constants {
        static let appGroupID = "group.com.haoqiqin.superrclick"
        static let debugLogFileName = "finder-sync-debug.log"
    }

    private let menuComposer = SuperRClickFinderMenuComposer()
    private var lastPresentedContext: SuperRClickFinderContext?
    /// Title → ActionID.rawValue lookup table, rebuilt every time a menu is presented.
    /// This is the ultimate fallback when macOS strips representedObject from menu items.
    private var titleToActionID: [String: String] = [:]

    public override init() {
        super.init()
        configureMonitoredDirectories()
        observeVolumeChanges()
        let controller = FIFinderSyncController.default()
        let dirs = controller.directoryURLs.map(\.path).joined(separator: "\n  ")
        let msg = "[SuperRClickFinderSync] init at \(Date())\nMonitored directories:\n  \(dirs)"
        NSLog("%@", msg)
        debugLog(msg)
    }

    public override var toolbarItemName: String {
        "Super RClick"
    }

    public override var toolbarItemToolTip: String {
        "Quick Finder actions for files and folders"
    }

    public override var toolbarItemImage: NSImage {
        SuperRClickFinderMenuComposer.image(named: "brand", size: 20)
    }

    public override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        let context = SuperRClickFinderContext(
            menuKind: SuperRClickFinderMenuKind(menuKind),
            targetedURL: controller.targetedURL(),
            selectedItemURLs: controller.selectedItemURLs() ?? [],
            monitoredDirectoryURLs: Array(controller.directoryURLs)
        )

        lastPresentedContext = context
        titleToActionID.removeAll()

        let menu = menuComposer.makeMenu(for: context, target: self)
        
        let selectedPaths = context.selectedItemURLs.map(\.path).joined(separator: ", ")
        debugLog("[menu] Kind=\(menuKind.rawValue) targeted=\(context.targetedURL?.path ?? "nil") selected=[\(selectedPaths)]")

        let finalMenu: NSMenu
        if menu.numberOfItems == 0 {
            debugLog("[menu] empty → using fallback menu")
            finalMenu = fallbackMenu()
        } else {
            finalMenu = menu
        }
        
        // Build title→actionID lookup as ultimate fallback
        buildTitleLookup(menu: finalMenu)
        debugLog("[menu] titleToActionID has \(titleToActionID.count) entries")
        return finalMenu
    }
    
    /// Builds a title → action ID lookup table for fallback resolution.
    private func buildTitleLookup(menu: NSMenu) {
        for item in menu.items {
            if let rawValue = item.representedObject as? String {
                titleToActionID[item.title] = rawValue
            }
            if let submenu = item.submenu {
                buildTitleLookup(menu: submenu)
            }
        }
    }

    public override func beginObservingDirectory(at url: URL) {
        // Do NOT reconfigure here — it causes an infinite reconfiguration loop on macOS 26
        debugLog("[SuperRClickFinderSync] beginObservingDirectory: \(url.path)")
    }

    public override func endObservingDirectory(at url: URL) {
        debugLog("[SuperRClickFinderSync] endObservingDirectory: \(url.path)")
    }

    @objc func handleMenuAction(_ sender: NSMenuItem) {
        // Strategy: try representedObject first, then fall back to title lookup
        let rawValue: String
        
        if let obj = sender.representedObject as? String, !obj.isEmpty {
            rawValue = obj
            debugLog("[handleMenuAction] resolved via representedObject: \(rawValue)")
        } else if let resolved = titleToActionID[sender.title] {
            rawValue = resolved
            debugLog("[handleMenuAction] resolved via title fallback: '\(sender.title)' → \(rawValue)")
        } else {
            debugLog("[handleMenuAction] FAILED to resolve action for title='\(sender.title)' tag=\(sender.tag) representedObject=\(String(describing: sender.representedObject))")
            return
        }

        let context = currentContext()
        debugLog("[handleMenuAction] performing action=\(rawValue) with \(context.effectiveSelectionURLs.count) URLs: \(context.effectiveSelectionURLs.map(\.path))")
        perform(actionRawValue: rawValue, with: context)
    }

    private func configureMonitoredDirectories() {
        let controller = FIFinderSyncController.default()
        // Global mode: monitor the entire home directory plus every mounted external
        // volume (/Volumes/*), no user config needed.
        let roots = RealUserDirectories.finderSyncRoots()
        let rootPaths = Set(roots.map(\.path))
        let currentPaths = Set(controller.directoryURLs.map { $0.standardizedFileURL.path })
        // Only reassign when the set really changed: reassigning makes Finder call
        // begin/endObservingDirectory again for every root.
        guard rootPaths != currentPaths else {
            debugLog("[SuperRClickFinderSync] monitored roots unchanged: \(roots.map(\.path))")
            return
        }
        controller.directoryURLs = Set(roots)
        debugLog("[SuperRClickFinderSync] global mode — monitoring: \(roots.map(\.path))")
    }

    /// Refreshes the monitored roots when a disk, network share or disk image is
    /// mounted, unmounted or renamed, so Finder menus follow external volumes.
    /// Selector-based observers are removed automatically when this object is
    /// deallocated, so no explicit removeObserver is needed.
    private func observeVolumeChanges() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ] {
            center.addObserver(self, selector: #selector(volumesDidChange(_:)), name: name, object: nil)
        }
    }

    @objc private func volumesDidChange(_ notification: Notification) {
        let path = (notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path ?? "?"
        debugLog("[SuperRClickFinderSync] \(notification.name.rawValue): \(path)")
        configureMonitoredDirectories()
    }

    private func fallbackMenu() -> NSMenu {
        let menu = NSMenu(title: "Super RClick")

        let openPreferences = NSMenuItem(
            title: "打开 Super RClick",
            action: #selector(handleMenuAction(_:)),
            keyEquivalent: ""
        )
        openPreferences.target = self
        openPreferences.representedObject = "utility:open-preferences"
        SuperRClickFinderMenuComposer.setImage(SuperRClickFinderMenuComposer.image(named: "gearshape"), on: openPreferences)
        menu.addItem(openPreferences)

        let refreshTargets = NSMenuItem(
            title: "刷新监控目录",
            action: #selector(handleMenuAction(_:)),
            keyEquivalent: ""
        )
        refreshTargets.target = self
        refreshTargets.representedObject = "utility:refresh-targets"
        SuperRClickFinderMenuComposer.setImage(SuperRClickFinderMenuComposer.image(named: "arrow.clockwise"), on: refreshTargets)
        menu.addItem(refreshTargets)

        return menu
    }

    // condensedMonitoredDirectories removed — macOS 26 requires explicit directory registration

    private func currentContext() -> SuperRClickFinderContext {
        if let lastPresentedContext {
            return lastPresentedContext
        }

        let controller = FIFinderSyncController.default()
        return SuperRClickFinderContext(
            menuKind: .items,
            targetedURL: controller.targetedURL(),
            selectedItemURLs: controller.selectedItemURLs() ?? [],
            monitoredDirectoryURLs: Array(controller.directoryURLs)
        )
    }

    private func perform(actionRawValue: String, with context: SuperRClickFinderContext) {
        if actionRawValue.hasPrefix("new-") {
            handleNewFileAction(rawValue: actionRawValue, context: context)
            return
        }
        
        if actionRawValue.hasPrefix("custom-") {
            handleCustomAction(rawValue: actionRawValue, context: context)
            return
        }

        switch actionRawValue {
        case BuiltInActionCatalog.copyFullPath.id.rawValue,
             BuiltInActionCatalog.copyPOSIXPath.id.rawValue:
            copyPaths(for: context.effectiveSelectionURLs)
        case BuiltInActionCatalog.copyShellEscapedPath.id.rawValue:
            copyShellEscapedPaths(for: context.effectiveSelectionURLs)
        case BuiltInActionCatalog.openTerminalHere.id.rawValue:
            withSecurityScopedAccess(to: context.effectiveSelectionURLs) {
                openTerminalHere(for: context.effectiveSelectionURLs.first)
            }
        case BuiltInActionCatalog.batchRename.id.rawValue:
            triggerBatchRename(from: context)
        case AIActionCatalog.smartRename.rawValue,
             AIActionCatalog.autoTag.rawValue,
             AIActionCatalog.ocrExtract.rawValue,
             AIActionCatalog.removeBackground.rawValue:
            triggerAIAction(actionID: actionRawValue, context: context)
        case BuiltInActionCatalog.compressItems.id.rawValue:
            withSecurityScopedAccess(to: context.effectiveSelectionURLs) {
                compressItems(context.effectiveSelectionURLs)
            }
        case BuiltInActionCatalog.convertImage.id.rawValue:
            withSecurityScopedAccess(to: context.effectiveSelectionURLs) {
                convertImages(context.effectiveSelectionURLs, targetFormat: "png")
            }
        case _ where actionRawValue.hasPrefix("convert-image:"):
            let format = String(actionRawValue.dropFirst("convert-image:".count))
            withSecurityScopedAccess(to: context.effectiveSelectionURLs) {
                convertImages(context.effectiveSelectionURLs, targetFormat: format)
            }
        case BuiltInActionCatalog.copySelectedText.id.rawValue:
            logPlaceholder("Copy Selected Text", context: context)
        case "utility:reveal-in-finder":
            revealInFinder(context.effectiveSelectionURLs)
        case "utility:open-preferences":
            openPreferencesApp()
        case "utility:refresh-targets":
            configureMonitoredDirectories()
            logPlaceholder("Refresh Monitored Folders", context: context)
        default:
            logPlaceholder("Unknown Action", context: context)
        }
    }

    private func handleNewFileAction(rawValue: String, context: SuperRClickFinderContext) {
        let targetDir: URL
        if let first = context.effectiveSelectionURLs.first {
            targetDir = first.hasDirectoryPath ? first : first.deletingLastPathComponent()
        } else if let targeted = context.targetedURL {
            targetDir = targeted
        } else {
            debugLog("[newFile] no target directory available, aborting")
            return
        }

        let ext = rawValue.replacingOccurrences(of: "new-", with: "")
        debugLog("[newFile] creating .\(ext) in \(targetDir.path)")

        let preferredURL = targetDir.appendingPathComponent("Untitled.\(ext)")
        let fileData = NewFileData.contents(forExtension: ext)
        debugLog("[newFile] initial document data (\(fileData.count) bytes)")

        // Publish exclusively: existing files and dangling symlinks keep their data,
        // even if they appeared after the menu was opened.
        do {
            let createdURL = try ExclusiveFileOutput.write(fileData, preferredURL: preferredURL, suffixSeparator: " ")
            NSWorkspace.shared.activateFileViewerSelecting([createdURL])
            debugLog("[newFile] SUCCESS: \(createdURL.path)")
        } catch {
            debugLog("[newFile] direct creation failed, trying security scope: \(error.localizedDescription)")
            withSecurityScopedAccess(to: [targetDir]) {
                do {
                    let createdURL = try ExclusiveFileOutput.write(fileData, preferredURL: preferredURL, suffixSeparator: " ")
                    NSWorkspace.shared.activateFileViewerSelecting([createdURL])
                    self.debugLog("[newFile] SUCCESS via security scope: \(createdURL.path)")
                } catch {
                    self.debugLog("[newFile] FAILED via security scope: \(error.localizedDescription)")
                }
            }
        }
    }

    private func handleCustomAction(rawValue: String, context: SuperRClickFinderContext) {
        let actionUUIDString = rawValue.replacingOccurrences(of: "custom-", with: "")
        guard let uuid = UUID(uuidString: actionUUIDString) else { return }
        
        do {
            let container = AppGroupContainer(groupIdentifier: Constants.appGroupID)
            let controller = try container.makePersistenceController()
            let state = controller.loadOrCreateState()
            
            // A menu may remain open while the app disables or edits an action.
            guard let action = state.customActions.first(where: { $0.id == uuid }), action.isEnabled else {
                debugLog("[customAction] action no longer exists or is disabled")
                return
            }
            let validatedAction = try action.validated()
            guard ActionEngine.isVisible(
                validatedAction.toActionDefinition(),
                in: context.actionContext,
                visibilityRules: state.visibilityRules
            ) else {
                debugLog("[customAction] action is no longer available for this context")
                return
            }

            executeCustomAction(validatedAction, context: context)
        } catch {
            NSLog("[SuperRClick] Failed to load custom action: \(error)")
        }
    }
    
    private func executeCustomAction(_ action: CustomAction, context: SuperRClickFinderContext) {
        let urls = context.effectiveSelectionURLs
        let selectedPaths = urls.map { $0.path }.joined(separator: "\n")
        let firstPath = urls.first?.path ?? ""
        
        // Configure shell environment with selected files
        var env = ProcessInfo.processInfo.environment
        env["SELECTED_FILES"] = selectedPaths
        env["FIRST_FILE"] = firstPath
        env["TARGET_DIR"] = (urls.first?.hasDirectoryPath == true) ? firstPath : (urls.first?.deletingLastPathComponent().path ?? "")
        
        switch action.actionType {
        case .openApplication:
            // "open -b <bundle_id>" or "open -a <AppName> file"
            let appIdentifier = action.scriptContent.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !appIdentifier.isEmpty else { return }
            
            if appIdentifier.contains(".") { // Looks like a bundle ID e.g. com.apple.Safari
                guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appIdentifier) else {
                    NSLog("[SuperRClick] Could not resolve application URL for bundle id %@", appIdentifier)
                    return
                }

                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                NSWorkspace.shared.open(urls, withApplicationAt: applicationURL, configuration: configuration) { _, error in
                    if let error {
                        NSLog("[SuperRClick] Failed to open %@ with %@: %@", urls.map(\.path).joined(separator: ", "), appIdentifier, error.localizedDescription)
                    }
                }
            } else { // Fallback, execute command line
                var args = ["-a", appIdentifier]
                args.append(contentsOf: urls.map(\.path))
                runProcess(launchPath: "/usr/bin/open", arguments: args, environment: env)
            }
            
        case .shellScript:
            // Write script to temp file and execute
            let tempDir = FileManager.default.temporaryDirectory
            let scriptURL = tempDir.appendingPathComponent(UUID().uuidString + ".sh")
            do {
                try action.scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
                runProcess(launchPath: "/bin/sh", arguments: ["-c", scriptURL.path], environment: env)
            } catch {
                NSLog("[SuperRClick] Shell Script failed to prepare: \(error)")
            }
            
        case .appleScript:
            let tempDir = FileManager.default.temporaryDirectory
            let scriptURL = tempDir.appendingPathComponent(UUID().uuidString + ".scpt")
            do {
                try action.scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
                runProcess(launchPath: "/usr/bin/osascript", arguments: [scriptURL.path], environment: env)
            } catch {
                NSLog("[SuperRClick] AppleScript failed to prepare: \(error)")
            }
        }
    }

    private func openPreferencesApp() {
        let appURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        NSWorkspace.shared.open(appURL, configuration: NSWorkspace.OpenConfiguration())
    }

    private func copyPaths(for urls: [URL]) {
        guard !urls.isEmpty else {
            debugLog("[copyPaths] empty urls, skipping")
            return
        }

        let paths = urls.map(\.path).joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let success = pasteboard.setString(paths, forType: .string)
        debugLog("[copyPaths] set pasteboard success=\(success) content='\(paths)'")
    }

    private func copyShellEscapedPaths(for urls: [URL]) {
        guard !urls.isEmpty else {
            debugLog("[copyShellPaths] empty urls, skipping")
            return
        }

        let paths = urls.map { shellEscapedPath($0.path) }.joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let success = pasteboard.setString(paths, forType: .string)
        debugLog("[copyShellPaths] set pasteboard success=\(success) content='\(paths)'")
    }

    private func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    private func openTerminalHere(for url: URL?) {
        guard let url else { return }

        let directory = normalizedDirectory(for: url)
        _ = runProcess(
            launchPath: "/usr/bin/open",
            arguments: ["-a", "Terminal", directory.path]
        )
    }

    private func compressItems(_ urls: [URL]) {
        guard !urls.isEmpty else { return }

        let plan: ZipArchivePlan
        do {
            plan = try ZipArchivePlan(selectedURLs: urls)
        } catch {
            postResultNotification(
                title: L("压缩失败", "Compression Failed"),
                body: error.localizedDescription,
                success: false
            )
            return
        }

        let exitCode = runProcess(
            launchPath: "/usr/bin/zip",
            arguments: plan.arguments,
            currentDirectoryURL: plan.workingDirectoryURL
        )

        if exitCode == 0 {
            postResultNotification(
                title: L("压缩完成", "Compression Complete"),
                body: L("已创建压缩包 \(plan.archiveURL.lastPathComponent)。", "Created archive \(plan.archiveURL.lastPathComponent)."),
                success: true
            )
        } else {
            try? FileManager.default.removeItem(at: plan.archiveURL)
            postResultNotification(
                title: L("压缩失败", "Compression Failed"),
                body: L("zip 退出码 \(exitCode)。", "zip exited with code \(exitCode)."),
                success: false
            )
        }
    }

    private func convertImages(_ urls: [URL], targetFormat: String = "png") {
        guard !urls.isEmpty else { return }

        let sipsFormat: String
        let fileExtension: String
        switch targetFormat.lowercased() {
        case "jpeg", "jpg":
            sipsFormat = "jpeg"
            fileExtension = "jpg"
        case "png":
            sipsFormat = "png"
            fileExtension = "png"
        case "tiff":
            sipsFormat = "tiff"
            fileExtension = "tiff"
        case "heic":
            sipsFormat = "heic"
            fileExtension = "heic"
        case "webp":
            postResultNotification(
                title: L("转换失败", "Conversion Failed"),
                body: L("macOS 不支持通过 sips 导出 WebP 格式。请选择 PNG/JPEG/HEIC/TIFF。", "macOS does not support WebP export via sips. Please choose PNG/JPEG/HEIC/TIFF."),
                success: false
            )
            return
        default:
            sipsFormat = "png"
            fileExtension = "png"
        }

        var convertedCount = 0
        var failedNames: [String] = []
        for inputURL in urls {
            do {
                let preferredURL = inputURL.deletingPathExtension().appendingPathExtension(fileExtension)
                let output = try ExclusiveFileOutput(preferredURL: preferredURL)
                defer { output.cleanup() }
                let exitCode = runProcess(
                    launchPath: "/usr/bin/sips",
                    arguments: ["-s", "format", sipsFormat, inputURL.path, "--out", output.temporaryURL.path]
                )
                guard exitCode == 0 else {
                    failedNames.append(inputURL.lastPathComponent)
                    continue
                }
                _ = try output.publish()
                convertedCount += 1
            } catch {
                failedNames.append(inputURL.lastPathComponent)
                NSLog("Super RClick could not publish converted image: %@", error.localizedDescription)
            }
        }

        if failedNames.isEmpty {
            postResultNotification(
                title: L("转换完成", "Conversion Complete"),
                body: L("已将 \(convertedCount) 张图片转换为 \(targetFormat.uppercased())。", "Converted \(convertedCount) image(s) to \(targetFormat.uppercased())."),
                success: true
            )
        } else {
            postResultNotification(
                title: L("转换失败", "Conversion Failed"),
                body: L(
                    "已转换 \(convertedCount)/\(urls.count) 张图片。未能转换：\(failedNames.joined(separator: ", "))。",
                    "Converted \(convertedCount) of \(urls.count) image(s). Could not convert: \(failedNames.joined(separator: ", "))."
                ),
                success: false
            )
        }
    }

    private func logPlaceholder(_ actionName: String, context: SuperRClickFinderContext) {
        let selectionCount = context.effectiveSelectionURLs.count
        NSLog("Super RClick placeholder action '%@' invoked for %ld item(s)", actionName, selectionCount)
    }

    private func postResultNotification(title: String, body: String, success: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = success ? .default : UNNotificationSound(named: UNNotificationSoundName("Basso"))

        let request = UNNotificationRequest(
            identifier: "superrclick-result-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                NSLog("Super RClick notification error: %@", error.localizedDescription)
            }
        }
    }

    private func withSecurityScopedAccess(
        to urls: [URL],
        perform work: () -> Void
    ) {
        let startedURLs = urls
            .map(\.standardizedFileURL)
            .reduce(into: [URL]()) { result, url in
                if !result.contains(where: { $0.path == url.path }) {
                    result.append(url)
                }
            }
            .compactMap { url -> URL? in
                if url.startAccessingSecurityScopedResource() {
                    return url
                }

                do {
                    let bookmark = try ExternalCommandCenter.defaultBookmarkEncoder(url: url)
                    let resolvedURL = try ExternalCommandCenter.defaultBookmarkResolver(data: bookmark)
                    guard resolvedURL.startAccessingSecurityScopedResource() else {
                        return nil
                    }
                    return resolvedURL
                } catch {
                    NSLog("Super RClick failed to access %@ with security scope: %@", url.path, error.localizedDescription)
                    return nil
                }
            }

        defer {
            for scopedURL in startedURLs {
                scopedURL.stopAccessingSecurityScopedResource()
            }
        }

        work()
    }

    private func triggerBatchRename(from context: SuperRClickFinderContext) {
        let actionContext = context.actionContext
        guard !actionContext.items.isEmpty else {
            NSLog("Super RClick batch rename skipped because no actionable Finder items were available.")
            return
        }

        do {
            let commandCenter = AppGroupContainer(groupIdentifier: Constants.appGroupID).makeExternalCommandCenter()
            _ = try commandCenter.storeBatchRenameRequest(for: actionContext)
            DistributedNotificationCenter.default().post(name: Shared.ExternalCommandCenter.notificationName, object: nil)
            activateMainApp()
            let msg = "Super RClick queued batch rename for \(actionContext.items.count) item(s) and activated the main app."
            NSLog("%@", msg)
        } catch {
            let err = "Super RClick failed to queue batch rename: \(error.localizedDescription)"
            NSLog("%@", err)
        }
    }

    private func triggerAIAction(actionID: String, context: SuperRClickFinderContext) {
        let actionContext = context.actionContext
        guard !actionContext.items.isEmpty else {
            NSLog("Super RClick AI action skipped because no actionable Finder items were available.")
            return
        }

        do {
            let commandCenter = AppGroupContainer(groupIdentifier: Constants.appGroupID).makeExternalCommandCenter()
            _ = try commandCenter.storeRunActionRequest(actionID: actionID, for: actionContext)
            DistributedNotificationCenter.default().post(name: Shared.ExternalCommandCenter.notificationName, object: nil)
            activateMainApp()
            let msg = "Super RClick queued AI action \(actionID) for \(actionContext.items.count) item(s) and activated the main app."
            NSLog("%@", msg)
        } catch {
            let err = "Super RClick failed to queue AI action: \(error.localizedDescription)"
            NSLog("%@", err)
        }
    }

    @discardableResult
    private func runProcess(
        launchPath: String,
        arguments: [String],
        currentDirectoryURL: URL? = nil,
        environment: [String: String]? = nil
    ) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectoryURL
        if let environment = environment {
            process.environment = environment
        }

        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            NSLog("Super RClick FinderSync process failed for %@: %@", launchPath, error.localizedDescription)
            return 1
        }
    }

    private func debugLog(_ message: String) {
        guard let logURL = debugLogURL() else {
            return
        }

        let line = message + "\n\n"
        guard let data = line.data(using: .utf8) else {
            return
        }

        if FileManager.default.fileExists(atPath: logURL.path) {
            do {
                let handle = try FileHandle(forWritingTo: logURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } catch {
                NSLog("Super RClick FinderSync could not append debug log: %@", error.localizedDescription)
            }
            return
        }

        do {
            try data.write(to: logURL, options: .atomic)
        } catch {
            NSLog("Super RClick FinderSync could not create debug log: %@", error.localizedDescription)
        }
    }

    private func debugLogURL() -> URL? {
        do {
            let container = AppGroupContainer(groupIdentifier: Constants.appGroupID)
            return try container.resolveDirectory().appendingPathComponent(Constants.debugLogFileName, isDirectory: false)
        } catch {
            NSLog("Super RClick FinderSync could not resolve debug log directory: %@", error.localizedDescription)
            return nil
        }
    }

    private func normalizedDirectory(for url: URL) -> URL {
        let path = url.path(percentEncoded: false)
        let isDirectoryLike = url.hasDirectoryPath || path.hasSuffix("/")
        return isDirectoryLike ? url : url.deletingLastPathComponent()
    }

    private func shellEscapedPath(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    
    private func activateMainApp() {
        guard let appBundleURL = mainAppBundleURL() else {
            NSLog("Super RClick could not resolve the host app bundle URL for activation.")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false

        NSWorkspace.shared.openApplication(at: appBundleURL, configuration: configuration) { _, error in
            if let error {
                NSLog("Super RClick failed to activate the main app: %@", error.localizedDescription)
            }
        }
    }

    private func mainAppBundleURL() -> URL? {
        var candidate = Bundle.main.bundleURL

        for _ in 0..<4 {
            candidate = candidate.deletingLastPathComponent()
            if candidate.pathExtension == "app" {
                return candidate
            }
        }

        return nil
    }
}
