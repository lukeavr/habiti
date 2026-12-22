import SwiftUI

/// A habit's icon: an SF Symbol or an emoji (G9), stored as "sf:book.fill" or "emoji:📚".
enum HabitIcon: Equatable {
    case symbol(String)
    case emoji(String)

    static let defaultIcon = "sf:circle"

    init(_ stored: String) {
        if stored.hasPrefix("emoji:") {
            self = .emoji(String(stored.dropFirst(6)))
        } else if stored.hasPrefix("sf:") {
            self = .symbol(String(stored.dropFirst(3)))
        } else {
            self = .symbol("circle")
        }
    }

    var stored: String {
        switch self {
        case .symbol(let name): return "sf:" + name
        case .emoji(let emoji): return "emoji:" + emoji
        }
    }

    /// A symbol suggested from the habit's name, or a circle (spec 4.10).
    static func suggestion(for name: String) -> String {
        let lower = name.lowercased()
        for (words, symbol) in keywords where words.contains(where: { lower.contains($0) }) {
            return "sf:" + symbol
        }
        return defaultIcon
    }

    private static let keywords: [([String], String)] = [
        (["water", "drink", "hydrat"], "drop.fill"),
        (["read", "book", "page"], "book.fill"),
        (["meditat", "mindful", "breath"], "figure.mind.and.body"),
        (["walk", "step"], "figure.walk"),
        (["run", "jog"], "figure.run"),
        (["stretch", "yoga"], "figure.flexibility"),
        (["sleep", "bed"], "bed.double.fill"),
        (["gym", "lift", "weights", "workout", "training"], "dumbbell.fill"),
        (["swim"], "figure.pool.swim"),
        (["cycl", "bike"], "bicycle"),
        (["vitamin", "pill", "medic", "tablet"], "pills.fill"),
        (["teeth", "floss", "brush"], "mouth.fill"),
        (["shave", "shaving", "beard"], "mustache.fill"),
        (["journal", "write", "diary"], "pencil.and.scribble"),
        (["study", "learn", "lesson"], "graduationcap.fill"),
        (["language", "duolingo", "spanish", "french", "german"], "character.bubble.fill"),
        (["piano", "guitar", "music", "practi"], "music.note"),
        (["plant", "garden"], "leaf.fill"),
        (["cook", "meal"], "fork.knife"),
        (["fruit", "veg", "apple"], "carrot.fill"),
        (["coffee"], "cup.and.saucer.fill"),
        (["call", "phone", "mum", "mom", "dad"], "phone.fill"),
        (["clean", "tidy"], "sparkles"),
        (["money", "save", "budget"], "sterlingsign.circle.fill"),
        (["screen", "phone-free"], "iphone.slash"),
        (["sun", "outside"], "sun.max.fill"),
        (["pray"], "hands.and.sparkles.fill"),
        (["dog"], "dog.fill"),
        (["cat"], "cat.fill"),
    ]
}

/// The curated SF Symbols in the icon picker (spec 4.10), with words to search by.
enum SymbolCatalogue {
    struct Entry: Identifiable, Hashable {
        let name: String
        let words: String
        var id: String { name }
    }

