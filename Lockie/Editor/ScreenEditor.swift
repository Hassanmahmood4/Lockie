import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Full screen over a live copy of the view, for adjusting the clock,
/// and in the Big View the places of the artwork and the player.
@MainActor
final class ScreenEditorController {
    private let services: AmbientServices
    private var window: OverlayWindow?
    private var keyMonitor: Any?
    private var colorPanelLevel: NSWindow.Level?

    var isShown: Bool { window != nil }

    init(services: AmbientServices) {
        self.services = services
    }

    func show(layout: PlayerLayout) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        guard let screen = NSScreen.screens.first else { return }
        let window = OverlayWindow(screen: screen)
        let editor = ScreenEditorView(services: services, initialLayout: layout, topInset: screen.safeAreaInsets.top) { [weak self] in self?.hide() }
        window.contentView = NSHostingView(rootView: editor)
        // Fades in, as the full-screen view does, so the window is never seen
        // before its contents are drawn.
        window.alphaValue = 0
        self.window = window
        services.beginObserving()

        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            window.animator().alphaValue = 1
        }

        // The Colors window must float above the full-screen editor.
        colorPanelLevel = NSColorPanel.shared.level
        NSColorPanel.shared.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return event }
            MainActor.assumeIsolated { self?.hide() }
            return nil
        }
    }

    func hide() {
        guard let window else { return }
        self.window = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let colorPanelLevel {
            NSColorPanel.shared.level = colorPanelLevel
            if NSColorPanel.shared.isVisible { NSColorPanel.shared.orderOut(nil) }
        }
        colorPanelLevel = nil
        services.endObserving()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                window.orderOut(nil)
                window.contentView = nil
            }
        }
    }
}

struct ScreenEditorView: View {
    let services: AmbientServices
    /// The notch's height on screens that have one, so the top bar sits below it.
    let topInset: CGFloat
    let close: () -> Void

    @State private var layout: PlayerLayout
    /// The bars step aside, as things can be dragged under them.
    @State private var isArranging = false
    @State private var dragStart: (settings: ClockSettings, size: CGSize)?
    @FocusState private var handleFocused: Bool

    init(services: AmbientServices, initialLayout: PlayerLayout, topInset: CGFloat = 0, close: @escaping () -> Void) {
        self.services = services
        self.topInset = topInset
        self.close = close
        _layout = State(initialValue: initialLayout)
    }

    private var settings: AppSettings { services.settings }

    private func binding<Value>(_ keyPath: WritableKeyPath<ClockSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings.clock(for: layout)[keyPath: keyPath] },
            set: { newValue in
                var clock = settings.clock(for: layout)
                clock[keyPath: keyPath] = newValue
                settings.setClock(clock, for: layout)
            }
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = AmbientLayout(size: geometry.size).scale

            ZStack(alignment: .top) {
                AmbientView(services: services, context: .overlay, forcedLayout: layout)
                    .allowsHitTesting(false)

                if layout == .full {
                    BigViewArranger(services: services, size: geometry.size, isDragging: $isArranging)
                }

                TimelineView(.everyMinute) { context in
                    handle(date: context.date, size: geometry.size, scale: scale)
                }

                topBar
                    .opacity(isArranging ? 0 : 1)
                    .padding(.top, topInset + 16)
                    .padding(.horizontal, 28)

                bottomBar
                    .opacity(isArranging ? 0 : 1)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 28)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(.easeOut(duration: 0.2), value: isArranging)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    // MARK: Corner handle

    /// Where the clock numerals sit, in points.
    private func clockFrame(glyphs: ClockGlyphs, size: CGSize, scale: CGFloat) -> CGRect {
        let top = (AmbientLayout.clockTop + ClockBlock.dateHeight + ClockBlock.spacing) * scale
        let width = glyphs.size.width * scale
        return CGRect(x: (size.width - width) / 2, y: top, width: width, height: glyphs.size.height * scale)
    }

