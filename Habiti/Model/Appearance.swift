import CoreImage
import HabitiCore
import ImageIO
import Observation
import SwiftUI
import UIKit

/// Light, Dark or System (spec 4.17, Appearance).
enum AppearanceMode: String, CaseIterable, Identifiable {
    case light, dark, system
    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        case .system: return String(localized: "System")
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return .unspecified
        }
    }
}

extension AccentPreset {
    var title: String {
        switch self {
        case .teal: return String(localized: "Teal")
        case .blue: return String(localized: "Blue")
        case .indigo: return String(localized: "Indigo")
        case .purple: return String(localized: "Purple")
        case .pink: return String(localized: "Pink")
        case .orange: return String(localized: "Orange")
        case .green: return String(localized: "Green")
        case .graphite: return String(localized: "Graphite")
        }
    }

    /// Apple's system colours, with their own Light and Dark versions (spec 2.4). Teal is Habiti's.
    var uiColor: UIColor {
        switch self {
        case .teal: return UIColor(named: "AccentColor") ?? .systemTeal
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .graphite: return .systemGray
        }
    }

    var color: Color { Color(uiColor: uiColor) }

    /// The alternate app icon for the colour, or nil for teal, the main icon (spec 12.4).
    var iconName: String? {
        self == .teal ? nil : "AppIcon-" + rawValue.capitalized
    }
}

extension RGBColor {
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }

    init(_ color: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        self.init(red: min(max(red, 0), 1), green: min(max(green, 0), 1), blue: min(max(blue, 0), 1))
    }
}

/// How Habiti looks: Light or Dark, the accent colour and the background (spec 4.17 and 4.18).
///
/// The mode and preset accent sync from M4. The wallpaper and the accent matched to it belong to this
/// device, because each device has its own wallpaper (BG-07, MBG-04).
@MainActor
@Observable
final class Appearance {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let directory: URL

    private enum Keys {
        static let mode = "appearance.mode"
        static let accent = "appearance.accent"
        static let wallpaper = "appearance.wallpaper"
        static let frost = "appearance.frost"
        static let matches = "appearance.matchBackground"
        static let iconFollows = "appearance.iconFollowsWallpaper"
        static let background = "appearance.backgroundDetails"
        static let dailyUpdate = "appearance.dailyUpdate"
        static let dailySince = "appearance.dailyUpdateSince"
    }

    /// What was worked out from the background image when it was saved.
    private struct Details: Codable {
        var updatedAt: Date
        var matched: MatchedAccent?
        var plan: FrostPlan
    }