    static let entries: [Entry] = [
        ("drop.fill", "water drink hydrate"), ("cup.and.saucer.fill", "coffee tea cup"),
        ("mug.fill", "mug tea coffee"), ("waterbottle.fill", "bottle water"),
        ("wineglass.fill", "wine alcohol"), ("fork.knife", "eat meal food cook"),
        ("carrot.fill", "vegetable carrot food"), ("leaf.fill", "leaf plant green vegan"),
        ("fish.fill", "fish food"), ("birthday.cake.fill", "cake sugar treat"),
        ("takeoutbag.and.cup.and.straw.fill", "takeaway fast food"), ("pills.fill", "pills vitamins medicine"),
        ("cross.case.fill", "medicine health first aid"), ("heart.fill", "heart health love"),
        ("bolt.heart.fill", "heart cardio"), ("lungs.fill", "lungs breathe"),
        ("brain.head.profile", "brain mind think"), ("mouth.fill", "teeth floss brush"),
        ("eye.fill", "eyes"), ("ear.fill", "ear listen"),
        ("hand.raised.fill", "hand stop"), ("hands.clap.fill", "clap"),
        ("hands.and.sparkles.fill", "pray gratitude"), ("figure.walk", "walk steps"),
        ("figure.run", "run jog"), ("figure.hiking", "hike"),
        ("figure.mind.and.body", "meditate yoga mind"), ("figure.flexibility", "stretch flexibility"),
        ("figure.yoga", "yoga"), ("figure.pool.swim", "swim"),
        ("figure.outdoor.cycle", "cycle bike"), ("bicycle", "bike cycle"),
        ("figure.strengthtraining.traditional", "weights gym strength"), ("dumbbell.fill", "gym weights"),
        ("figure.core.training", "core abs"), ("figure.dance", "dance"),
        ("figure.climbing", "climb"), ("figure.skiing.downhill", "ski"),
        ("figure.tennis", "tennis"), ("figure.golf", "golf"),
        ("soccerball", "football soccer"), ("basketball.fill", "basketball"),
        ("tennisball.fill", "tennis ball"), ("figure.cooldown", "cool down"),
        ("bed.double.fill", "sleep bed"), ("moon.fill", "night sleep moon"),
        ("moon.zzz.fill", "sleep nap"), ("sun.max.fill", "sun morning outside"),
        ("sunrise.fill", "sunrise morning early"), ("sunset.fill", "sunset evening"),
        ("alarm.fill", "alarm wake"), ("clock.fill", "time clock"),
        ("timer", "timer"), ("hourglass", "hourglass wait"),
        ("book.fill", "read book"), ("books.vertical.fill", "books library"),
        ("book.closed.fill", "book"), ("newspaper.fill", "news paper"),
        ("magazine.fill", "magazine"), ("graduationcap.fill", "study learn school"),
        ("pencil", "write pencil"), ("pencil.and.scribble", "journal write"),
        ("square.and.pencil", "notes write"), ("doc.text.fill", "document"),
        ("character.bubble.fill", "language speak"), ("globe", "world language travel"),
        ("lightbulb.fill", "idea think"), ("puzzlepiece.fill", "puzzle"),
        ("gamecontroller.fill", "games"), ("music.note", "music"),
        ("pianokeys", "piano"), ("guitars.fill", "guitar"),
        ("headphones", "listen podcast"), ("mic.fill", "sing record"),
        ("paintbrush.fill", "paint art"), ("paintpalette.fill", "art paint"),
        ("camera.fill", "photo camera"), ("theatermasks.fill", "theatre drama"),
        ("film.fill", "film movie"), ("tv.fill", "tv watch"),
        ("iphone", "phone"), ("iphone.slash", "phone screen time off"),
        ("laptopcomputer", "laptop computer work"), ("keyboard.fill", "type code"),
        ("chevron.left.forwardslash.chevron.right", "code programming"), ("envelope.fill", "email mail"),
        ("phone.fill", "call phone"), ("message.fill", "message text"),
        ("person.fill", "person self"), ("person.2.fill", "friends people"),
        ("figure.2.and.child.holdinghands", "family"), ("heart.text.square.fill", "health"),
        ("house.fill", "home house"), ("sparkles", "clean tidy"),
        ("washer.fill", "laundry wash"), ("trash.fill", "rubbish bin"),
        ("bubbles.and.sparkles.fill", "clean wash"), ("shower.fill", "shower"),
        ("bathtub.fill", "bath"), ("comb.fill", "hair comb"),
        ("mustache.fill", "shave beard"),
        ("tshirt.fill", "clothes"), ("bag.fill", "shopping"),
        ("cart.fill", "groceries shop"), ("creditcard.fill", "money card"),
        ("sterlingsign.circle.fill", "money pound save"), ("dollarsign.circle.fill", "money dollar save"),
        ("eurosign.circle.fill", "money euro save"), ("banknote.fill", "money cash"),
        ("chart.line.uptrend.xyaxis", "invest grow"), ("briefcase.fill", "work job"),
        ("calendar", "calendar plan"), ("checklist", "todo list plan"),
        ("list.bullet", "list"), ("target", "goal target"),
        ("flag.fill", "goal flag"), ("star.fill", "star favourite"),
        ("trophy.fill", "win trophy"), ("medal.fill", "medal"),
        ("crown.fill", "crown"), ("flame.fill", "fire streak"),
        ("bolt.fill", "energy"), ("leaf.circle.fill", "nature"),
        ("tree.fill", "tree nature"), ("mountain.2.fill", "mountain outdoors"),
        ("drop.circle.fill", "water"), ("snowflake", "cold shower"),
        ("thermometer.medium", "temperature"), ("cloud.rain.fill", "rain"),
        ("pawprint.fill", "pet"), ("dog.fill", "dog walk"),
        ("cat.fill", "cat"), ("bird.fill", "bird"),
        ("car.fill", "car drive"), ("bus.fill", "bus"),
        ("tram.fill", "train"), ("airplane", "travel fly"),
        ("smoke.fill", "smoke quit"), ("nosign", "quit stop no"),
        ("hand.thumbsup.fill", "good"), ("face.smiling", "smile happy"),
        ("gift.fill", "gift"), ("wrench.and.screwdriver.fill", "fix tools"),
        ("hammer.fill", "build"), ("scissors", "cut craft"),
        ("bandage.fill", "care"), ("stethoscope", "doctor"),
        ("scalemass.fill", "weigh weight"), ("figure.stand", "posture stand"),
        ("figure.seated.side", "sit"), ("circle", "circle default"),
        ("checkmark.circle.fill", "done check"), ("repeat", "repeat"),
    ].map { Entry(name: $0.0, words: $0.1) }
}

/// The colour for a habit's rings, fills and heat maps (spec 2.4).
///
/// Habits have no colour of their own in version 1, so this returns the app accent. Adding
/// per-habit colours later means changing only this helper (FD1).
enum HabitTint {
    @MainActor static func color(for habit: Habit?) -> Color {
        .habitiAccent
    }
}

/// Draws a habit's icon.
struct HabitIconView: View {
    let icon: String
    var size: CGFloat = 22

    var body: some View {
        switch HabitIcon(icon) {
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.habitiAccent)
                .frame(width: size * 1.5, height: size * 1.5)
                .accessibilityHidden(true)
        case .emoji(let emoji):
            Text(emoji)
                .font(.system(size: size))
                .frame(width: size * 1.5, height: size * 1.5)
                .accessibilityHidden(true)
        }
    }
}
