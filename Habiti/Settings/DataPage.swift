import HabitiCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Data: back up and restore, export, import from Habitify, undo the last import, and delete
/// everything.
struct DataPage: View {
    @Environment(HabitStore.self) private var store
    @Environment(Appearance.self) private var appearance

    @State private var shared: SharedFile?
    @State private var choosingBackup = false
    @State private var choosingFile = false
    @State private var opening = false
    @State private var importer: HabitifyImporter?
    @State private var problem: String?
    @State private var confirmUndo = false
    @State private var askDelete = false
    @State private var confirmDelete = false

    var body: some View {
        let _ = store.revision
        HabitiForm {
            Section {
                Button("Back up…", systemImage: "externaldrive.badge.plus") { backUp() }
                    .accessibilityIdentifier("data.backup")
                Button("Restore from backup…", systemImage: "clock.arrow.circlepath") { choosingBackup = true }
                    .accessibilityIdentifier("data.restore")
            } footer: {
                Text("One file with your habits, their history and your settings. It isn't encrypted, so anyone who has the file can read it.")
            }

            Section {
                Button("Export to CSV…", systemImage: "square.and.arrow.up") { export() }
                    .accessibilityIdentifier("data.export")
            } footer: {
                Text("A zip with two files, habits.csv and logs.csv, which open in Excel or Numbers.")
            }

            Section {
                Button { startImport() } label: {
                    HStack {
                        Label("Import from Habitify…", systemImage: "square.and.arrow.down")
                        if opening {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(opening)
                .accessibilityIdentifier("data.import")
                if let batch = store.lastImport {
                    Button("Undo last import…", systemImage: "arrow.uturn.backward") { confirmUndo = true }
                        .accessibilityIdentifier("data.undoImport")
                        .confirmationDialog("Undo the import of \(batch.fileName)?", isPresented: $confirmUndo, titleVisibility: .visible) {
                            Button("Undo import", role: .destructive) { store.undoLastImport() }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This removes every habit and day that the import added, and anything you logged on those habits since.")
                        }
                }
            } footer: {
                Text("In Habitify, export your data as a CSV file and save it to Files. You check everything before it is imported.")
            }

            Section {
                Button("Delete all data…", systemImage: "trash", role: .destructive) { askDelete = true }
                    .accessibilityIdentifier("data.delete")
            } footer: {
                Text("Deletes every habit, its history and your settings.")
            }
        }
        .navigationTitle("Data")
        .navigationBarTitleDisplayMode(.inline)
        // IMP-01: the Files picker, limited to CSV files.
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.commaSeparatedText]) { result in
            if case .success(let url) = result { open(url) }
        }
        .sheet(item: $importer) { ImportPreview(importer: $0).environment(\.isOverWallpaper, false) }
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .restoresBackup(isChoosing: $choosingBackup)
        .alert("Data", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
        // SET-01: the first alert offers a backup, and the second asks to confirm.
        .alert("Delete all data?", isPresented: $askDelete) {
            Button("Back up first") { backUp() }
            Button("Delete everything", role: .destructive) {
                // The second alert can only open once the first has closed.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    confirmDelete = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every habit, its history and your settings will be deleted.")
        }
        .alert("Are you sure?", isPresented: $confirmDelete) {
            Button("Delete all data", role: .destructive) { AppEnvironment.shared.deleteAllData() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    private func backUp() {
        Task {
            do {
                shared = SharedFile(url: try await store.writeBackup(appearance: appearance))
            } catch {
                problem = String(localized: "The backup couldn't be made. Check that your device has free space.")
            }
        }
    }

    private func export() {
        do {
            shared = SharedFile(url: try DataExport.makeZip(store: store))
        } catch {
            problem = String(localized: "The export couldn't be made. Check that your iPhone has free space.")
        }
    }

    private func startImport() {
        #if DEBUG
        // UI tests can't use the Files picker, so they open a made-up export.
        if ProcessInfo.processInfo.arguments.contains("-sampleImport") {
            let url = URL.temporaryDirectory.appending(path: "habitify_export.csv")
            try? Data(SampleExport.csv(today: store.today).utf8).write(to: url)
            open(url)
            return
        }
        #endif
        choosingFile = true
    }

    private func open(_ url: URL) {
        opening = true
        Task {
            defer { opening = false }
            do {
                importer = try await HabitifyImporter.open(url, store: store)
            } catch HabitifyFile.ReadError.notHabitify {
                // IMP-02
                problem = String(localized: "This doesn't look like a Habitify export.")
            } catch {
                problem = String(localized: "The file couldn't be read.")
            }
        }
    }
}

/// The iOS share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#if DEBUG
/// A made-up Habitify export with the same shape as a real one, for UI tests.
enum SampleExport {
    static func csv(today: LocalDay) -> String {
        var lines = ["Habit;Date;Total log;Unit;Status;Habit ID"]
        func add(_ name: String, _ id: Int, unit: String, days: ClosedRange<Int>, _ row: (LocalDay, Int) -> (Int, String)?) {
            for back in days.reversed() {
                let day = today.adding(days: -back)
                if let (amount, status) = row(day, back) {
                    lines.append("\(name);\(day);\(amount);\(unit);\(status);00000000-0000-0000-0000-00000000000\(id)")
                }
            }
        }
        add("Floss", 1, unit: "min", days: 1...120) { _, back in (back == 40 ? 1 : 2, back % 3 == 0 ? "Completed" : "Failed") }
        add("Plants", 2, unit: "rep", days: 1...120) { day, _ in [.monday, .wednesday, .friday].contains(day.weekday) ? (1, "Completed") : nil }
        add("Drink Water", 3, unit: "rep", days: 1...90) { _, back in (back % 4 + 1, "Failed") }
        add("Piano", 4, unit: "min", days: 50...110) { _, back in back % 9 == 0 ? (0, "Skipped") : (20, "Completed") }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// A made-up photo for the wallpaper screenshots: soft orange, blue and purple shapes.
enum SampleWallpaper {
    @MainActor static func data() -> Data {
        let size = CGSize(width: 600, height: 1300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(red: 0.95, green: 0.62, blue: 0.42, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.30, green: 0.55, blue: 0.90, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 250, y: 100, width: 600, height: 600))
            UIColor(red: 0.45, green: 0.30, blue: 0.75, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: -200, y: 750, width: 700, height: 700))
        }
    }

    /// A dark one with small detail, like a photo of the sea at night, for the white text on Habits (BG-10).
    @MainActor static func darkData() -> Data {
        let size = CGSize(width: 600, height: 1300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(red: 0.04, green: 0.12, blue: 0.20, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.10, green: 0.32, blue: 0.42, alpha: 1).setFill()
            for wave in 0..<26 {
                let x = CGFloat(wave * 137 % 520) - 60
                context.cgContext.fillEllipse(in: CGRect(x: x, y: CGFloat(wave) * 50, width: 260, height: 22))
            }
        }
    }
}
#endif
