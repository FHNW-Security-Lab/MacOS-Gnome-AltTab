import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

/// Metadata record parsed from CGWindowListCopyWindowInfo.
public struct CGWindowRecord {
    public let windowID: CGWindowID
    public let pid: pid_t
    public let title: String
    public let bounds: CGRect
    public let layer: Int
    public let isOnscreen: Bool
    public let alpha: Double
    public let zIndex: Int
}

/// Discovers running user applications and groups their real windows sorted by MRU.
/// Maintains a pre-warmed background Accessibility cache and app icon cache so opening Alt+Tab
/// completes in < 3 ms with zero synchronous cross-process AX IPC on the main thread.
public final class WindowDiscovery {
    private let mruTracker: MRUTracker
    private let thumbnailCache: ThumbnailCache

    private let cacheLock = NSLock()
    private var cachedAXWindowsByPID: [pid_t: [AXWindowSnapshot]] = [:]
    private var cachedIconsByPID: [pid_t: NSImage] = [:]
    private var everOnscreenWindowIDs = Set<CGWindowID>()
    private var hasWarmAXCache: Bool = false

    private let refreshQueue = DispatchQueue(label: "com.gnometab.discovery.ax", qos: .userInitiated)
    private var isRefreshingAll: Bool = false

    public init(mruTracker: MRUTracker, thumbnailCache: ThumbnailCache) {
        self.mruTracker = mruTracker
        self.thumbnailCache = thumbnailCache
    }

    /// Pre-warms app icons, onscreen window tracking, and Accessibility window snapshots asynchronously in the background.
    public func warmCacheAsync(completion: (() -> Void)? = nil) {
        // Seed verified onscreen window IDs even before the first Alt+Tab or when switching Spaces.
        _ = updateVerifiedOnscreenWindows(from: fetchCGWindowRecords())

        guard AXIsProcessTrusted() else {
            completion?()
            return
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != myPID
        }
        let pids = runningApps.map(\.processIdentifier)

        // Pre-populate icon cache on caller thread (NSRunningApplication.icon is fast once cached).
        cacheLock.lock()
        let activePIDSet = Set(pids)
        cachedIconsByPID = cachedIconsByPID.filter { activePIDSet.contains($0.key) }
        for app in runningApps where cachedIconsByPID[app.processIdentifier] == nil {
            cachedIconsByPID[app.processIdentifier] = app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)
        }
        if isRefreshingAll {
            cacheLock.unlock()
            return
        }
        isRefreshingAll = true
        cacheLock.unlock()

        refreshQueue.async { [weak self] in
            guard let self else { return }

            // Query every running app in parallel so a single slow Electron/browser process never stalls the rest.
            let resultsLock = NSLock()
            var freshMap: [pid_t: [AXWindowSnapshot]] = [:]
            freshMap.reserveCapacity(pids.count)

            DispatchQueue.concurrentPerform(iterations: pids.count) { idx in
                let pid = pids[idx]
                let wins = AccessibilityBridge.windows(for: pid)
                resultsLock.lock()
                freshMap[pid] = wins
                resultsLock.unlock()
            }

            self.cacheLock.lock()
            self.cachedAXWindowsByPID = freshMap
            self.hasWarmAXCache = true
            self.isRefreshingAll = false
            self.cacheLock.unlock()

            if let completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
    }

    /// Refreshes the AX snapshot cache for a single application asynchronously (called on focus/activation changes).
    public func refreshAppAsync(pid: pid_t) {
        guard pid != 0, pid != ProcessInfo.processInfo.processIdentifier, AXIsProcessTrusted() else { return }
        refreshQueue.async { [weak self] in
            guard let self else { return }
            let wins = AccessibilityBridge.windows(for: pid)
            self.cacheLock.lock()
            self.cachedAXWindowsByPID[pid] = wins
            self.cacheLock.unlock()
        }
    }

    /// Drops cached entries for a terminated process.
    public func removeCachedApp(pid: pid_t) {
        cacheLock.lock()
        cachedAXWindowsByPID.removeValue(forKey: pid)
        cachedIconsByPID.removeValue(forKey: pid)
        cacheLock.unlock()
    }