    private func handle(date: Date, size: CGSize, scale: CGFloat) -> some View {
        let clock = settings.clock(for: layout)
        let glyphs = ClockGlyphCache.shared.glyphs(for: date, settings: clock, maxHeight: ClockSettings.maxHeight(for: layout))
        let frame = clockFrame(glyphs: glyphs, size: size, scale: scale)
        let side: CGFloat = 44

        return CornerArc()
            .stroke(.white, style: StrokeStyle(lineWidth: handleFocused ? 5 : 4, lineCap: .round))
            .frame(width: 22, height: 22)
            .shadow(color: .black.opacity(0.35), radius: 4)
            .frame(width: side, height: side)
            .contentShape(.rect)
            .position(x: frame.maxX + 4, y: frame.maxY + 4)
            .focusable()
            .focusEffectDisabled()
            .focused($handleFocused)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if dragStart == nil { dragStart = (clock, glyphs.size) }
                        guard let start = dragStart else { return }
                        let translation = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
                        settings.setClock(
                            ClockResize.resized(start.settings, startSize: start.size, translation: translation, layout: layout),
                            for: layout
                        )
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let key: ClockResize.Key
                switch press.key {
                case .leftArrow: key = .left
                case .rightArrow: key = .right
                case .upArrow: key = .up
                default: key = .down
                }
                settings.setClock(ClockResize.stepped(settings.clock(for: layout), key: key, layout: layout), for: layout)
                return .handled
            }
            .onTapGesture { handleFocused = true }
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .accessibilityElement()
            .accessibilityLabel("Clock size")
            .accessibilityValue("\(Int(clock.size))")
            .accessibilityAdjustableAction { direction in
                let key: ClockResize.Key = direction == .increment ? .right : .left
                settings.setClock(ClockResize.stepped(settings.clock(for: layout), key: key, layout: layout), for: layout)
            }
    }

    // MARK: Bars

    private var topBar: some View {
        HStack {
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)

            Picker("View", selection: $layout) {
                Text("Small Player").tag(PlayerLayout.compact)
                Text("Big View").tag(PlayerLayout.full)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)

            Spacer()

            Button("Reset") { settings.resetView(for: layout) }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(settings.isViewStandard(for: layout))
        }
    }

    private var bottomBar: some View {
        let clock = settings.clock(for: layout)

        return HStack(spacing: 18) {
            Menu {
                Picker("Style", selection: binding(\.style)) {
                    ForEach(ClockStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(clock.style.title, systemImage: "textformat")
            }
            .menuStyle(.button)
            .fixedSize()

            BarSlider(title: "Size", value: binding(\.size), range: ClockSettings.sizeRange(for: layout))
            BarSlider(title: "Height", value: binding(\.height), range: ClockSettings.heightRange)
                .disabled(!clock.style.usesHeightAndThickness)
            BarSlider(title: "Thickness", value: binding(\.thickness), range: ClockSettings.thicknessRange)
                .disabled(!clock.style.usesHeightAndThickness)
            Picker("Material", selection: binding(\.material)) {
                ForEach(ClockMaterial.allCases) { material in
                    Text(material.title).tag(material)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            BarSlider(title: "Frost", value: binding(\.frost), range: ClockSettings.frostRange)
                .disabled(!clock.style.usesFrost || clock.material == .solid)

            EditorSwatches(selection: binding(\.color), layout: layout, wallpaperTint: services.wallpaper.tint ?? .white)
            CustomColorWell(settings: settings, layout: layout, size: 18)

            Toggle(isOn: binding(\.showsWeather)) {
                Label("Weather", systemImage: "cloud.sun")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .help("Weather")

            if services.battery.hasBattery {
                Toggle(isOn: binding(\.showsBattery)) {
                    Label("Battery", systemImage: "battery.75percent")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("Battery")
            }

            if layout == .compact {
                let status = ClockDepth.status(services: services, size: NSScreen.screens.first?.frame.size ?? AmbientLayout.designSize)
                Toggle(isOn: binding(\.showsDepth)) {
                    Label("Depth", systemImage: "square.2.layers.3d")
                }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .disabled(status.isUnavailable)
                .help("Depth: \(status.explanation)")
                .task(id: services.wallpaper.image.map { ObjectIdentifier($0) }) { services.depth.prepare(services.wallpaper.image) }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .controlSize(.small)
    }
}

/// The handle: a quarter circle hugging the bottom-right corner.
private struct CornerArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.minX, y: rect.minY),
            radius: rect.width,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        return path
    }
}

private struct BarSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(spacing: 2) {
            Slider(value: $value, in: range) { Text(title) }
                .labelsHidden()
                .frame(width: 110)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct EditorSwatches: View {
    @Binding var selection: ClockColor
    let layout: PlayerLayout
    let wallpaperTint: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ClockColor.choices(for: layout)) { color in
                Button {
                    selection = color
                } label: {
                    ZStack {
                        Circle().fill(color.color(automatic: .white, wallpaper: wallpaperTint))
                        if let symbol = color.swatchSymbol {
                            Image(systemName: symbol)
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.black.opacity(0.7))
                        }
                    }
                    .frame(width: 16, height: 16)
                    .padding(2)
                    .overlay(Circle().strokeBorder(.white, lineWidth: selection == color ? 1.5 : 0))
                }
                .buttonStyle(.plain)
                .help(color.title)
                .accessibilityLabel(color.title)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }
}