    /// The tests leave the app icon alone, because iOS shows a notice for each change.
    init(defaults: UserDefaults, directory: URL = Appearance.defaultDirectory, changesIcon: Bool = true) {
        self.changesIcon = changesIcon
        self.defaults = defaults
        self.directory = directory
        mode = defaults.string(forKey: Keys.mode).flatMap(AppearanceMode.init(rawValue:)) ?? .system
        preset = defaults.string(forKey: Keys.accent).flatMap(AccentPreset.init(rawValue:)) ?? .teal
        usesWallpaper = defaults.bool(forKey: Keys.wallpaper)
        frost = defaults.string(forKey: Keys.frost).flatMap(FrostLevel.init(rawValue:)) ?? .standard
        matchesBackground = defaults.bool(forKey: Keys.matches)
        // Before this setting existed, the icon only followed a preset.
        iconFollowsWallpaper = defaults.object(forKey: Keys.iconFollows) as? Bool
            ?? (defaults.bool(forKey: Keys.matches) && defaults.bool(forKey: Keys.wallpaper))
        reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
        updatesDaily = defaults.bool(forKey: Keys.dailyUpdate)
        dailySince = defaults.object(forKey: Keys.dailySince) as? Date
        if let data = defaults.data(forKey: Keys.background), let stored = try? JSONDecoder().decode(Details.self, from: data) {
            details = stored
        }
        image = UIImage(contentsOfFile: imageURL.path)
        frosted = UIImage(contentsOfFile: frostedURL.path)
        clear = UIImage(contentsOfFile: clearURL.path)
        middle = UIImage(contentsOfFile: middleURL.path)
        NotificationCenter.default.addObserver(forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
            }
        }
        // An image saved by an earlier version has no copy yet for Habits (BG-09) or the celebrations (BG-12).
        if usesWallpaper, image != nil, clear == nil || details?.plan.clear == nil || middle == nil || details?.plan.middle == nil {
            Task { try? await setFrost(frost) }
        }
    }

    // MARK: Mode

    var mode: AppearanceMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Keys.mode)
            applyMode()
        }
    }

    /// Sets Light or Dark on the app's windows, so sheets change with everything else.
    func applyMode() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = mode.style }
        }
    }

    // MARK: Accent colour (spec 2.4, 4.18.1)

    /// The last preset chosen.
    private(set) var preset: AccentPreset

    /// The ninth choice, Match background. Only offered with a wallpaper (MBG-01).
    private(set) var matchesBackground: Bool {
        didSet { defaults.set(matchesBackground, forKey: Keys.matches) }
    }

    /// Picks a preset, and changes the app icon to match (M3-07).
    func choose(_ preset: AccentPreset) {
        matchesBackground = false
        self.preset = preset
        defaults.set(preset.rawValue, forKey: Keys.accent)
        iconFollowsWallpaper = false
        updateIcon()
    }

    /// Puts back the mode and preset of a backup. The wallpaper and Match background belong to this
    /// device, so they stay as they are (BAK-03).
    func restore(mode: AppearanceMode, preset: AccentPreset) {
        self.mode = mode
        guard preset != self.preset else { return }
        self.preset = preset
        defaults.set(preset.rawValue, forKey: Keys.accent)
        updateIcon()
    }

    func chooseMatchBackground() {
        guard usesWallpaper else { return }
        matchesBackground = true
        iconFollowsWallpaper = true
        updateIcon()
    }

    /// The colour of rings, fills, heat maps, the + button and the selected tab.
    var accent: Color { Color(uiColor: accentUIColor) }

    var accentUIColor: UIColor {
        guard matchesBackground && usesWallpaper else { return preset.uiColor }
        return matchedUIColor
    }

    /// The accent for small text straight on the background of Habits, such as the line under the heading:
    /// a darker or lighter shade of it where the accent itself is hard to read (NAV-08).
    ///
    /// - Parameter scheme: Light or Dark mode, not the colours that text on the wallpaper has (BG-10).
    func textAccent(_ scheme: ColorScheme) -> Color {
        let clear = showsWallpaper ? details?.plan.clear : nil
        let isWhite = usesWhiteText(scheme)
        let own = RGBColor(accentUIColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: isWhite ? .dark : .light)))
        let background = scheme == .dark ? clear?.darkBackground ?? .black : clear?.lightBackground ?? .white
        return Color(uiColor: own.readable(on: background, besides: isWhite ? .white : .black).uiColor)
    }

    /// The colour matched to the current image. An almost grey image gives Graphite.
    var matchedUIColor: UIColor {
        guard let matched = details?.matched else { return AccentPreset.graphite.uiColor }
        let light = matched.light.uiColor, dark = matched.dark.uiColor
        return UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light }
    }

    // MARK: App icon (MBG-05)

    /// Whether the icon takes the colour of the wallpaper. On from the moment the wallpaper is switched on
    /// or Match background is chosen, and off when a preset is picked.
    private(set) var iconFollowsWallpaper: Bool {
        didSet { defaults.set(iconFollowsWallpaper, forKey: Keys.iconFollows) }
    }

    /// The colour the icon should have: the bundled one closest in hue to the wallpaper, Graphite for an
    /// almost grey image, or else the preset.
    var iconPreset: AccentPreset {
        guard iconFollowsWallpaper, usesWallpaper, let details else { return preset }
        return details.matched.map { AccentPreset.nearest(to: $0.light) } ?? .graphite
    }

    /// Changes the icon when its colour is out of date. iOS shows a notice, so this waits until Habiti is
    /// open and the welcome has gone; `RootView` calls it then.
    func updateIcon() {
        guard UIApplication.shared.applicationState != .background, !waitsWithIcon else { return }
        setIcon(iconPreset)
    }

    /// True while the welcome covers the app.
    @ObservationIgnored var waitsWithIcon = false

    /// The icon to change to, while iOS is still busy with an earlier change.
    @ObservationIgnored private var nextIcon: AccentPreset?
    @ObservationIgnored private var isChangingIcon = false
    @ObservationIgnored private let changesIcon: Bool

    /// Changes one icon at a time. While iOS waits for its notice to be closed, even asking for the
    /// current icon would freeze the app.
    private func setIcon(_ preset: AccentPreset) {
        let application = UIApplication.shared
        guard changesIcon, application.supportsAlternateIcons else { return }
        guard !isChangingIcon else {
            nextIcon = preset
            return
        }
        guard application.alternateIconName != preset.iconName else { return }
        isChangingIcon = true
        Task {
            // iOS shows its own notice each time (design section 2.5).
            try? await application.setAlternateIconName(preset.iconName)
            isChangingIcon = false
            if let next = nextIcon {
                nextIcon = nil
                setIcon(next)
            }
        }
    }

    // MARK: Background (spec 4.18)

    private(set) var usesWallpaper: Bool {
        didSet { defaults.set(usesWallpaper, forKey: Keys.wallpaper) }
    }

    private(set) var frost: FrostLevel {
        didSet { defaults.set(frost.rawValue, forKey: Keys.frost) }
    }

    private var details: Details? {
        didSet { defaults.set(details.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.background) }
    }

    /// The chosen image, the blurred copy behind Statistics, Settings and their pages, and the clearer copy
    /// behind Habits (BG-09).
    private(set) var image: UIImage?
    private(set) var frosted: UIImage?
    private(set) var clear: UIImage?
    /// The copy behind the celebrations, between those two (BG-12).
    private(set) var middle: UIImage?
    private(set) var reduceTransparency: Bool
    /// The size of the app's window, so the wallpaper stays still while screens slide over it.
    var windowSize: CGSize = .zero

    var updatedAt: Date? { image == nil ? nil : details?.updatedAt }

    /// Whether the frosted wallpaper is drawn. With Reduce Transparency on, or before an image is
    /// chosen, the plain background is used (M3-14).
    var showsWallpaper: Bool { usesWallpaper && !reduceTransparency && frosted != nil }

    /// The wallpaper with the frosting of one level, tint included. It is prepared once and kept, so that a
    /// screen that moves only has one opaque picture to draw (NAV-15).
    func wallpaper(_ level: FrostDepth, dark: Bool) -> UIImage? {
        let copy: UIImage? = switch level {
        case .habits: clear
        case .celebration: middle
        case .main, .page: nil
        }
        guard let source = copy ?? frosted else { return nil }
        let key = WallpaperKey(level: level, dark: dark, source: ObjectIdentifier(source))
        if let ready = prepared[key] { return ready }
        let plan = details?.plan
        var tints: [Double]
        if level == .habits, clear != nil, let habits = plan?.clear {
            tints = [dark ? habits.darkTint : habits.lightTint]
        } else if level == .celebration, middle != nil, let middle = plan?.middle {
            tints = [dark ? middle.darkTint : middle.lightTint]
        } else {
            tints = [(dark ? plan?.darkTint : plan?.lightTint) ?? 0.4]
        }
        // Pages have a stronger tint, because iOS draws the headings of their lists in grey.
        if level == .page { tints.append(dark ? 0.25 : 0.35) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = source.scale
        format.opaque = true
        let bounds = CGRect(origin: .zero, size: source.size)
        let picture = UIGraphicsImageRenderer(size: source.size, format: format).image { context in
            let zoomed = CGSize(width: bounds.width * Self.zoom, height: bounds.height * Self.zoom)
            source.draw(in: CGRect(
                x: (bounds.width - zoomed.width) / 2, y: (bounds.height - zoomed.height) / 2, width: zoomed.width, height: zoomed.height
            ))
            for tint in tints {
                (dark ? UIColor.black : .white).withAlphaComponent(tint).setFill()
                context.fill(bounds, blendMode: .normal)
            }
        }
        prepared[key] = picture
        return picture
    }

    /// iOS draws a wallpaper larger than the screen, so Habiti does too, and the two line up (BG-13).
    /// Measured on Luke's iPhone, by comparing the Home Screen with Habiti: 1.13, from the middle.
    private static let zoom: CGFloat = 1.13

    private struct WallpaperKey: Hashable {
        let level: FrostDepth
        let dark: Bool
        let source: ObjectIdentifier
    }

    /// The pictures that `wallpaper` has made.
    @ObservationIgnored private var prepared: [WallpaperKey: UIImage] = [:]

    /// Whether text that sits straight on the background of Habits is white (BG-10): in Dark mode, and over
    /// a dark wallpaper in Light mode too, like the names on the Home Screen.
    func usesWhiteText(_ scheme: ColorScheme) -> Bool {
        scheme == .dark || showsWallpaper && clear != nil && details?.plan.clear?.whiteText == true
    }

    /// How strong the shade behind that text is.
    func textShade(_ scheme: ColorScheme) -> Double {
        guard showsWallpaper, let clear = details?.plan.clear else { return 0 }
        return scheme == .dark ? clear.darkShade : clear.lightShade
    }

    /// The opacity of the cards on Habits, which are more solid than the others because the wallpaper behind
    /// them is clearer.
    var habitCardOpacity: (light: Double, dark: Double) {
        guard let clear = details?.plan.clear else { return (FrostPlan.cardOpacity, FrostPlan.cardOpacity) }
        return (clear.lightCardOpacity, clear.darkCardOpacity)
    }

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Background", directoryHint: .isDirectory)
    }

    private var imageURL: URL { directory.appending(path: "image.jpg") }
    private var frostedURL: URL { directory.appending(path: "frosted.jpg") }
    private var clearURL: URL { directory.appending(path: "clear.jpg") }
    private var middleURL: URL { directory.appending(path: "middle.jpg") }

    func useWallpaper(_ on: Bool) {
        guard on != usesWallpaper else { return }
        usesWallpaper = on
        iconFollowsWallpaper = on
        if !on {
            // Turning the option off deletes the image (BG-07), and the accent goes back to the last
            // preset (MBG-01).
            matchesBackground = false
            updatesDaily = false
            removeImage()
            updateIcon()
        }
    }

    /// Saves a new background: scales it to the screen, frosts it and matches the accent. The change
    /// fades in over 0.3 seconds (MBG-02).
    func setBackground(_ data: Data) async throws {
        let level = frost
        let longest = max(windowSize.width, windowSize.height, 900) * (UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.scale }.max() ?? 3)
        let prepared = try await Task.detached(priority: .userInitiated) {
            try BackgroundImage.prepare(data, longestSide: longest, level: level)
        }.value
        try save(prepared, updatedAt: .now)
        updateIcon()
    }

    /// Set Habiti Background (BG-03): switches the wallpaper on if needed, and saves the image.
    ///
    /// Match background stays on, with the colour of the new image. It also comes on when the shortcut is
    /// what switches the wallpaper on. A preset chosen while the wallpaper was on is kept (MBG-06).
    func setBackgroundFromShortcut(_ data: Data) async throws {
        try await setBackground(data)
        // The saved choices are read again, because iOS can start Habiti for a shortcut before the iPhone
        // has first been unlocked, when they can't be read yet.
        let matches = defaults.bool(forKey: Keys.matches) || !defaults.bool(forKey: Keys.wallpaper)
        // The same goes for the icon.
        let followed = defaults.object(forKey: Keys.iconFollows) as? Bool ?? matches
        let follows = followed || !defaults.bool(forKey: Keys.wallpaper)
        withAnimation(.easeInOut(duration: 0.3)) {
            usesWallpaper = true
            if matches { matchesBackground = true }
        }
        iconFollowsWallpaper = follows
        updateIcon()
    }

    // MARK: Daily update (BG-04, BG-05)

    /// Whether the user has set up a daily automation in Shortcuts, so that Habiti can say when it stops
    /// working.
    var updatesDaily: Bool {
        didSet {
            guard updatesDaily != oldValue else { return }
            defaults.set(updatesDaily, forKey: Keys.dailyUpdate)
            dailySince = updatesDaily ? .now : nil
        }
    }

    /// When the daily option was switched on.
    private(set) var dailySince: Date? {
        didSet { defaults.set(dailySince, forKey: Keys.dailySince) }
    }

    /// The last update, when none has come for 3 days while the daily option is on (BG-05). Before the first
    /// update, it is when the option was switched on.
    func missedUpdatesSince(now: Date = .now) -> Date? {
        guard updatesDaily, usesWallpaper, let dailySince else { return nil }
        let last = max(updatedAt ?? dailySince, dailySince)
        return now.timeIntervalSince(last) >= 3 * 24 * 60 * 60 ? last : nil
    }

    #if DEBUG
    /// For the screenshot of the note about missed updates (M4-15).
    func pretendDailyUpdate(since date: Date) {
        updatesDaily = true
        dailySince = date
        details?.updatedAt = date
    }
    #endif

    /// Changes how strongly the image is frosted.
    func setFrost(_ level: FrostLevel) async throws {
        frost = level
        guard let data = try? Data(contentsOf: imageURL), let updatedAt else { return }
        let prepared = try await Task.detached(priority: .userInitiated) {
            try BackgroundImage.prepare(data, longestSide: nil, level: level)
        }.value
        // A newer choice may have been made while this one was being prepared.
        guard frost == level else { return }
        try save(prepared, updatedAt: updatedAt)
    }

    private func save(_ prepared: BackgroundImage, updatedAt: Date) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try prepared.image.write(to: imageURL, options: .atomic)
        try prepared.frosted.write(to: frostedURL, options: .atomic)
        try prepared.clear.write(to: clearURL, options: .atomic)
        try prepared.middle.write(to: middleURL, options: .atomic)
        self.prepared = [:]
        withAnimation(.easeInOut(duration: 0.3)) {
            image = UIImage(data: prepared.image)
            frosted = UIImage(data: prepared.frosted)
            clear = UIImage(data: prepared.clear)
            middle = UIImage(data: prepared.middle)
            details = Details(updatedAt: updatedAt, matched: prepared.matched, plan: prepared.plan)
        }
    }

    private func removeImage() {
        try? FileManager.default.removeItem(at: directory)
        image = nil
        frosted = nil
        clear = nil
        middle = nil
        details = nil
        prepared = [:]
    }

    /// Back to the first-launch look, for Delete all data (SET-01) and UI tests.
    func reset() {
        // The colour first, so that the icon changes once.
        choose(.teal)
        useWallpaper(false)
        removeImage()
        frost = .standard
        mode = .system
    }
}

