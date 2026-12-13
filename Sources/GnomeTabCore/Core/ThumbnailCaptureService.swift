import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit

/// Thread-safe in-memory LRU cache for window preview thumbnails.
public final class ThumbnailCache {
    private struct Entry {
        let image: NSImage
        let capturedAt: Date
        var lastAccessedAt: Date
    }

    private let lock = NSLock()
    private var entries: [CGWindowID: Entry] = [:]
    private let maxEntries: Int

    public init(maxEntries: Int = 80) {
        self.maxEntries = maxEntries
    }

    public func image(for windowID: CGWindowID) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = entries[windowID] else { return nil }
        entry.lastAccessedAt = Date()
        entries[windowID] = entry
        return entry.image
    }

    public func isFresh(windowID: CGWindowID, maxAge: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[windowID] else { return false }
        return Date().timeIntervalSince(entry.capturedAt) <= maxAge
    }

    public func store(_ image: NSImage, for windowID: CGWindowID) {
        guard windowID != 0 else { return }
        let now = Date()
        lock.lock()
        entries[windowID] = Entry(image: image, capturedAt: now, lastAccessedAt: now)
        if entries.count > maxEntries {
            let overflow = entries.count - maxEntries
            let oldestKeys = entries
                .sorted { $0.value.lastAccessedAt < $1.value.lastAccessedAt }
                .prefix(overflow)
                .map(\.key)
            for key in oldestKeys {
                entries.removeValue(forKey: key)
            }
        }
        lock.unlock()
    }

    public func prune(keeping activeWindowIDs: Set<CGWindowID>) {
        lock.lock()
        entries = entries.filter { activeWindowIDs.contains($0.key) }
        lock.unlock()
    }

    public func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }
}

/// Captures crisp live window thumbnails asynchronously via ScreenCaptureKit without blocking the UI.
public final class ThumbnailCaptureService {
    public let cache: ThumbnailCache
    private var currentBatchTask: Task<Void, Never>?
    private let maxThumbnailPixelWidth: CGFloat = 760

    private let contentLock = NSLock()
    private var cachedSCWindows: [CGWindowID: SCWindow] = [:]
    private var cachedSCWindowsAt: Date = .distantPast

    public init(cache: ThumbnailCache = ThumbnailCache()) {
        self.cache = cache
    }

    private func readCachedSCWindows(maxCacheAge: TimeInterval) -> [CGWindowID: SCWindow]? {
        contentLock.withLock {
            let age = Date().timeIntervalSince(cachedSCWindowsAt)
            guard !cachedSCWindows.isEmpty && age <= maxCacheAge else { return nil }
            return cachedSCWindows
        }
    }

    private func writeCachedSCWindows(_ map: [CGWindowID: SCWindow]) {
        contentLock.withLock {
            cachedSCWindows = map
            cachedSCWindowsAt = Date()
        }
    }

    private func fetchSCWindows(maxCacheAge: TimeInterval = 2.0) async throws -> [CGWindowID: SCWindow] {
        if let cached = readCachedSCWindows(maxCacheAge: maxCacheAge) {
            return cached
        }

        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        var map: [CGWindowID: SCWindow] = [:]
        map.reserveCapacity(content.windows.count)
        for win in content.windows {
            map[win.windowID] = win
        }

        writeCachedSCWindows(map)
        return map
    }

    /// Cancels any in-flight switcher refresh batch.
    public func cancelPendingCaptures() {
        currentBatchTask?.cancel()
        currentBatchTask = nil
    }

    /// Captures a single window silently in the background (e.g. when focus leaves a window so minimized previews stay fresh).
    public func captureSingleWindowInBackground(windowID: CGWindowID) {
        guard windowID != 0, CGPreflightScreenCaptureAccess() else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else { return }
                if let image = await self.capture(scWindow: scWindow) {
                    self.cache.store(image, for: windowID)
                }
            } catch {
                // Silent failure when permission is revoked or window closed mid-capture.
            }
        }
    }

    /// Refreshes thumbnails for a list of prioritized window IDs (selected app's windows first), calling `onThumbnail` on MainActor.
    public func refreshThumbnails(
        prioritizedWindowIDs: [CGWindowID],
        onThumbnail: @escaping @MainActor (CGWindowID, NSImage) -> Void
    ) {
        cancelPendingCaptures()
        guard !prioritizedWindowIDs.isEmpty, CGPreflightScreenCaptureAccess() else { return }

        // Skip re-capturing windows whose cached screenshot is already fresh within 1.5 seconds.
        let staleIDs = prioritizedWindowIDs.filter { !cache.isFresh(windowID: $0, maxAge: 1.5) }
        guard !staleIDs.isEmpty else { return }

        currentBatchTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let scByID = try await self.fetchSCWindows(maxCacheAge: 2.0)
                if Task.isCancelled { return }

                // Capture with bounded concurrency so we stay fast yet light on WindowServer.
                let orderedSCWindows = staleIDs.compactMap { scByID[$0] }
                let concurrency = 6

                await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                    var nextIndex = 0

                    while nextIndex < min(concurrency, orderedSCWindows.count) {
                        let win = orderedSCWindows[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            let img = await self.capture(scWindow: win)
                            return (win.windowID, img)
                        }
                    }

                    for await (wid, image) in group {
                        if Task.isCancelled {
                            group.cancelAll()
                            return
                        }
                        if let image {
                            self.cache.store(image, for: wid)
                            await onThumbnail(wid, image)
                        }
                        if nextIndex < orderedSCWindows.count {
                            let win = orderedSCWindows[nextIndex]
                            nextIndex += 1
                            group.addTask {
                                let img = await self.capture(scWindow: win)
                                return (win.windowID, img)
                            }
                        }
                    }
                }
            } catch {
                // Ignore ScreenCaptureKit errors (e.g. missing permission or transient window server state).
            }
        }
    }

    private func capture(scWindow: SCWindow) async -> NSImage? {
        guard scWindow.frame.width > 10, scWindow.frame.height > 10 else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()

        let scale = min(2.0, maxThumbnailPixelWidth / max(scWindow.frame.width, 1))
        let targetWidth = max(64, Int((scWindow.frame.width * scale).rounded()))
        let targetHeight = max(64, Int((scWindow.frame.height * scale).rounded()))

        config.width = targetWidth
        config.height = targetHeight
        config.showsCursor = false
        config.scalesToFit = true
        config.ignoreShadowsSingleWindow = true

        let frameSize = NSSize(width: scWindow.frame.width, height: scWindow.frame.height)
        return await withCheckedContinuation { continuation in
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { cgImage, _ in
                guard let cgImage else {
                    continuation.resume(returning: nil)
                    return
                }
                let nsImage = NSImage(cgImage: cgImage, size: frameSize)
                continuation.resume(returning: nsImage)
            }
        }
    }
}
