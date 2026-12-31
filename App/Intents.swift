import AppIntents
import UniformTypeIdentifiers

/// Shortcuts action that returns a backup file, so an automation can save it to iCloud Drive.
struct ExportBackupIntent: AppIntent {
    static var title: LocalizedStringResource = "Export Ironlog Backup"
    static var description = IntentDescription(
        "Gets a backup of your Ironlog workouts and settings. Follow it with Save File to keep a copy in iCloud Drive."
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let data = Store.backupData() else { throw BackupError.unreadable }
        let file = IntentFile(data: data, filename: "Ironlog-backup.json", type: .json)
        return .result(value: file)
    }
}

/// Shortcuts action that receives step samples from Health and finds the walks in them.
struct SendStepsIntent: AppIntent {
    static var title: LocalizedStringResource = "Send Steps to Ironlog"
    static var description = IntentDescription(
        "Saves your steps and walks in Ironlog. Give it a Text action listing Start Date, End Date, Value and Source from Find Health Samples, with a line holding # between each."
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Step samples", inputOptions: String.IntentInputOptions(multiline: true))
    var samples: String

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$samples) to Ironlog")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        do {
            return .result(value: try Store.receiveSteps(samples))
        } catch let problem as StepImport.Problem {
            throw StepsError(problem: problem)
        }
    }
}

struct StepsError: Error, CustomLocalizedStringResourceConvertible {
    let problem: StepImport.Problem

    var localizedStringResource: LocalizedStringResource { "\(problem.text)" }
}

enum BackupError: Error, CustomLocalizedStringResourceConvertible {
    case unreadable

    var localizedStringResource: LocalizedStringResource {
        "Ironlog couldn't read its saved data."
    }
}

struct IronlogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ExportBackupIntent(),
            phrases: ["Back up \(.applicationName)"],
            shortTitle: "Back Up Ironlog",
            systemImageName: "externaldrive.fill"
        )
    }
}
