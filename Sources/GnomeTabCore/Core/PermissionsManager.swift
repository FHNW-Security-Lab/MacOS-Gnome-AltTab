import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import Security

/// Code-signing posture of the currently running GnomeTab bundle (determines whether macOS TCC preserves permissions across updates).
public struct CodeSigningStatus: Equatable, Sendable {
    public let isPersistentCertificate: Bool
    public let authorityName: String?

    public init(isPersistentCertificate: Bool, authorityName: String?) {
        self.isPersistentCertificate = isPersistentCertificate
        self.authorityName = authorityName
    }
}

/// Monitors and requests macOS Accessibility and Screen Recording permissions.
public final class PermissionsManager: ObservableObject {
    public static let shared = PermissionsManager()

    @Published public private(set) var hasAccessibility: Bool = false
    @Published public private(set) var hasScreenRecording: Bool = false
    @Published public private(set) var codeSigningStatus: CodeSigningStatus = CodeSigningStatus(
        isPersistentCertificate: false,
        authorityName: nil
    )

    public var onAccessibilityGranted: (() -> Void)?
    public var onScreenRecordingGranted: (() -> Void)?

    private var pollTimer: Timer?

    public init() {
        codeSigningStatus = Self.detectCodeSigningStatus()
        refresh()
    }

    public static func detectCodeSigningStatus() -> CodeSigningStatus {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let selfCode = code else {
            return CodeSigningStatus(isPersistentCertificate: false, authorityName: nil)
        }

        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let sCode = staticCode else {
            return CodeSigningStatus(isPersistentCertificate: false, authorityName: nil)
        }

        var infoCF: CFDictionary?
        let status = SecCodeCopySigningInformation(
            sCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &infoCF
        )
        guard status == errSecSuccess,
              let info = infoCF as? [String: Any],
              let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certs.first else {
            return CodeSigningStatus(isPersistentCertificate: false, authorityName: nil)
        }

        var commonName: CFString?
        SecCertificateCopyCommonName(leaf, &commonName)
        return CodeSigningStatus(
            isPersistentCertificate: true,
            authorityName: commonName as String? ?? "Code Signing Certificate"
        )
    }

    public func refresh() {
        let newAX = AXIsProcessTrusted()
        let newSR = CGPreflightScreenCaptureAccess()

        let axBecameGranted = !hasAccessibility && newAX
        let srBecameGranted = !hasScreenRecording && newSR

        if hasAccessibility != newAX {
            hasAccessibility = newAX
        }
        if hasScreenRecording != newSR {
            hasScreenRecording = newSR
        }

        if axBecameGranted {
            onAccessibilityGranted?()
        }
        if srBecameGranted {
            onScreenRecordingGranted?()
        }
    }

    /// Starts lightweight background polling while either permission is missing so the app activates automatically.
    public func startMonitoring() {
        stopMonitoring()
        refresh()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.refresh()
            if self.hasAccessibility && self.hasScreenRecording {
                self.stopMonitoring()
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Prompts macOS for Accessibility permission and opens Privacy settings if needed.
    public func requestAccessibility() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
        startMonitoring()
    }

    /// Prompts macOS for Screen Recording permission (used exclusively for live window thumbnails).
    public func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        refresh()
        startMonitoring()
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startMonitoring()
    }

    public func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        startMonitoring()
    }
}