    /// Instant (< 3 ms) discovery path used when opening the switcher: uses zero synchronous AX IPC,
    /// combining live CGWindowListCopyWindowInfo with the pre-warmed AX snapshot and icon caches.
    public func discoverAppGroupsInstant(preferences: PreferencesStore) -> [AppGroup] {
        cacheLock.lock()
        let axSnapshot = cachedAXWindowsByPID
        let warm = hasWarmAXCache
        cacheLock.unlock()

        return buildAppGroups(preferences: preferences, axByPID: axSnapshot, hasWarmAX: warm)
    }

    /// Synchronous discovery entry point (also keeps compatibility with direct callers).
    public func discoverAppGroups(preferences: PreferencesStore) -> [AppGroup] {
        discoverAppGroupsInstant(preferences: preferences)
    }

    private func buildAppGroups(
        preferences: PreferencesStore,
        axByPID: [pid_t: [AXWindowSnapshot]],
        hasWarmAX: Bool
    ) -> [AppGroup] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let hasAX = AXIsProcessTrusted() && hasWarmAX

        // 1. Single fast WindowServer call (~1 ms) returning live z-order, onscreen status, bounds, titles across Spaces.
        let cgRecords = fetchCGWindowRecords()
        let verifiedOnscreenIDs = updateVerifiedOnscreenWindows(from: cgRecords)

        var cgByWindowID: [CGWindowID: CGWindowRecord] = [:]
        cgByWindowID.reserveCapacity(cgRecords.count)
        var cgByPID: [pid_t: [CGWindowRecord]] = [:]
        for record in cgRecords {
            cgByWindowID[record.windowID] = record
            cgByPID[record.pid, default: []].append(record)
        }

