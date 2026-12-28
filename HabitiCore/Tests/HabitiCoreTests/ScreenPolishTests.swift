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

@Suite("A steady start after the finger lifts (NAV-15, M4-86, M4-87)")
struct GlideStartTests {
    @Test("After a slow pull the speed builds up gently")
    func gentle() {
        // As in Luke's recording: a quarter of the way pulled, at one screen width a second.
        let glide = Glide(from: 0.25, to: 1, velocity: 1, isPulled: true)
        let frame = 1.0 / 60
        let steps = (0..<40).map { glide.value(at: Double($0 + 1) * frame) - glide.value(at: Double($0) * frame) }
        #expect(steps[0] < 0.025, "The first picture moves on by about as much as the finger did")
        #expect(steps.max()! / frame < 4)
        // Before, the first picture alone was 0.026 faster than the finger.
        for (a, b) in zip([frame] + steps, steps) { #expect(b - a < 0.015) }
        #expect(glide.value(at: 0.5) > 0.985)
    }

    @Test("A flick arrives at least as soon as a tap")
    func flick() {
        #expect(1 - Glide(from: 0.2, to: 1, velocity: 5, isPulled: true).value(at: 0.35) < 0.01)
    }

    @Test("The movement starts with the first picture, however late that is, and never skips far ahead")
    func clock() {
        let frame = 1.0 / 120
        var clock = GlideClock()
        let times = [1_000.06, 1_000.06 + frame, 1_000.2].map { clock.advance(to: $0, interval: frame) / frame }
        for (time, expected) in zip(times, [1.0, 2, 4]) { #expect(abs(time - expected) < 1e-4) }
    }
}

@Suite("Ticks while scrolling (HAP-06, M4-88)")
struct ScrollTickerTests {
    /// The ticks of a list that moves at one speed, seen 120 times a second.
    private func ticks(speed: Double, seconds: Double, pace: ScrollTicker.Pace = .open) -> Int {
        var ticker = ScrollTicker()
        return (0...Int(seconds * 120)).filter { ticker.move(to: 5_000 - speed * Double($0) / 120, at: Double($0) / 120, pace: pace) }.count
    }

    @Test("Over closed days the ticks are more than twice as fast, at every speed", arguments: [100.0, 300, 600, 1_200, 5_000])
    func closedDays(speed: Double) {
        let open = ticks(speed: speed, seconds: 4), closed = ticks(speed: speed, seconds: 4, pace: .closedDays)
        #expect(Double(closed) >= 1.9 * Double(open), "\(closed) and \(open)")
        #expect(closed <= 4 * 25 + 1)
    }

    @Test("Over closed days, too, the ticks follow the speed")
    func closedDaysFollowTheSpeed() {
        let counts = [100.0, 200, 400].map { ticks(speed: $0, seconds: 4, pace: .closedDays) }
        #expect((13...15).contains(counts[0]) && (27...29).contains(counts[1]) && (55...58).contains(counts[2]), "\(counts)")
    }

    @Test("From closed days into an open one, the ticks slow down at once")
    func changesPace() {
        var ticker = ScrollTicker()
        let ticks = (0...500).filter { ticker.move(to: Double($0), at: Double($0) / 100, pace: $0 < 140 ? .closedDays : .open) }
        #expect(ticks == [28, 56, 84, 112, 184, 256, 328, 400, 472])
    }

    @Test("One tick for every 72 points, in both directions")
    func distance() {
        #expect((5...6).contains(ticks(speed: 200, seconds: 2)))
        #expect((5...6).contains(ticks(speed: -200, seconds: 2)))
        #expect(ticks(speed: 10, seconds: 2) == 0)
    }

    @Test("A fast flick stays a ticking and doesn't become a buzz")
    func fast() { #expect((8...13).contains(ticks(speed: 6_000, seconds: 1))) }

    @Test("A finger that trembles gives one tick at most")
    func trembling() {
        var ticker = ScrollTicker()
        _ = ticker.move(to: 0, at: 0)
        let ticks = (1...50).filter { ticker.move(to: $0.isMultiple(of: 2) ? 71 : 73, at: Double($0)) }
        #expect(ticks.count == 1)
    }

    @Test("A new touch counts from where the list is")
    func newTouch() {
        var ticker = ScrollTicker()
        _ = ticker.move(to: 0, at: 0)
        ticker.begin()
        let ticks = [ticker.move(to: 500, at: 1), ticker.move(to: 573, at: 2)]
        #expect(ticks == [false, true])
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

    @Test("Text stays readable on the top bar, with the tint of a completed habit", arguments: FrostLevel.allCases)
    func topBar(level: FrostLevel) throws {
        for (a, b) in [(Self.night, Self.sea), (Self.snow, Self.sea), (Self.night, Self.snow), (Self.grey, Self.grey), (.black, .white)] {
            let pixels = image(a, b)
            let plan = FrostPlan(pixels: pixels, width: 64, level: level)
            guard let accent = AccentMatcher.accent(pixels: pixels, frost: plan) else { continue }
            let light = accent.light.over(plan.lightCard, opacity: FrostPlan.doneTint)
            #expect(RGBColor.black.contrast(with: light) >= 4.5)
            #expect(accent.light.readable(on: light, besides: .black).contrast(with: light) >= 4.45)
            let dark = accent.dark.over(plan.darkCard, opacity: FrostPlan.doneTint)
            #expect(RGBColor.white.contrast(with: dark) >= 4.5)
            #expect(accent.dark.readable(on: dark, besides: .white).contrast(with: dark) >= 4.45)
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

    @Test("The blur behind the celebrations is between Habits and Statistics", arguments: FrostLevel.allCases)
    func middle(level: FrostLevel) {
        #expect(level.clearBlurShare < level.middleBlurShare && level.middleBlurShare < level.blurShare)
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