/// A background image ready to use: scaled, frosted, and with its colours measured.
struct BackgroundImage: Sendable {
    let image: Data
    let frosted: Data
    /// The clearer copy for Habits (BG-09).
    let clear: Data
    /// The copy for the celebrations (BG-12).
    let middle: Data
    let matched: MatchedAccent?
    let plan: FrostPlan

    enum PrepareError: Error {
        case unreadable
    }

    /// - Parameter longestSide: The most pixels to keep along the longer side, or nil to keep the
    ///   image as it is.
    static func prepare(_ data: Data, longestSide: CGFloat?, level: FrostLevel) throws -> BackgroundImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw PrepareError.unreadable }
        func scaled(_ side: CGFloat) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary)
        }
        // The blur hides all detail, so a small copy is enough for the frosted version.
        guard let small = scaled(480), let medium = scaled(1200) else { throw PrepareError.unreadable }

        let kept: Data
        if let longestSide {
            guard let full = scaled(longestSide), let jpeg = UIImage(cgImage: full).jpegData(compressionQuality: 0.85) else { throw PrepareError.unreadable }
            kept = jpeg
        } else {
            kept = data
        }

        guard let frosted = blurred(small, share: level.blurShare),
              let clear = blurred(medium, share: level.clearBlurShare),
              let middle = blurred(medium, share: level.middleBlurShare),
              let pixels = Self.pixels(of: small) else { throw PrepareError.unreadable }

        let plan = FrostPlan(pixels: pixels, width: sampleSide, level: level)
        return BackgroundImage(image: kept, frosted: frosted, clear: clear, middle: middle, matched: AccentMatcher.accent(pixels: pixels, frost: plan), plan: plan)
    }

    /// - Parameter share: The blur, as a share of the image's shorter side.
    private static func blurred(_ image: CGImage, share: Double) -> Data? {
        let input = CIImage(cgImage: image)
        let radius = Double(min(image.width, image.height)) * share
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: input.extent)
        return CIContext().createCGImage(output, from: input.extent).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.9) }
    }

    private static let sampleSide = 64

    /// The image shrunk to 64 × 64 pixels (spec 4.18.1).
    private static func pixels(of image: CGImage) -> [RGBColor]? {
        let side = sampleSide
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return stride(from: 0, to: bytes.count, by: 4).map {
            RGBColor(red: Double(bytes[$0]) / 255, green: Double(bytes[$0 + 1]) / 255, blue: Double(bytes[$0 + 2]) / 255)
        }
    }
}

