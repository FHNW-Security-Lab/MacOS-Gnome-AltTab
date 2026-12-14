import AppKit
import SwiftUI

/// Pure layout calculator for the GNOME two-panel switcher geometry (top app bar + aligned window tray).
public struct SwitcherLayoutMetrics: Equatable {
    public let appTileWidth: CGFloat
    public let appIconSize: CGFloat
    public let appSpacing: CGFloat
    public let appBarHorizontalPadding: CGFloat
    public let appBarWidth: CGFloat
    public let appBarLeft: CGFloat

    public let thumbnailWidth: CGFloat
    public let thumbnailHeight: CGFloat
    public let windowCardWidth: CGFloat
    public let windowCardSpacing: CGFloat
    public let trayHorizontalPadding: CGFloat
    public let trayWidth: CGFloat
    public let trayLeft: CGFloat
    public let trayNeedsScroll: Bool
    public let appBarNeedsScroll: Bool

    public static func compute(
        screenWidth: CGFloat,
        appCount: Int,
        selectedAppIndex: Int,
        windowCount: Int,
        preferredIconSize: CGFloat,
        preferredThumbnailWidth: CGFloat
    ) -> SwitcherLayoutMetrics {
        let safeMargin: CGFloat = 36
        let maxPanelWidth = max(320, screenWidth - safeMargin * 2)

        // 1. Compute top application bar geometry.
        let baseIconSize = min(max(preferredIconSize, 52), 96)
        let baseTileWidth = baseIconSize + 42
        let baseAppSpacing: CGFloat = 10
        let appBarPadding: CGFloat = 18

        let count = max(1, appCount)
        let idealBarWidth = appBarPadding * 2 + CGFloat(count) * baseTileWidth + CGFloat(max(0, count - 1)) * baseAppSpacing

        let appScale: CGFloat
        if idealBarWidth <= maxPanelWidth {
            appScale = 1.0
        } else {
            let availableForTiles = maxPanelWidth - appBarPadding * 2 - CGFloat(max(0, count - 1)) * 8
            appScale = max(0.68, min(1.0, availableForTiles / (CGFloat(count) * baseTileWidth)))
        }

        let appIconSize = (baseIconSize * appScale).rounded()
        let appTileWidth = (baseTileWidth * appScale).rounded()
        let appSpacing: CGFloat = appScale < 0.9 ? 8 : baseAppSpacing
        let rawAppBarWidth = appBarPadding * 2 + CGFloat(count) * appTileWidth + CGFloat(max(0, count - 1)) * appSpacing
        let appBarNeedsScroll = rawAppBarWidth > maxPanelWidth
        let appBarWidth = min(rawAppBarWidth, maxPanelWidth)
        let appBarLeft = ((screenWidth - appBarWidth) / 2.0).rounded()

        // 2. Compute bottom window thumbnail tray geometry.
        let winCount = max(0, windowCount)
        let baseThumbWidth = min(max(preferredThumbnailWidth, 180), 420)
        let cardInnerPadding: CGFloat = 10
        let baseCardWidth = baseThumbWidth + cardInnerPadding * 2
        let traySpacing: CGFloat = 16
        let trayPadding: CGFloat = 18

        let trayScale: CGFloat
        if winCount <= 1 {
            trayScale = 1.0
        } else {
            let idealTrayWidth = trayPadding * 2 + CGFloat(winCount) * baseCardWidth + CGFloat(winCount - 1) * traySpacing
            if idealTrayWidth <= maxPanelWidth {
                trayScale = 1.0
            } else {
                let avail = maxPanelWidth - trayPadding * 2 - CGFloat(winCount - 1) * 12
                trayScale = max(0.62, min(1.0, avail / (CGFloat(winCount) * baseCardWidth)))
            }
        }

        let thumbnailWidth = (baseThumbWidth * trayScale).rounded()
        let thumbnailHeight = (thumbnailWidth * 0.64).rounded()
        let windowCardWidth = thumbnailWidth + cardInnerPadding * 2
        let actualTraySpacing: CGFloat = trayScale < 0.85 ? 12 : traySpacing
        let rawTrayWidth = winCount > 0
            ? trayPadding * 2 + CGFloat(winCount) * windowCardWidth + CGFloat(max(0, winCount - 1)) * actualTraySpacing
            : 0
        let trayNeedsScroll = rawTrayWidth > maxPanelWidth
        let trayWidth = min(rawTrayWidth, maxPanelWidth)

        // 3. Horizontally anchor the window tray beneath the selected app tile (just like GNOME Shell),
        // clamped within safe screen margins so it never overflows off-screen.
        let clampedAppIdx = min(max(0, selectedAppIndex), count - 1)
        let selectedAppCenterX: CGFloat
        if appBarNeedsScroll {
            selectedAppCenterX = screenWidth / 2.0
        } else {
            selectedAppCenterX = appBarLeft + appBarPadding + CGFloat(clampedAppIdx) * (appTileWidth + appSpacing) + appTileWidth / 2.0
        }

        let desiredTrayLeft = selectedAppCenterX - trayWidth / 2.0
        let minTrayLeft = safeMargin
        let maxTrayLeft = max(safeMargin, screenWidth - safeMargin - trayWidth)
        let trayLeft = min(max(desiredTrayLeft, minTrayLeft), maxTrayLeft).rounded()

        return SwitcherLayoutMetrics(
            appTileWidth: appTileWidth,
            appIconSize: appIconSize,
            appSpacing: appSpacing,
            appBarHorizontalPadding: appBarPadding,
            appBarWidth: appBarWidth,
            appBarLeft: appBarLeft,
            thumbnailWidth: thumbnailWidth,
            thumbnailHeight: thumbnailHeight,
            windowCardWidth: windowCardWidth,
            windowCardSpacing: actualTraySpacing,
            trayHorizontalPadding: trayPadding,
            trayWidth: trayWidth,
            trayLeft: trayLeft,
            trayNeedsScroll: trayNeedsScroll,
            appBarNeedsScroll: appBarNeedsScroll
        )
    }
}

