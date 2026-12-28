import Testing
@testable import HabitiCore

/// Habit names in reminders (NTF-06).
struct NameInSentenceTests {
    private let words: Set<String> = ["brush", "drink", "read", "french", "don't", "t", "tv", "i'm", "a", "élan"]

    @Test(arguments: [
        ("Brush teeth", "brush teeth"),
        ("Read", "read"),
        ("Drink Water", "drink Water"),
        ("Don't smoke", "don't smoke"),
        ("A walk", "a walk"),
        ("T-shirts", "t-shirts"),
        ("Élan", "élan"),
        // Not in the dictionary.
        ("Duolingo", "Duolingo"),
        ("Duolingo lesson", "Duolingo lesson"),
        // Another capital or a digit in the first word.
        ("TV off", "TV off"),
        ("YouTube", "YouTube"),
        ("B12", "B12"),
        ("I'm grateful", "I'm grateful"),
        ("I journal", "I journal"),
        // Nothing to change.
        ("read", "read"),
        ("10 push-ups", "10 push-ups"),
        ("🧘 Meditate", "🧘 Meditate"),
        ("", ""),
    ])
    func names(name: String, expected: String) {
        #expect(NameInSentence.text(name) { words.contains($0) } == expected)
    }
}