// MARK: - Colours and backgrounds for views

extension Color {
    /// The app's accent colour. Views that read it redraw when it changes.
    @MainActor static var habitiAccent: Color { AppEnvironment.shared.appearance.accent }

    /// The background of rows and cards: solid as in iOS's grouped lists, or a frosted card over the
    /// wallpaper (spec 4.18).
    /// iOS can ask for the colour away from the main thread while it draws an animation, so the closure
    /// is @Sendable: without that the app stops there.
    @MainActor static var habitiCard: Color {
        guard AppEnvironment.shared.appearance.showsWallpaper else { return Color(.secondarySystemGroupedBackground) }
        let dark = FrostPlan.darkCardColor.uiColor.withAlphaComponent(FrostPlan.cardOpacity)
        let light = UIColor.white.withAlphaComponent(FrostPlan.cardOpacity)
        return Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    /// The background of the habit rows, over the clearer wallpaper of Habits (BG-10).
    @MainActor static var habitiHabitCard: Color {
        let appearance = AppEnvironment.shared.appearance
        guard appearance.showsWallpaper else { return habitiCard }
        let opacity = appearance.habitCardOpacity
        let dark = FrostPlan.darkCardColor.uiColor.withAlphaComponent(opacity.dark)
        let light = UIColor.white.withAlphaComponent(opacity.light)
        return Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    /// Secondary text that sits straight on the background of Habits (BG-10).
    @MainActor static var habitiOnWallpaper: Color {
        AppEnvironment.shared.appearance.showsWallpaper ? .primary.opacity(ClearFrost.textOpacity) : .secondary
    }

    /// Secondary text that sits straight on the background. Over the wallpaper it is stronger than
    /// iOS's grey, so it stays readable (spec 4.18).
    @MainActor static var habitiSecondary: Color {
        AppEnvironment.shared.appearance.showsWallpaper ? .primary.opacity(FrostPlan.secondaryOpacity) : .secondary
    }
}

/// How much the wallpaper is frosted behind a screen (BG-09).
enum FrostDepth: Hashable {
    /// Habits: like the panel of an open app folder.
    case habits
    /// The streak milestone and the perfect day: about as much as the Log sheet (BG-12).
    case celebration
    /// Statistics and the Settings list.
    case main
    /// The pages opened from those, Habit detail, and every sheet.
    case page
}

/// Which page, if any, lies over the first page of a main screen. The wallpaper behind the screen has the
/// frosting of a page while one is there.
@MainActor
@Observable
final class OpenPage {
    private(set) var isOpen = false
    @ObservationIgnored private weak var owner: AnyObject?

    func arrived(_ page: AnyObject) {
        owner = page
        isOpen = true
    }

    /// Only the page that is there can take itself away: a page that is thrown away late changes nothing.
    func left(_ page: AnyObject) {
        guard owner === page || owner == nil else { return }
        owner = nil
        isOpen = false
    }

    func showsFirstPage() {
        owner = nil
        isOpen = false
    }
}

extension EnvironmentValues {
    /// Whether the wallpaper of a main screen is behind this view (BG-08). True for the three main screens
    /// and the pages opened from them. Sheets and popovers have none behind them, so they turn it off and
    /// draw their own.
    @Entry var isOverWallpaper = false
    /// The open page of the main screen that this view belongs to.
    @Entry var openPage: OpenPage?
    /// Light or Dark mode as it really is, inside a screen whose text is white over a dark wallpaper
    /// (BG-10). Nil elsewhere.
    @Entry var cardScheme: ColorScheme?
}

/// The wallpaper with the frosting of one level, as large as the window.
struct WallpaperPicture: View {
    let level: FrostDepth
    /// The size of the window, where the view knows it before `Appearance` does.
    var window: CGSize?

    @Environment(Appearance.self) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let size = window ?? appearance.windowSize
        if let image = appearance.wallpaper(level, dark: colorScheme == .dark) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        }
    }
}