        // 2. Enumerate regular user-facing running applications.
        let runningApps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular &&
            !app.isTerminated &&
            app.processIdentifier != myPID
        }

        var groups: [AppGroup] = []
        groups.reserveCapacity(runningApps.count)

        for app in runningApps {
            let pid = app.processIdentifier
            let appName = app.localizedName ?? app.bundleIdentifier ?? "App"
            let icon = cachedIcon(for: app)

            var windows: [WindowItem] = []
            var seenWindowIDs = Set<CGWindowID>()

            // 2a. Pre-warmed Accessibility snapshots reconciled against live CGWindowList.
            if hasAX, let axWindows = axByPID[pid] {
                for ax in axWindows {
                    let cgMatch = ax.windowID != 0 ? cgByWindowID[ax.windowID] : nil

                    // If a non-minimized cached AX window disappeared from live CGWindowList, it was closed -> skip immediately!
                    if ax.windowID != 0 && cgMatch == nil && !ax.isMinimized && !app.isHidden {
                        continue
                    }

                    if ax.isMinimized && !preferences.includeMinimizedWindows {
                        continue
                    }

                    // Prefer fresh live CG title if available and non-empty, else AX title, else app name.
                    let resolvedTitle: String
                    if let cgTitle = cgMatch?.title, !cgTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedTitle = cgTitle
                    } else if !ax.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedTitle = ax.title
                    } else {
                        resolvedTitle = appName
                    }

                    let resolvedBounds: CGRect
                    if let cgBounds = cgMatch?.bounds, cgBounds.width >= 60 && cgBounds.height >= 40 {
                        resolvedBounds = cgBounds
                    } else if ax.bounds.width >= 60 && ax.bounds.height >= 40 {
                        resolvedBounds = ax.bounds
                    } else {
                        resolvedBounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
                    }

                    let isOnOtherSpace = !ax.isMinimized && !app.isHidden && (cgMatch != nil && cgMatch?.isOnscreen == false)
                    if isOnOtherSpace {
                        guard Self.shouldIncludeOffscreenWindow(
                            windowID: ax.windowID,
                            includeOtherSpaces: preferences.includeOtherSpacesWindows,
                            isFullscreen: ax.isFullscreen,
                            everOnscreenIDs: verifiedOnscreenIDs
                        ) else {
                            continue
                        }
                    }

                    if ax.windowID != 0 {
                        seenWindowIDs.insert(ax.windowID)
                    }

                    let cachedThumb = ax.windowID != 0 ? thumbnailCache.image(for: ax.windowID) : nil
                    let lastFocused = ax.windowID != 0 ? mruTracker.lastFocusedDate(for: ax.windowID) : .distantPast

                    windows.append(WindowItem(
                        windowID: ax.windowID,
                        pid: pid,
                        title: resolvedTitle,
                        bounds: resolvedBounds,
                        isMinimized: ax.isMinimized,
                        isOnOtherSpace: isOnOtherSpace,
                        isFullscreen: ax.isFullscreen,
                        axElement: ax.element,
                        thumbnail: cachedThumb,
                        lastFocusedAt: lastFocused
                    ))
                }
            }

            // 2b. Live CGWindowList records not yet in cached AX snapshots
            // (immediately catches brand-new windows opened milliseconds ago, other-Space windows, and pre-warm startup).
            if let pidRecords = cgByPID[pid] {
                for rec in pidRecords {
                    guard !seenWindowIDs.contains(rec.windowID) else { continue }
                    guard rec.layer == 0, rec.alpha > 0.01 else { continue }
                    guard rec.bounds.width >= 120 && rec.bounds.height >= 80 else { continue }

                    let trimmedTitle = rec.title.trimmingCharacters(in: .whitespacesAndNewlines)

                    // Exclude Finder's full-screen desktop canvas if it ever slips through.
                    if app.bundleIdentifier == "com.apple.finder" && trimmedTitle.isEmpty {
                        continue
                    }

                    if !rec.isOnscreen {
                        // Reject hidden/ordered-out background windows (e.g. Teams 800x600 or Electron 500x500 backing windows)
                        // that were never actually onscreen; only keep verified windows from other Mission Control Spaces.
                        guard !app.isHidden,
                              !trimmedTitle.isEmpty,
                              Self.shouldIncludeOffscreenWindow(
                                  windowID: rec.windowID,
                                  includeOtherSpaces: preferences.includeOtherSpacesWindows,
                                  isFullscreen: false,
                                  everOnscreenIDs: verifiedOnscreenIDs
                              ) else {
                            continue
                        }
                    } else if hasAX && trimmedTitle.isEmpty && !(axByPID[pid]?.isEmpty ?? true) {
                        // Skip untitled onscreen helper/overlay windows when AX already enumerated real windows for this app.
                        continue
                    }

                    seenWindowIDs.insert(rec.windowID)
                    let cachedThumb = thumbnailCache.image(for: rec.windowID)
                    let lastFocused = mruTracker.lastFocusedDate(for: rec.windowID)

                    windows.append(WindowItem(
                        windowID: rec.windowID,
                        pid: pid,
                        title: trimmedTitle.isEmpty ? appName : trimmedTitle,
                        bounds: rec.bounds,
                        isMinimized: false,
                        isOnOtherSpace: !rec.isOnscreen && !app.isHidden,
                        isFullscreen: false,
                        axElement: nil,
                        thumbnail: cachedThumb,
                        lastFocusedAt: lastFocused
                    ))
                }
            }

            windows = Self.sortWindows(windows, cgZOrder: cgByWindowID)

            if windows.isEmpty && !preferences.showAppsWithoutWindows {
                continue
            }

            var appDate = mruTracker.lastActiveDate(for: pid)
            if pid == frontmostPID {
                appDate = Date.distantFuture
            } else if appDate == .distantPast, let topWin = windows.first {
                appDate = topWin.lastFocusedAt
            }

            groups.append(AppGroup(
                pid: pid,
                bundleIdentifier: app.bundleIdentifier,
                name: appName,
                icon: icon,
                isHidden: app.isHidden,
                isActive: pid == frontmostPID,
                windows: windows,
                lastActiveAt: appDate
            ))
        }

        if groups.isEmpty && !preferences.showAppsWithoutWindows {
            for app in runningApps {
                let pid = app.processIdentifier
                groups.append(AppGroup(
                    pid: pid,
                    bundleIdentifier: app.bundleIdentifier,
                    name: app.localizedName ?? app.bundleIdentifier ?? "App",
                    icon: cachedIcon(for: app),
                    isHidden: app.isHidden,
                    isActive: pid == frontmostPID,
                    windows: [],
                    lastActiveAt: pid == frontmostPID ? Date.distantFuture : mruTracker.lastActiveDate(for: pid)
                ))
            }
        }

        return Self.sortAppGroups(groups, cgRecords: cgRecords)
    }

    /// Pure predicate deciding whether a non-minimized, non-hidden, currently off-screen window
    /// is a genuine other-Space window rather than an ordered-out hidden helper/backing window.
    public static func shouldIncludeOffscreenWindow(
        windowID: CGWindowID,
        includeOtherSpaces: Bool,
        isFullscreen: Bool,
        everOnscreenIDs: Set<CGWindowID>
    ) -> Bool {
        guard includeOtherSpaces else { return false }
        if isFullscreen { return true }
        return windowID != 0 && everOnscreenIDs.contains(windowID)
    }

    private func updateVerifiedOnscreenWindows(from records: [CGWindowRecord]) -> Set<CGWindowID> {
        var liveIDs = Set<CGWindowID>()
        liveIDs.reserveCapacity(records.count)

        cacheLock.lock()
        for rec in records {
            liveIDs.insert(rec.windowID)
            if rec.isOnscreen && rec.layer == 0 && rec.alpha > 0.01 && rec.bounds.width >= 100 && rec.bounds.height >= 60 {
                everOnscreenWindowIDs.insert(rec.windowID)
            }
        }
        // Evict closed windows immediately so stale IDs never linger.
        everOnscreenWindowIDs.formIntersection(liveIDs)
        let snapshot = everOnscreenWindowIDs
        cacheLock.unlock()
        return snapshot
    }

    private func cachedIcon(for app: NSRunningApplication) -> NSImage {
        let pid = app.processIdentifier
        cacheLock.lock()
        if let cached = cachedIconsByPID[pid] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let icon = app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)
        cacheLock.lock()
        cachedIconsByPID[pid] = icon
        cacheLock.unlock()
        return icon
    }

    /// Pure sorting function for windows within an app (also unit-tested directly).
    public static func sortWindows(
        _ windows: [WindowItem],
        cgZOrder: [CGWindowID: CGWindowRecord] = [:]
    ) -> [WindowItem] {
        windows.sorted { lhs, rhs in
            if lhs.lastFocusedAt != rhs.lastFocusedAt {
                return lhs.lastFocusedAt > rhs.lastFocusedAt
            }
            if lhs.isMinimized != rhs.isMinimized {
                return !lhs.isMinimized
            }
            let lhsZ = cgZOrder[lhs.windowID]?.zIndex ?? Int.max
            let rhsZ = cgZOrder[rhs.windowID]?.zIndex ?? Int.max
            if lhsZ != rhsZ {
                return lhsZ < rhsZ
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    /// Pure sorting function for application groups by MRU -> frontmost z-order -> name (unit-tested directly).
    public static func sortAppGroups(
        _ groups: [AppGroup],
        cgRecords: [CGWindowRecord] = []
    ) -> [AppGroup] {
        var bestZByPID: [pid_t: Int] = [:]
        for rec in cgRecords where rec.layer == 0 && rec.isOnscreen {
            if bestZByPID[rec.pid] == nil {
                bestZByPID[rec.pid] = rec.zIndex
            }
        }

        return groups.sorted { lhs, rhs in
            if lhs.isActive != rhs.isActive {
                return lhs.isActive
            }
            if lhs.lastActiveAt != rhs.lastActiveAt {
                return lhs.lastActiveAt > rhs.lastActiveAt
            }
            let lhsZ = bestZByPID[lhs.pid] ?? Int.max
            let rhsZ = bestZByPID[rhs.pid] ?? Int.max
            if lhsZ != rhsZ {
                return lhsZ < rhsZ
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func fetchCGWindowRecords() -> [CGWindowRecord] {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var records: [CGWindowRecord] = []
        records.reserveCapacity(rawList.count)

        for (index, entry) in rawList.enumerated() {
            guard let wid = entry[kCGWindowNumber as String] as? CGWindowID,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = entry[kCGWindowLayer as String] as? Int else {
                continue
            }

            let title = entry[kCGWindowName as String] as? String ?? ""
            let isOnscreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0

            var bounds = CGRect.zero
            if let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary {
                CGRectMakeWithDictionaryRepresentation(boundsDict, &bounds)
            }

            records.append(CGWindowRecord(
                windowID: wid,
                pid: pid,
                title: title,
                bounds: bounds,
                layer: layer,
                isOnscreen: isOnscreen,
                alpha: alpha,
                zIndex: index
            ))
        }

        return records
    }
}
