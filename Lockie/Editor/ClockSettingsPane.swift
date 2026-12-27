import SwiftUI

/// Small Player or Big View: live preview and that view's clock settings.
struct ClockSettingsPane: View {
    let layout: PlayerLayout
    let services: AmbientServices
    let actions: SettingsActions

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
        let clock = settings.clock(for: layout)

        Form {
            Section {
                AmbientView(services: services, context: .preview, forcedLayout: layout)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .allowsHitTesting(false)
                    .accessibilityLabel("Preview")
                    .listRowInsets(EdgeInsets())

                // A black preview needs a reason next to it.
                if layout == .compact, services.wallpaper.isFileUnavailable, services.wallpaper.image == nil {
                    HStack {
                        Text("The file for this wallpaper was moved or deleted, so Lockie cannot show it. Choose it again from a file on your Mac, or see Wallpaper in General.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Wallpaper Settings") { SystemSettingsPage.wallpaper.open() }
                    }
                }
            }

            Section("Clock") {
                StyleRow(selection: binding(\.style))
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))

                LabeledContent("Size") {
                    Slider(value: binding(\.size), in: ClockSettings.sizeRange(for: layout)) {
                        Text("Size")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                    }
                    .labelsHidden()
                }

                Picker("Material", selection: binding(\.material)) {
                    ForEach(ClockMaterial.allCases) { material in
                        Text(material.title).tag(material)
                    }
                }
                .pickerStyle(.segmented)

                if clock.material == .glass, clock.style.usesFrost {
                    LabeledContent("Frost") {
                        Slider(value: binding(\.frost), in: ClockSettings.frostRange) {
                            Text("Frost")
                        } minimumValueLabel: {
                            Text("Clear").foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Text("Solid colour").foregroundStyle(.secondary)
                        }
                        .labelsHidden()
                    }
                }

                LabeledContent("Colour") {
                    HStack(spacing: 14) {
                        ColorSwatches(selection: binding(\.color), layout: layout, wallpaperTint: services.wallpaper.tint ?? .white)
                        CustomColorWell(settings: settings, layout: layout, size: 28)
                    }
                }
            }

            Section("Show") {
                Toggle("Weather", isOn: binding(\.showsWeather))
                if services.battery.hasBattery {
                    Toggle("Battery", isOn: binding(\.showsBattery))
                }
                if layout == .compact {
                    DepthToggle(services: services, isOn: binding(\.showsDepth))
                }
            }

            Section {
                HStack {
                    Button("Reset") { settings.resetView(for: layout) }
                        .disabled(settings.isViewStandard(for: layout))
                    Spacer()
                    Button("Edit on Screen") { actions.editOnScreen(layout) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The Depth switch, with the reason when it has no effect.
private struct DepthToggle: View {
    let services: AmbientServices
    @Binding var isOn: Bool

    var body: some View {
        let image = services.wallpaper.image
        let status = ClockDepth.status(services: services, size: NSScreen.screens.first?.frame.size ?? AmbientLayout.designSize)

        Toggle(isOn: $isOn) {
            Text("Depth")
            Text(status.explanation)
        }
        .disabled(status.isUnavailable)
        // Also while it is off, to know whether there is a subject at all.
        .task(id: image.map { ObjectIdentifier($0) }) { services.depth.prepare(image) }
    }
}

/// One button per clock style, each drawn in its own style.
private struct StyleRow: View {
    @Binding var selection: ClockStyle

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ClockStyle.allCases) { style in
                Button {
                    selection = style
                } label: {
                    VStack(spacing: 6) {
                        StyleSample(style: style)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .padding(.horizontal, 8)
                        Text(style.title)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(selection == style ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(selection == style ? Color.accentColor : Color.secondary.opacity(0.3))
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(selection == style ? .isSelected : [])
            }
        }
    }
}

private struct StyleSample: View {
    let style: ClockStyle

    var body: some View {
        var settings = ClockSettings(size: 60)
        settings.style = style
        settings.height = style == .stretch ? 1.6 : 1
        let glyphs = ClockGlyphCache.shared.glyphs(for: ClockGlyphBuilder.referenceDate, settings: settings, maxHeight: 200)
        // Shrink to fit both the width and the height of the button, so no
        // style spills outside its box.
        return GeometryReader { proxy in
            let fit = min(
                proxy.size.width / max(glyphs.size.width, 1),
                proxy.size.height / max(glyphs.size.height, 1)
            )
            let size = CGSize(width: glyphs.size.width * fit, height: glyphs.size.height * fit)
            glyphs.path
                .applying(CGAffineTransform(scaleX: fit, y: fit))
                .fill(.primary)
                .frame(width: size.width, height: size.height)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

private struct ColorSwatches: View {
    @Binding var selection: ClockColor
    let layout: PlayerLayout
    let wallpaperTint: Color

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ClockColor.choices(for: layout)) { color in
                Button {
                    selection = color
                } label: {
                    ZStack {
                        Circle()
                            .fill(color.color(automatic: .white, wallpaper: wallpaperTint))
                            .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                        if let symbol = color.swatchSymbol {
                            Image(systemName: symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.black.opacity(0.7))
                        }
                    }
                    .frame(width: 22, height: 22)
                    .padding(3)
                    .overlay(
                        Circle().strokeBorder(Color.accentColor, lineWidth: selection == color ? 2 : 0)
                    )
                }
                .buttonStyle(.plain)
                .help(Self.help(for: color, layout: layout))
                .accessibilityLabel(color.title)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
    }

    static func help(for color: ClockColor, layout: PlayerLayout) -> String {
        switch color {
        case .automatic: layout == .full ? "Automatic: tinted by the artwork" : "Automatic: white"
        case .wallpaper: "Wallpaper: tinted to match your wallpaper"
        default: color.title
        }
    }
}

extension ClockColor {
    /// A small symbol on the swatches that are not a fixed colour.
    var swatchSymbol: String? {
        switch self {
        case .automatic: "wand.and.stars"
        case .wallpaper: "photo"
        default: nil
        }
    }
}

/// The system colour well: click it to open the Colors window, with its
/// colour wheel and spectrum. Picking a colour selects Custom, and the clock
/// and preview change while you drag.
struct CustomColorWell: View {
    let settings: AppSettings
    let layout: PlayerLayout
    var size: CGFloat = 28

    private var isSelected: Bool { settings.clock(for: layout).color == .custom }

    var body: some View {
        ColorPicker(
            "Custom colour",
            selection: Binding(
                get: { settings.clock(for: layout).customColor.color },
                set: { newValue in
                    guard let custom = CustomColor(newValue) else { return }
                    var clock = settings.clock(for: layout)
                    clock.customColor = custom
                    clock.color = .custom
                    settings.setClock(clock, for: layout)
                }
            ),
            supportsOpacity: false
        )
        .labelsHidden()
        .frame(height: size)
        .padding(2)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0)
        )
        .help("Custom: pick any colour")
        .accessibilityLabel("Custom colour")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