/// The frosted wallpaper of a sheet. It stays still on the screen while the sheet moves.
private struct FrostedWallpaper: View {
    let level: FrostDepth

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                WallpaperPicture(level: level)
                    .visualEffect { content, proxy in
                        let origin = proxy.frame(in: .global).origin
                        return content.offset(x: -origin.x, y: -origin.y)
                    }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// The wallpaper of a page opened from a list, shown only while the page slides in or out (BG-08).
///
/// The first page of a main screen is clear, with the wallpaper of the screen behind it. A page that slides
/// over it can't be clear while it moves, or the first page would show through. So it carries a copy of the
/// wallpaper until it has arrived. Then the wallpaper of the screen takes the frosting of the page
/// (BG-09), which matches the copy exactly, and the copy is taken away.
private struct SlidingPageWallpaper: UIViewControllerRepresentable {
    let image: UIImage?
    let windowSize: CGSize
    let openPage: OpenPage?

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.picture.image = image
        controller.openPage = openPage
        controller.windowSize = windowSize
        controller.place()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restoreBackgrounds()
        controller.openPage?.left(controller)
    }

    final class Controller: UIViewController {
        let picture = UIImageView()
        var openPage: OpenPage?
        var windowSize: CGSize = .zero
        /// The backgrounds that iOS gave the navigation stack, to put back when the wallpaper is switched off.
        private var cleared: [(view: UIView, colour: UIColor)] = []
        /// Whether the page has arrived and isn't leaving.
        private var isInPlace = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
            view.clipsToBounds = true
            picture.contentMode = .scaleAspectFill
            picture.clipsToBounds = true
            view.addSubview(picture)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            clearBackgrounds()
            place()
            if isFirstPage { showCopy(false) }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            clearBackgrounds()
            place()
            showCopy(!isFirstPage)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            clearBackgrounds()
            isInPlace = true
            guard navigationController != nil, !isFirstPage else {
                showCopy(false)
                if navigationController != nil { openPage?.showsFirstPage() }
                return
            }
            openPage?.arrived(self)
            // The copy goes once the wallpaper behind it has changed, so that nothing flashes.
            DispatchQueue.main.async { [weak self] in
                guard let self, isInPlace else { return }
                showCopy(false)
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            isInPlace = false
            showCopy(!isFirstPage)
            DispatchQueue.main.async { [weak self] in
                guard let self, !isInPlace else { return }
                openPage?.left(self)
            }
        }