/// Downward-pointing triangle indicator directly underneath the selected GNOME app tile.
struct DownwardTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Visual theme palette for the GNOME-style floating panels.
private struct GnomeThemePalette {
    let panelFill: Color
    let panelBorder: Color
    let selectedTileFill: Color
    let selectedTileSecondaryFill: Color
    let selectedWindowFill: Color
    let selectedWindowBorder: Color
    let primaryText: Color
    let secondaryText: Color
    let useVisualEffect: Bool

    static func palette(for appearance: SwitcherAppearance) -> GnomeThemePalette {
        switch appearance {
        case .classicGnome:
            // Matches the classic GNOME 3 dark charcoal translucent panels from the screenshot.
            return GnomeThemePalette(
                panelFill: Color(red: 0.055, green: 0.065, blue: 0.088).opacity(0.91),
                panelBorder: Color.white.opacity(0.12),
                selectedTileFill: Color.white.opacity(0.32),
                selectedTileSecondaryFill: Color.white.opacity(0.22),
                selectedWindowFill: Color.white.opacity(0.22),
                selectedWindowBorder: Color.white.opacity(0.55),
                primaryText: Color.white.opacity(0.97),
                secondaryText: Color.white.opacity(0.68),
                useVisualEffect: false
            )
        case .frostedDark:
            return GnomeThemePalette(
                panelFill: Color(red: 0.10, green: 0.11, blue: 0.14).opacity(0.76),
                panelBorder: Color.white.opacity(0.16),
                selectedTileFill: Color.white.opacity(0.28),
                selectedTileSecondaryFill: Color.white.opacity(0.20),
                selectedWindowFill: Color.white.opacity(0.20),
                selectedWindowBorder: Color.white.opacity(0.55),
                primaryText: Color.white.opacity(0.96),
                secondaryText: Color.white.opacity(0.68),
                useVisualEffect: true
            )
        case .midnightGlass:
            return GnomeThemePalette(
                panelFill: Color(red: 0.05, green: 0.07, blue: 0.12).opacity(0.82),
                panelBorder: Color(red: 0.55, green: 0.72, blue: 1.0).opacity(0.18),
                selectedTileFill: Color(red: 0.65, green: 0.78, blue: 1.0).opacity(0.24),
                selectedTileSecondaryFill: Color(red: 0.65, green: 0.78, blue: 1.0).opacity(0.17),
                selectedWindowFill: Color(red: 0.65, green: 0.78, blue: 1.0).opacity(0.20),
                selectedWindowBorder: Color(red: 0.65, green: 0.82, blue: 1.0).opacity(0.58),
                primaryText: Color.white.opacity(0.96),
                secondaryText: Color.white.opacity(0.66),
                useVisualEffect: true
            )
        }
    }
}

