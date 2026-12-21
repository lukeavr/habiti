import Foundation

/// One readable row of a Habitify export: one habit on one day (spec 4.19.1).
public struct HabitifyRow: Sendable, Hashable {
    public var day: LocalDay
    public var amount: Double
    public var status: ImportedStatus

    public init(day: LocalDay, amount: Double, status: ImportedStatus) {
        self.day = day
        self.amount = amount
        self.status = status
    }
}

/// One habit in a Habitify export, with its rows in date order.
public struct HabitifyHabit: Sendable, Hashable, Identifiable {
    /// Habitify's Habit ID, the key that matches a habit when a newer export is imported (IMP-25).
    public var id: String
    /// The name on the most recent row (IMP-10).
    public var name: String
    /// The unit as Habitify writes it, such as "min" or "rep".
    public var unit: String
    public var rows: [HabitifyRow]

    public init(id: String, name: String, unit: String, rows: [HabitifyRow]) {
        self.id = id
        self.name = name
        self.unit = unit
        self.rows = rows
    }

    public var firstDay: LocalDay { rows[0].day }
    public var lastDay: LocalDay { rows[rows.count - 1].day }
}

/// A Habitify CSV export, read but not yet imported (spec 4.19.2).
public struct HabitifyFile: Sendable, Hashable {
    /// The habits in the order they first appear in the file.
    public var habits: [HabitifyHabit]
    /// Rows that couldn't be read (IMP-02, IMP-08).
    public var unreadableRows: Int
    /// Rows replaced by a later row for the same habit and day (IMP-09).
    public var duplicateRows: Int

    public var dayCount: Int { habits.reduce(0) { $0 + $1.rows.count } }
    public var firstDay: LocalDay? { habits.map(\.firstDay).min() }
    public var lastDay: LocalDay? { habits.map(\.lastDay).max() }

    public enum ReadError: Error, Equatable {
        /// The expected columns are missing (IMP-02).
        case notHabitify
    }

    private static let columns = ["habit", "date", "total log", "unit", "status", "habit id"]
    private static let separators: [UInt8] = [UInt8(ascii: ";"), UInt8(ascii: ","), UInt8(ascii: "\t")]

    /// Reads an export. Columns are found by name in any order, and the separator is whichever of
    /// semicolon, comma or tab splits the header into every expected column (IMP-07).
    public static func read(_ data: Data, today: LocalDay) throws -> HabitifyFile {
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }

        for separator in separators {
            var reader = CSVReader(bytes: bytes, separator: separator)
            guard let header = reader.next() else { continue }
            let names = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            let positions = columns.compactMap { names.firstIndex(of: $0) }
            guard positions.count == columns.count else { continue }
            return read(&reader, positions: positions, decimalComma: separator == UInt8(ascii: ";"), today: today)
        }
        throw ReadError.notHabitify
    }

    private struct Building {
        var name: String
        var nameDay: LocalDay
        var unit: String
        var rows: [LocalDay: HabitifyRow]
    }

    private static func read(_ reader: inout CSVReader, positions: [Int], decimalComma: Bool, today: LocalDay) -> HabitifyFile {
        var order: [String] = []
        var building: [String: Building] = [:]
        var unreadable = 0
        var duplicates = 0
        let needed = (positions.max() ?? 0) + 1

        while let fields = reader.next() {
            // A blank line, such as at the end of the file, isn't a row.
            if fields.count == 1 && fields[0].allSatisfy(\.isWhitespace) { continue }
            guard fields.count >= needed else {
                unreadable += 1
                continue
            }
            func field(_ column: Int) -> String {
                fields[positions[column]].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let id = field(5)
            guard !id.isEmpty,
                  let day = Self.day(field(1)), day <= today,
                  let amount = Self.amount(field(2), decimalComma: decimalComma),
                  let status = ImportedStatus(rawValue: field(4).lowercased()) else {
                unreadable += 1
                continue
            }
            let row = HabitifyRow(day: day, amount: amount, status: status)
            if building[id] == nil {
                order.append(id)
                building[id] = Building(name: field(0), nameDay: day, unit: field(3), rows: [day: row])
                continue
            }
            // The later row in the file wins (IMP-09).
            if building[id]!.rows.updateValue(row, forKey: day) != nil { duplicates += 1 }
            if day >= building[id]!.nameDay {
                building[id]!.name = field(0)
                building[id]!.unit = field(3)
                building[id]!.nameDay = day
            }
        }

        let habits = order.map { id in
            let habit = building[id]!
            return HabitifyHabit(id: id, name: habit.name, unit: habit.unit, rows: habit.rows.values.sorted { $0.day < $1.day })
        }
        return HabitifyFile(habits: habits, unreadableRows: unreadable, duplicateRows: duplicates)
    }

    /// A yyyy-MM-dd day. Read as a calendar day, never through a time zone.
    static func day(_ text: String) -> LocalDay? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        return LocalDay(year: year, month: month, day: day)
    }

    /// An amount of 0 or more, rounded to one decimal place (IMP-08).
    static func amount(_ text: String, decimalComma: Bool) -> Double? {
        let plain = decimalComma ? text.replacingOccurrences(of: ",", with: ".") : text
        guard !plain.isEmpty, plain.utf8.allSatisfy({ (48...57).contains($0) || $0 == UInt8(ascii: ".") }),
              let value = Double(plain), value.isFinite else { return nil }
        return Amount.rounded(value)
    }
}

/// Reads CSV records one at a time, following the usual rules: fields in double quotes can hold the
/// separator, line breaks and doubled quotes (IMP-07).
struct CSVReader {
    private let bytes: [UInt8]
    private let separator: UInt8
    private var index = 0

    init(bytes: [UInt8], separator: UInt8) {
        self.bytes = bytes
        self.separator = separator
    }

    private static let quote = UInt8(ascii: "\"")
    private static let newline = UInt8(ascii: "\n")
    private static let carriageReturn = UInt8(ascii: "\r")

    /// The next record's fields, or nil at the end of the file.
    mutating func next() -> [String]? {
        guard index < bytes.count else { return nil }
        var fields: [String] = []
        var field: [UInt8] = []
        var quoted = false

        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if quoted {
                if byte == Self.quote {
                    if index < bytes.count && bytes[index] == Self.quote {
                        field.append(Self.quote)
                        index += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(byte)
                }
            } else if byte == Self.quote && field.isEmpty {
                quoted = true
            } else if byte == separator {
                fields.append(String(decoding: field, as: UTF8.self))
                field.removeAll(keepingCapacity: true)
            } else if byte == Self.newline || byte == Self.carriageReturn {
                if byte == Self.carriageReturn && index < bytes.count && bytes[index] == Self.newline { index += 1 }
                break
            } else {
                field.append(byte)
            }
        }
        fields.append(String(decoding: field, as: UTF8.self))
        return fields
    }
}
