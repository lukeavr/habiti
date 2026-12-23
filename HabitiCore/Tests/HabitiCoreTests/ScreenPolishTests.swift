import Foundation
import Testing
@testable import HabitiCore

@Suite("Screens pulled over Habits (NAV-13, NAV-15)")
struct GlideTests {
    private func arrival(_ glide: Glide) -> Double {
        var time = 0.0
        while !glide.isDone(at: time), time < 5 { time += 1.0 / 120 }
        return time
    }

    @Test("It starts where the finger left it, at the finger's speed", arguments: [-6.0, -1, 0, 1, 6])
    func startsAtTheFingersSpeed(velocity: Double) {
        let glide = Glide(from: 0.4, to: 1, velocity: velocity)
        #expect(abs(glide.value(at: 0) - 0.4) < 1e-9)
        let speed = (glide.value(at: 0.00001) - glide.value(at: 0)) / 0.00001
        #expect(abs(speed - velocity) < 0.01)
    }

    @Test("It never goes past its place", arguments: [0.0, 1, 5, 20, 60])
    func neverPasses(velocity: Double) {
        let glide = Glide(from: 0.3, to: 1, velocity: velocity)
        for step in 0..<240 { #expect(glide.value(at: Double(step) / 120) <= 1 + 1e-9) }
    }

    @Test("A flick arrives sooner than a slow swipe, and a tap takes about 0.35 seconds")
    func flicksAreFaster() {
        #expect(arrival(Glide(from: 0.3, to: 1, velocity: 25)) < arrival(Glide(from: 0.3, to: 1, velocity: 1)))
        #expect(Glide(from: 0, to: 1).value(at: 0.36) > 0.99)
        #expect(Glide(from: 0, to: 1).value(at: 0.2) < 0.95)
    }

    @Test("It settles from anywhere, also when it is already there")
    func settles() {
        #expect(arrival(Glide(from: 1, to: 1)) == 0)
        for velocity in [-30.0, 0, 30] { #expect(arrival(Glide(from: 0.5, to: 0, velocity: velocity)) < 1) }
    }

    @Test("A pull to the right brings Statistics, and one to the left brings Settings")
    func pulls() {
        #expect(ScreenCover.pulled(from: 0, by: 0.3, rest: 0).cover == ScreenCover(statistics: 0.3, settings: 0))
        #expect(ScreenCover.pulled(from: 0, by: -0.3, rest: 0).cover == ScreenCover(statistics: 0, settings: 0.3))
        // One swipe goes no further than the next screen.
        #expect(ScreenCover.pulled(from: 1, by: -1.5, rest: 1).cover == ScreenCover(statistics: 0, settings: 0))
        #expect(ScreenCover.pulled(from: 1, by: -1.5, rest: 1).past == 0)
    }

    @Test("Past the last screen, the screen stays and only the rest is reported (SP12)")
    func pullsPast() {
        let left = ScreenCover.pulled(from: 1, by: 0.2, rest: 1)
        #expect(left.cover.statistics == 1 && abs(left.past - 0.2) < 1e-9)
        let right = ScreenCover.pulled(from: -1, by: -0.2, rest: -1)
        #expect(right.cover.settings == 1 && abs(right.past + 0.2) < 1e-9)
    }
}

@Suite("The clear frosting on Habits (BG-09, BG-10, M4-72)")
struct ClearFrostTests {
    /// Half one colour and half another, in bands.
    private func image(_ first: RGBColor, _ second: RGBColor) -> [RGBColor] {
        (0..<4_096).map { ($0 / 64) % 16 < 8 ? first : second }
    }

    private static let grey = RGBColor(red: 0.45, green: 0.5, blue: 0.52)
    private static let night = RGBColor(red: 0.1, green: 0.16, blue: 0.22)
    private static let sea = RGBColor(red: 0.63, green: 0.7, blue: 0.72)
    private static let snow = RGBColor(red: 0.93, green: 0.95, blue: 0.97)

    @Test("A dark wallpaper gets white text in Light mode, and a light one black")
    func textColour() throws {
        #expect(try #require(FrostPlan(pixels: image(Self.night, Self.sea), width: 64, level: .standard).clear).whiteText)
        #expect(try !#require(FrostPlan(pixels: image(Self.snow, Self.sea), width: 64, level: .standard).clear).whiteText)
    }

    @Test("An accent beside white text is never darker than the wallpaper, and beside black text never lighter")
    func accentBesideText() {
        let orange = RGBColor(red: 0.95, green: 0.62, blue: 0.42), brown = RGBColor(red: 0.6, green: 0.3, blue: 0.1)
        for background in [orange, Self.night, Self.grey, Self.snow] {
            for accent in [orange, brown, Self.sea] {
                let light = accent.readable(on: background, besides: .white), dark = accent.readable(on: background, besides: .black)
                #expect(light == .white || light.luminance > background.luminance && light.contrast(with: background) >= 4.5)
                #expect(dark == .black || dark.luminance < background.luminance && dark.contrast(with: background) >= 4.5)
            }
        }
    }

    @Test("Text reaches 4.5 to 1 with its shade, on every part", arguments: FrostLevel.allCases)
    func readable(level: FrostLevel) throws {
        for (a, b) in [(Self.night, Self.sea), (Self.snow, Self.sea), (Self.night, Self.snow), (Self.grey, Self.grey), (.black, .white)] {
            let clear = try #require(FrostPlan(pixels: image(a, b), width: 64, level: level).clear)
            for part in [a, b] {
                let text: RGBColor = clear.whiteText ? .white : .black, shade: RGBColor = clear.whiteText ? .black : .white
                let light = shade.over(.white.over(part, opacity: clear.lightTint), opacity: clear.lightShade)
                #expect(text.over(light, opacity: ClearFrost.textOpacity).contrast(with: light) >= 4.45)
                let dark = RGBColor.black.over(.black.over(part, opacity: clear.darkTint), opacity: clear.darkShade)
                #expect(RGBColor.white.over(dark, opacity: ClearFrost.textOpacity).contrast(with: dark) >= 4.45)
            }
        }
    }

    @Test("The matched accent also stands out on the cards on Habits")
    func accent() throws {
        let orange = RGBColor(red: 0.95, green: 0.55, blue: 0.2)
        for other in [Self.night, Self.snow] {
            let pixels = image(orange, other)
            let plan = FrostPlan(pixels: pixels, width: 64, level: .standard)
            let clear = try #require(plan.clear), accent = try #require(AccentMatcher.accent(pixels: pixels, frost: plan))
            for part in [orange, other] {
                let light = RGBColor.white.over(.white.over(part, opacity: clear.lightTint), opacity: clear.lightCardOpacity)
                #expect(accent.light.contrast(with: light) >= AccentMatcher.minimumContrast - 0.1)
                let dark = FrostPlan.darkCardColor.over(.black.over(part, opacity: clear.darkTint), opacity: clear.darkCardOpacity)
                #expect(accent.dark.contrast(with: dark) >= AccentMatcher.minimumContrast - 0.1)
            }
        }
    }

    @Test("Habits always has the lightest frosting")
    func order() throws {
        for level in FrostLevel.allCases {
            let plan = FrostPlan(pixels: image(Self.night, Self.sea), width: 64, level: level)
            let clear = try #require(plan.clear)
            #expect(clear.lightTint < plan.lightTint && clear.darkTint <= plan.darkTint)
            #expect(level.clearBlurShare < level.blurShare)
        }
    }

    @Test("Details that were saved before the clear frosting existed can still be read")
    func readsOldDetails() throws {
        let plan = FrostPlan(pixels: image(Self.night, Self.sea), width: 64, level: .standard)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any])
        json["clear"] = nil
        let old = try JSONDecoder().decode(FrostPlan.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.clear == nil && old.lightTint == plan.lightTint)
    }
}
