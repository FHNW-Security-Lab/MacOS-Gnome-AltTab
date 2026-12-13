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
public final class WindowDiscovery {
    private let mruTracker: MRUTracker
    private let thumbnailCache: ThumbnailCache

    public init(mruTracker: MRUTracker, thumbnailCache: ThumbnailCache) {
        self.mruTracker = mruTracker
        self.thumbnailCache = thumbnailCache
    }

    /// Captures an up-to-date, MRU-sorted list of grouped applications and their windows.
    public func discoverAppGroups(preferences: PreferencesStore) -> [AppGroup] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let hasAX = AXIsProcessTrusted()

        // 1. Collect CGWindowList metadata (gives z-order, onscreen status, bounds, titles across Spaces).
        let cgRecords = fetchCGWindowRecords()
        var cgByWindowID: [CGWindowID: CGWindowRecord] = [:]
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
            let icon = app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)

            var windows: [WindowItem] = []
            var seenWindowIDs = Set<CGWindowID>()

            // 2a. Primary source: Accessibility API (exact user windows, minimized state, AXRaise handle).
            if hasAX {
                let axWindows = AccessibilityBridge.windows(for: pid)
                for ax in axWindows {
                    if ax.isMinimized && !preferences.includeMinimizedWindows {
                        continue
                    }

                    let cgMatch = ax.windowID != 0 ? cgByWindowID[ax.windowID] : nil

                    // Resolve title: AXTitle first, fallback to CGWindowName, fallback to app name.
                    let resolvedTitle: String
                    if !ax.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedTitle = ax.title
                    } else if let cgTitle = cgMatch?.title, !cgTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        resolvedTitle = cgTitle
                    } else {
                        resolvedTitle = appName
                    }

                    let resolvedBounds = (ax.bounds.width >= 60 && ax.bounds.height >= 40)
                        ? ax.bounds
                        : (cgMatch?.bounds ?? CGRect(x: 0, y: 0, width: 1200, height: 800))

                    let isOnOtherSpace = !ax.isMinimized && !app.isHidden && (cgMatch != nil && cgMatch?.isOnscreen == false)
                    if isOnOtherSpace && !preferences.includeOtherSpacesWindows {
                        continue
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

            // 2b. Secondary source: CGWindowList records not present in AXWindows
            // (captures windows on other Spaces or works gracefully before Accessibility is granted).
            if let pidRecords = cgByPID[pid] {
                for rec in pidRecords {
                    guard !seenWindowIDs.contains(rec.windowID) else { continue }
                    guard rec.layer == 0, rec.alpha > 0.01 else { continue }
                    guard rec.bounds.width >= 120 && rec.bounds.height >= 80 else { continue }

                    // When AX is already trusted, only add CGWindowList extras if they appear to be real off-Space windows
                    // (avoiding phantom helper/backing windows that have no title and are offscreen).
                    let trimmedTitle = rec.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if hasAX {
                        guard preferences.includeOtherSpacesWindows else { continue }
                        guard !rec.isOnscreen && !app.isHidden else { continue }
                        guard !trimmedTitle.isEmpty else { continue }
                    } else {
                        // Without AX permission, include all normal onscreen windows (and titled offscreen ones).
                        if !rec.isOnscreen && trimmedTitle.isEmpty { continue }
                    }

                    // Exclude Finder's full-screen desktop canvas if it ever slips through.
                    if app.bundleIdentifier == "com.apple.finder" && trimmedTitle.isEmpty {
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

            // Sort windows within each app by MRU (most recently focused first), falling back to CG z-order, then title.
            windows = Self.sortWindows(windows, cgZOrder: cgByWindowID)

            if windows.isEmpty && !preferences.showAppsWithoutWindows {
                continue
            }

            var appDate = mruTracker.lastActiveDate(for: pid)
            if pid == frontmostPID {
                // Guarantee the currently active application is always index 0.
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

        // Fallback: if all running apps currently have 0 windows, still display regular running apps.
        if groups.isEmpty && !preferences.showAppsWithoutWindows {
            for app in runningApps {
                let pid = app.processIdentifier
                groups.append(AppGroup(
                    pid: pid,
                    bundleIdentifier: app.bundleIdentifier,
                    name: app.localizedName ?? app.bundleIdentifier ?? "App",
                    icon: app.icon ?? NSWorkspace.shared.icon(for: .applicationBundle),
                    isHidden: app.isHidden,
                    isActive: pid == frontmostPID,
                    windows: [],
                    lastActiveAt: pid == frontmostPID ? Date.distantFuture : mruTracker.lastActiveDate(for: pid)
                ))
            }
        }

        return Self.sortAppGroups(groups, cgRecords: cgRecords)
    }

    /// Pure sorting function for windows within an app (also unit-tested directly).
    public static func sortWindows(
        _ windows: [WindowItem],
        cgZOrder: [CGWindowID: CGWindowRecord] = [:]
    ) -> [WindowItem] {
        windows.sorted { lhs, rhs in
            // Non-minimized before minimized ONLY when neither has an explicit newer focus timestamp.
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
