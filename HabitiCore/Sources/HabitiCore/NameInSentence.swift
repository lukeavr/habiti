import Foundation

/// A habit name in the middle of a sentence, for reminders (NTF-06): "Time to brush teeth."
public enum NameInSentence {
    /// Makes the first letter lowercase, but not of a name such as "Duolingo".
    ///
    /// - A first word with another capital or a digit stays as it is: "HIIT", "YouTube", "TV".
    /// - So does a first word that isn't an ordinary word in lowercase: "Duolingo", "Spanish".
    ///
    /// A name that is also an ordinary word, such as "Calm", can't be told apart and gets a lowercase letter.
    ///
    /// - Parameter isWord: Whether a lowercase word is in the dictionary.
    public static func text(_ name: String, isWord: (String) -> Bool) -> String {
        guard let first = name.first, first.isUppercase else { return name }
        // "T-shirts" and "Anki/French" are judged by their first part, and "Don't" as a whole.
        let word = name.prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" }
        guard !word.dropFirst().contains(where: { $0.isUppercase || $0.isNumber }) else { return name }
        // "I" and "I'm".
        guard word.prefix(while: \.isLetter) != "I" else { return name }
        guard isWord(word.lowercased()) else { return name }
        return first.lowercased() + name.dropFirst()
    }
}