/// Optional AppKit backdrop blur used by the frosted themes.
private struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.layer?.cornerRadius = cornerRadius
    }
}

/// Root GNOME-style two-panel application switcher view.
public struct SwitcherOverlayView: View {
    @ObservedObject public var state: SwitcherState
    @ObservedObject public var preferences: PreferencesStore

    public var onHoverApp: (Int) -> Void
    public var onClickApp: (Int) -> Void
    public var onHoverWindow: (Int) -> Void
    public var onClickWindow: (Int) -> Void
    public var onDismiss: () -> Void
    public var onOpenPermissions: () -> Void

    public init(
        state: SwitcherState,
        preferences: PreferencesStore,
        onHoverApp: @escaping (Int) -> Void = { _ in },
        onClickApp: @escaping (Int) -> Void = { _ in },
        onHoverWindow: @escaping (Int) -> Void = { _ in },
        onClickWindow: @escaping (Int) -> Void = { _ in },
        onDismiss: @escaping () -> Void = {},
        onOpenPermissions: @escaping () -> Void = {}
    ) {
        self.state = state
        self.preferences = preferences
        self.onHoverApp = onHoverApp
        self.onClickApp = onClickApp
        self.onHoverWindow = onHoverWindow
        self.onClickWindow = onClickWindow
        self.onDismiss = onDismiss
        self.onOpenPermissions = onOpenPermissions
    }

