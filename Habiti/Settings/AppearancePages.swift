import HabitiCore
import PhotosUI
import SwiftUI

/// Settings › Appearance (spec 4.17): mode, accent colour with a preview of the app icon, and the
/// background.
struct AppearancePage: View {
    @Environment(Appearance.self) private var appearance

    var body: some View {
        @Bindable var appearance = appearance
        HabitiForm {
            Section("Mode") {
                Picker("Mode", selection: $appearance.mode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("appearance.mode")
            }

            Section {
                AccentSwatches()
                    .padding(.vertical, 6)
            } header: {
                Text("Accent colour")
            } footer: {
                Text(appearance.matchesBackground ? String(localized: "Match background") : appearance.preset.title)
            }

            Section("App icon") {
                HStack(spacing: 14) {
                    AppIconPreview(color: appearance.preset.color)
                        .frame(width: 60, height: 60)
                    Text(appearance.matchesBackground
                         ? "The icon stays on your last colour, because iOS only allows icons that are built into the app."
                         : "The app icon changes to match. iOS shows a short notice each time.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if appearance.matchesBackground {
                    // MBG-05
                    Button("Use nearest icon colour (\(appearance.nearestPreset.title))") { appearance.useNearestIcon() }
                        .accessibilityIdentifier("appearance.nearestIcon")
                }
            }

            Section {
                NavigationLink(value: SettingsPage.background) {
                    LabeledContent("Background", value: appearance.usesWallpaper ? String(localized: "Wallpaper") : String(localized: "Plain"))
                }
                .accessibilityIdentifier("appearance.background")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The eight preset colours, and Match background while the wallpaper is on (MBG-01).
struct AccentSwatches: View {
    @Environment(Appearance.self) private var appearance

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
            ForEach(AccentPreset.allCases, id: \.self) { preset in
                swatch(preset.title, selected: !appearance.matchesBackground && appearance.preset == preset, id: preset.rawValue) {
                    Circle().fill(preset.color)
                } choose: {
                    withAnimation(.easeInOut(duration: 0.3)) { appearance.choose(preset) }
                }
            }
            if appearance.usesWallpaper {
                swatch(String(localized: "Match background"), selected: appearance.matchesBackground, id: "match") {
                    Circle()
                        .fill(Color(uiColor: appearance.matchedUIColor))
                        .overlay {
                            Image(systemName: "photo.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                } choose: {
                    withAnimation(.easeInOut(duration: 0.3)) { appearance.chooseMatchBackground() }
                }
            }
        }
    }

    private func swatch(_ name: String, selected: Bool, id: String, @ViewBuilder circle: () -> some View, choose: @escaping () -> Void) -> some View {
        let content = circle()
        return Button(action: choose) {
            content
                .frame(width: 40, height: 40)
                .padding(5)
                .overlay {
                    if selected { Circle().strokeBorder(Color.primary, lineWidth: 2.5) }
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("accent.\(id)")
    }
}

/// The app icon, drawn small: heat-map tiles whose darkest ones form an "H" (design section 2.5).
/// scripts/make_icons.py uses the same shades.
struct AppIconPreview: View {
    let color: Color

    static let shades: [[Double]] = [
        [0.20, 0.85, 0.25, 0.85, 0.15],
        [0.40, 1.00, 0.35, 1.00, 0.35],
        [0.25, 0.85, 1.00, 0.85, 0.25],
        [0.35, 1.00, 0.30, 1.00, 0.40],
        [0.15, 0.85, 0.20, 0.85, 0.20],
    ]

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            let gap = side * 0.03
            let cell = (side * 0.72 - 4 * gap) / 5
            VStack(spacing: gap) {
                ForEach(0..<5, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<5, id: \.self) { column in
                            RoundedRectangle(cornerRadius: cell * 0.25, style: .continuous)
                                .fill(color.opacity(Self.shades[row][column]))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .background(color.opacity(0.08))
            .background(.white)
            .clipShape(.rect(cornerRadius: side * 0.225, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: side * 0.225, style: .continuous).strokeBorder(Color(.separator), lineWidth: 0.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Settings › Appearance › Background (BG-01, BG-02): Plain or Wallpaper, the photo and its frost.
struct BackgroundPage: View {
    @Environment(Appearance.self) private var appearance
    @State private var photo: PhotosPickerItem?
    @State private var working = false
    @State private var failed = false

    var body: some View {
        HabitiForm {
            Section {
                Picker("Background", selection: Binding(
                    get: { appearance.usesWallpaper },
                    set: { on in withAnimation(.easeInOut(duration: 0.3)) { appearance.useWallpaper(on) } }
                )) {
                    Text("Plain").tag(false)
                    Text("Wallpaper").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("background.kind")
            } footer: {
                if appearance.usesWallpaper && appearance.reduceTransparency {
                    Text("Reduce Transparency is on in iOS Settings, so the plain background is used.")
                }
            }

            if appearance.usesWallpaper {
                Section {
                    if let image = appearance.image {
                        preview(image)
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        HStack {
                            Label("Choose photo…", systemImage: "photo.on.rectangle")
                            if working {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(working)
                    .accessibilityIdentifier("background.choose")
                } header: {
                    Text("Image")
                } footer: {
                    Text("To match your Home Screen, choose the same photo as your wallpaper. The image stays on this device, and turning Wallpaper off deletes it.")
                }

                // BG-06: iPadOS has no Get Wallpaper action.
                if UIDevice.current.userInterfaceIdiom == .phone {
                    dailySection
                }

                Section("Look") {
                    Picker("Frost", selection: Binding(
                        get: { appearance.frost },
                        set: { level in run { try await appearance.setFrost(level) } }
                    )) {
                        Text("Light").tag(FrostLevel.light)
                        Text("Standard").tag(FrostLevel.standard)
                        Text("Strong").tag(FrostLevel.strong)
                    }
                    AccentSwatches().padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Background")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            run {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw BackgroundImage.PrepareError.unreadable }
                try await appearance.setBackground(data)
            }
        }
        .alert("That photo couldn't be used.", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Try another one.")
        }
    }

    /// BG-04, BG-05: the daily update with a Shortcuts automation.
    private var dailySection: some View {
        @Bindable var appearance = appearance
        return Section {
            Toggle("Update daily with Shortcuts", isOn: $appearance.updatesDaily.animation(.snappy))
                .accessibilityIdentifier("background.daily")
            if appearance.updatesDaily {
                if let last = appearance.missedUpdatesSince() {
                    Label("No update since \(Self.sinceText(last)). Check the automation in Shortcuts.", systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("background.missed")
                }
                NavigationLink("How to set it up") { DailyWallpaperGuide() }
                    .accessibilityIdentifier("background.guide")
            }
        } header: {
            Text("Every day")
        } footer: {
            Text("Follows your Home Screen: an automation sends your wallpaper to Habiti each day at 10:15, even when Habiti is closed.")
        }
    }

    /// "Friday", or the date when that is more than 6 days ago.
    private static func sinceText(_ date: Date) -> String {
        let day = LocalDay(date: date)
        return day.days(until: LocalDay(date: .now)) < 7 ? Wording.weekdayName(day.weekday) : Wording.shortDate(day)
    }

    private func preview(_ image: UIImage) -> some View {
        Color.clear
            .frame(height: 150)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .bottomLeading) {
                if let updated = appearance.updatedAt {
                    Text(updatedText(updated))
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: .capsule)
                        .padding(8)
                }
            }
            .accessibilityElement(children: .combine)
    }

    /// "Updated today, 10:15" (BG-01).
    private func updatedText(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return String(localized: "Updated today, \(time)") }
        return String(localized: "Updated \(date.formatted(date: .abbreviated, time: .omitted)), \(time)")
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        working = true
        Task { @MainActor in
            do {
                try await work()
            } catch {
                failed = true
            }
            working = false
        }
    }
}

/// How to make the daily automation (BG-04). Apps can't create automations themselves, so the steps are
/// done once by hand.
struct DailyWallpaperGuide: View {
    @Environment(\.openURL) private var openURL

    private static let steps: [LocalizedStringKey] = [
        "Open **Shortcuts** and tap **Automation**.",
        "Tap **+**, then **Time of Day**.",
        "Set the time to **10:15**, and choose **Daily** and **Run Immediately**. Tap **Next**.",
        "Tap **New Blank Automation**, and add the action **Get Wallpaper**.",
        "Add the action **Set Habiti Background**. It takes the image from the action above it.",
        "Tap **✓**. To try it now, open the automation and tap the play button.",
    ]

    var body: some View {
        HabitiForm {
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(verbatim: "\(index + 1)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Color.habitiAccent)
                        Text(step)
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("You do this once. After that, Habiti's background changes with your wallpaper every day.")
            }
            Section {
                Button("Open Shortcuts", systemImage: "arrow.up.forward.app") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
                .accessibilityIdentifier("guide.open")
            }
        }
        .navigationTitle("Daily wallpaper")
        .navigationBarTitleDisplayMode(.inline)
    }
}