        /// The first page of a stack never slides over another one, so it is always clear.
        private var isFirstPage: Bool {
            guard let first = navigationController?.viewControllers.first else { return false }
            var controller: UIViewController? = self
            while let current = controller {
                if current === first { return true }
                controller = current.parent
            }
            return false
        }

        private func showCopy(_ shown: Bool) {
            picture.isHidden = !shown
        }

        /// Lines the copy up with the still wallpaper, as seen once the page has arrived.
        func place() {
            // On iPad a page can start part of the way across the window. A screen that is off to the side is
            // a whole window width away, which is left out.
            let stack = navigationController?.view.convert(CGPoint.zero, to: nil) ?? .zero
            let width = max(windowSize.width, 1)
            let across = stack.x - (stack.x / width).rounded(.down) * width
            picture.frame = CGRect(origin: CGPoint(x: -across, y: -stack.y), size: windowSize)
        }

        /// UIKit gives a navigation stack and its pages an opaque background, which is white in Light mode.
        private func clearBackgrounds() {
            guard let stack = navigationController?.view else { return }
            var current: UIView? = view.superview
            while let ancestor = current {
                if let colour = ancestor.backgroundColor, colour.cgColor.alpha > 0 {
                    if !cleared.contains(where: { $0.view === ancestor }) { cleared.append((ancestor, colour)) }
                    ancestor.backgroundColor = .clear
                }
                if ancestor === stack { break }
                current = ancestor.superview
            }
        }