    public var body: some View {
        GeometryReader { geo in
            let palette = GnomeThemePalette.palette(for: preferences.appearance)
            let selectedApp = state.selectedApp
            let trayWindows = selectedApp?.windows ?? []
            let showTray = state.isTrayVisible && !trayWindows.isEmpty

            let metrics = SwitcherLayoutMetrics.compute(
                screenWidth: geo.size.width,
                appCount: state.apps.count,
                selectedAppIndex: state.selectedAppIndex,
                windowCount: trayWindows.count,
                preferredIconSize: CGFloat(preferences.appIconSize),
                preferredThumbnailWidth: CGFloat(preferences.thumbnailMaxWidth)
            )

            ZStack(alignment: .topLeading) {
                // Transparent click-outside backdrop to dismiss the switcher cleanly (only when mouse interaction is enabled).
                if preferences.mouseInteractionEnabled {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onDismiss()
                        }
                }

                if !state.apps.isEmpty {
                    // Keep the top app bar centered cleanly and rock-steady vertically so pressing ↓
                    // to open the window preview tray never causes the top app icons to jump.
                    let topBarHeight = metrics.appIconSize + 74
                    let expandedTotalHeight = topBarHeight + 14 + metrics.thumbnailHeight + 88
                    let centeredTop = ((geo.size.height - topBarHeight) * 0.44).rounded()
                    let maxTopForExpandedTray = (geo.size.height - expandedTotalHeight - 36).rounded()
                    let stableTopOffset = max(56, min(centeredTop, maxTopForExpandedTray))
                    VStack(alignment: .leading, spacing: 14) {
                        // 1. Top GNOME Application Bar
                        appBarView(metrics: metrics, palette: palette, showingTray: showTray)
                            .frame(width: metrics.appBarWidth)
                            .padding(.leading, metrics.appBarLeft)

                        // 2. Bottom GNOME Window Preview Tray aligned under the selected app
                        if showTray {
                            windowTrayView(
                                windows: trayWindows,
                                app: selectedApp,
                                metrics: metrics,
                                palette: palette
                            )
                            .frame(width: metrics.trayWidth)
                            .padding(.leading, metrics.trayLeft)
                            .animation(.easeOut(duration: 0.07), value: metrics.trayLeft)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, stableTopOffset)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func appBarView(
        metrics: SwitcherLayoutMetrics,
        palette: GnomeThemePalette,
        showingTray: Bool
    ) -> some View {
        let content = HStack(spacing: metrics.appSpacing) {
            ForEach(Array(state.apps.enumerated()), id: \.element.id) { index, app in
                appTileView(
                    app: app,
                    index: index,
                    isSelected: index == state.selectedAppIndex,
                    showingTray: showingTray,
                    metrics: metrics,
                    palette: palette
                )
            }
        }
        .padding(.horizontal, metrics.appBarHorizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 10)

        Group {
            if metrics.appBarNeedsScroll {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        content
                    }
                    .onChange(of: state.selectedAppIndex) { _, newIdx in
                        if state.apps.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(state.apps[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                content
            }
        }
        .background(panelBackground(cornerRadius: 20, palette: palette))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.panelBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 10)
    }

    @ViewBuilder
    private func appTileView(
        app: AppGroup,
        index: Int,
        isSelected: Bool,
        showingTray: Bool,
        metrics: SwitcherLayoutMetrics,
        palette: GnomeThemePalette
    ) -> some View {
        let minWindowsForIndicator = preferences.showTrayForSingleWindow ? 1 : 2
        let hasTrayWindows = app.windows.count >= minWindowsForIndicator
        let showBrightTriangle = isSelected && hasTrayWindows && (showingTray || state.focusLevel == .apps)
        let showDimTriangle = !isSelected && app.windows.count > 1

        VStack(spacing: 4) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(nsImage: app.icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: metrics.appIconSize, height: metrics.appIconSize)
                        .opacity(app.isHidden ? 0.62 : 1.0)
                        .shadow(color: Color.black.opacity(0.32), radius: 5, x: 0, y: 2)

                    if preferences.showWindowCountBadge && app.windows.count > 1 {
                        Text("\(app.windows.count)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(Color.black.opacity(0.68))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                            )
                            .offset(x: 5, y: -3)
                    }
                }

                Text(app.name)
                    .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                    .foregroundColor(palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: metrics.appTileWidth - 16)
            }
            .frame(width: metrics.appTileWidth)
            .padding(.top, 10)
            .padding(.bottom, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? (state.focusLevel == .apps ? palette.selectedTileFill : palette.selectedTileSecondaryFill)
                            : Color.clear
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.16) : Color.clear,
                        lineWidth: 1
                    )
            )

            // Iconic GNOME downward-pointing triangle indicator below the app tile.
            DownwardTriangle()
                .fill(
                    showBrightTriangle
                        ? Color.white
                        : (showDimTriangle ? Color.white.opacity(0.28) : Color.clear)
                )
                .frame(width: 13, height: 7)
                .padding(.top, 2)
        }
        .id(app.id)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && preferences.mouseInteractionEnabled {
                onHoverApp(index)
            }
        }
        .onTapGesture {
            if preferences.mouseInteractionEnabled {
                onClickApp(index)
            }
        }
    }

