import Foundation

/// Writes the two export files (spec 9.5). Fields with commas, quotes or line breaks are quoted, and
/// the text starts with a byte-order mark, so Excel on Windows shows accents and emoji correctly.
public enum CSVExport {
    public static func text(header: [String], rows: [[String]]) -> String {
        "\u{FEFF}" + ([header] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func field(_ text: String) -> String {
        // Line breaks are checked by scalar, because Swift counts "\r\n" as one character.
        guard text.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