        func restoreBackgrounds() {
            for (view, colour) in cleared { view.backgroundColor = colour }
            cleared = []
        }
    }
}

private struct HabitiBackground: ViewModifier {
    let level: FrostDepth
    let grouped: Bool
    @Environment(Appearance.self) private var appearance
    @Environment(\.isOverWallpaper) private var isOverWallpaper
    @Environment(\.openPage) private var openPage
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(appearance.showsWallpaper ? .hidden : .automatic)
            .background {
                if appearance.showsWallpaper {
                    if isOverWallpaper {
                        SlidingPageWallpaper(
                            image: appearance.wallpaper(level, dark: colorScheme == .dark), windowSize: appearance.windowSize, openPage: openPage
                        )
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    } else {
                        FrostedWallpaper(level: level).ignoresSafeArea()
                    }
                } else if grouped {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                }
            }
            .containerBackground(for: .navigation) {
                if appearance.showsWallpaper && isOverWallpaper {
                    Color.clear
                } else {
                    Color(grouped ? .systemGroupedBackground : .systemBackground)
                }
            }
    }
}

/// Gives everything that sits straight on the wallpaper of Habits the colours that suit it: white over a
/// dark wallpaper, also in Light mode (BG-10). Cards and sheets inside go back with `onCard()`.
private struct TextOnWallpaper: ViewModifier {
    @Environment(Appearance.self) private var appearance
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .environment(\.cardScheme, colorScheme)
            .environment(\.colorScheme, appearance.usesWhiteText(colorScheme) ? .dark : .light)
    }
}