    @ViewBuilder
    private func windowTrayView(
        windows: [WindowItem],
        app: AppGroup?,
        metrics: SwitcherLayoutMetrics,
        palette: GnomeThemePalette
    ) -> some View {
        VStack(spacing: 10) {
            let cards = HStack(alignment: .top, spacing: metrics.windowCardSpacing) {
                ForEach(Array(windows.enumerated()), id: \.element.id) { idx, window in
                    windowCardView(
                        window: window,
                        appIcon: app?.icon,
                        index: idx,
                        isSelected: idx == state.selectedWindowIndex,
                        isTrayFocused: state.focusLevel == .windows,
                        metrics: metrics,
                        palette: palette
                    )
                }
            }
            .padding(.horizontal, metrics.trayHorizontalPadding)
            .padding(.top, 16)
            .padding(.bottom, state.hasScreenRecordingPermission ? 15 : 8)

            if metrics.trayNeedsScroll {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        cards
                    }
                    .onChange(of: state.selectedWindowIndex) { _, newIdx in
                        if windows.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(windows[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                cards
            }

            if !state.hasScreenRecordingPermission {
                Button(action: onOpenPermissions) {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 10.5))
                        Text("Enable Screen Recording in Settings for live window previews")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(palette.secondaryText)
                    .padding(.bottom, 10)
                }
                .buttonStyle(.plain)
            }
        }
        .background(panelBackground(cornerRadius: 20, palette: palette))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.panelBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.48), radius: 24, x: 0, y: 12)
    }

    @ViewBuilder
    private func windowCardView(
        window: WindowItem,
        appIcon: NSImage?,
        index: Int,
        isSelected: Bool,
        isTrayFocused: Bool,
        metrics: SwitcherLayoutMetrics,
        palette: GnomeThemePalette
    ) -> some View {
        let highlightActive = isTrayFocused && isSelected

        VStack(spacing: 11) {
            ZStack {
                if let thumb = window.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: metrics.thumbnailWidth, maxHeight: metrics.thumbnailHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .opacity(window.isMinimized ? 0.72 : 1.0)
                        .shadow(color: Color.black.opacity(0.45), radius: 6, x: 0, y: 3)
                } else {
                    windowPlaceholderView(
                        window: window,
                        appIcon: appIcon,
                        maxWidth: metrics.thumbnailWidth,
                        maxHeight: metrics.thumbnailHeight
                    )
                }

                // Subtle corner status pill for minimized or other-Space windows.
                if window.isMinimized || window.isOnOtherSpace {
                    VStack {
                        HStack {
                            Spacer()
                            Text(window.isMinimized ? "Minimized" : "Other Space")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.white.opacity(0.92))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(Color.black.opacity(0.68))
                                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5))
                                )
                                .padding(6)
                        }
                        Spacer()
                    }
                }
            }
            .frame(width: metrics.thumbnailWidth, height: metrics.thumbnailHeight)

            Text(window.displayTitle)
                .font(.system(size: 12.5, weight: highlightActive ? .medium : .regular))
                .foregroundColor(palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: metrics.thumbnailWidth)
        }
        .padding(10)
        .frame(width: metrics.windowCardWidth)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(highlightActive ? palette.selectedWindowFill : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    highlightActive ? palette.selectedWindowBorder : Color.clear,
                    lineWidth: 1.25
                )
        )
        .id(window.id)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && preferences.mouseInteractionEnabled {
                onHoverWindow(index)
            }
        }
        .onTapGesture {
            if preferences.mouseInteractionEnabled {
                onClickWindow(index)
            }
        }
    }

    @ViewBuilder
    private func windowPlaceholderView(
        window: WindowItem,
        appIcon: NSImage?,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> some View {
        let ratio = window.aspectRatio
        let widthFromHeight = maxHeight * ratio
        let w = min(maxWidth, widthFromHeight)
        let h = min(maxHeight, w / ratio)

        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.18, green: 0.20, blue: 0.25),
                            Color(red: 0.13, green: 0.14, blue: 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )

            VStack(spacing: 0) {
                // Minimal window chrome header bar.
                HStack(spacing: 5) {
                    Circle().fill(Color.white.opacity(0.24)).frame(width: 7, height: 7)
                    Circle().fill(Color.white.opacity(0.20)).frame(width: 7, height: 7)
                    Circle().fill(Color.white.opacity(0.16)).frame(width: 7, height: 7)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.05))

                Spacer()

                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 48, height: 48)
                        .opacity(0.85)
                }

                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .frame(width: max(120, w), height: max(84, h))
        .shadow(color: Color.black.opacity(0.35), radius: 5, x: 0, y: 2)
    }

    @ViewBuilder
    private func panelBackground(cornerRadius: CGFloat, palette: GnomeThemePalette) -> some View {
        ZStack {
            if palette.useVisualEffect {
                VisualEffectBackdrop(material: .hudWindow, cornerRadius: cornerRadius)
            }
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.panelFill)
        }
    }
}