private struct OnCard: ViewModifier {
    @Environment(\.cardScheme) private var cardScheme
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.environment(\.colorScheme, cardScheme ?? colorScheme)
    }
}

/// The soft shade behind text on the wallpaper (BG-10).
private struct WallpaperShade: ViewModifier {
    @Environment(Appearance.self) private var appearance
    @Environment(\.cardScheme) private var cardScheme
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let strength = appearance.textShade(cardScheme ?? colorScheme)
        let shade = colorScheme == .dark ? Color.black : .white
        content
            .shadow(color: shade.opacity(strength), radius: 1.5)
            .shadow(color: shade.opacity(strength), radius: 5)
    }
}

extension View {
    /// Draws the frosted wallpaper behind a screen when it is switched on (spec 4.18). On the main screens
    /// it leaves the first page clear instead, because the wallpaper of the screen is behind it (BG-08).
    ///
    /// - Parameters:
    ///   - level: How much the wallpaper is frosted (BG-09).
    ///   - grouped: Uses iOS's grey grouped background when there is no wallpaper, so that white cards
    ///     stand out.
    func habitiBackground(_ level: FrostDepth, grouped: Bool = false) -> some View {
        modifier(HabitiBackground(level: level, grouped: grouped))
    }

    func textOnWallpaper() -> some View { modifier(TextOnWallpaper()) }

    /// Back to the colours of Light or Dark mode, for a card, sheet or popover inside `textOnWallpaper()`.
    func onCard() -> some View { modifier(OnCard()) }

    func wallpaperShade() -> some View { modifier(WallpaperShade()) }
}

/// A grouped form or list whose rows become frosted cards over the wallpaper. Used for every Settings
/// page and sheet.
struct HabitiForm<Content: View>: View {
    /// How much the wallpaper behind it is frosted. A main screen isn't a page (BG-09).
    var level: FrostDepth = .page
    @Environment(Appearance.self) private var appearance
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            Group { content }
                .listRowBackground(appearance.showsWallpaper ? Color.habitiCard : nil)
        }
        .habitiBackground(level, grouped: true)
    }
}
