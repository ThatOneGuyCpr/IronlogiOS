import Foundation
import SwiftUI
import WidgetKit
import UIKit

// MARK: - Saved data

struct SetLog: Codable, Hashable, Identifiable {
    var id = UUID()
    var weight: String = ""
    var reps: String = ""
    var done = false
    /// Reps from last time, shown as the placeholder.
    var hint: String = ""
}

struct ItemLog: Codable, Hashable, Identifiable {
    var id = UUID()
    var slot: Int
    var exerciseID: String?
    var skipped = false
    var manual = false
    var sets: [SetLog] = []
    /// Paired with the next item as a superset.
    var superset = false

    enum CodingKeys: String, CodingKey {
        case id, slot, exerciseID, skipped, manual, sets, superset
    }

    var hasDone: Bool { sets.contains { $0.done } }
    var allDone: Bool { !sets.isEmpty && sets.allSatisfy { $0.done } }
    var doneCount: Int { sets.filter { $0.done }.count }
}

extension ItemLog {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        slot = try c.decodeIfPresent(Int.self, forKey: .slot) ?? 0
        exerciseID = try c.decodeIfPresent(String.self, forKey: .exerciseID)
        skipped = try c.decodeIfPresent(Bool.self, forKey: .skipped) ?? false
        manual = try c.decodeIfPresent(Bool.self, forKey: .manual) ?? false
        sets = try c.decodeIfPresent([SetLog].self, forKey: .sets) ?? []
        superset = try c.decodeIfPresent(Bool.self, forKey: .superset) ?? false
    }
}

struct Session: Codable, Hashable {
    var routine: RoutineID
    var start: Date
    var items: [ItemLog]
}

struct HistorySet: Codable, Hashable {
    var weight: Double
    var reps: Int
}

struct HistoryItem: Codable, Hashable {
    var exerciseID: String
    var name: String
    var sets: [HistorySet]
}

struct HistoryEntry: Codable, Hashable, Identifiable {
    var id: String
    var date: Date
    var routine: RoutineID
    var duration: TimeInterval
    var items: [HistoryItem]

    var setCount: Int {
        items.reduce(0) { total, item in total + item.sets.count }
    }

    var volume: Double {
        items.reduce(0) { total, item in
            total + item.sets.reduce(0) { sum, s in sum + s.weight * Double(s.reps) }
        }
    }

    var minutes: Int { max(1, Int((duration / 60).rounded())) }
}

struct AppData: Codable {
    var open: Set<Equipment> = Set(Equipment.allCases)
    var hidden: Set<String> = []
    var history: [HistoryEntry] = []
    var session: Session? = nil
    var overrides: [String: Prescription] = [:]
    var selectedRoutine: RoutineID? = nil
    var healthViaShortcut = false
    var shortcutName = "Ironlog to Health"
    /// Weight to load next time, set when you accept a move-up prompt.
    var pendingWeight: [String: Double] = [:]
    /// Move-up prompts dismissed until the exercise reaches this many sessions.
    var snoozed: [String: Int] = [:]
    var appearance: String = "system"
    var weeklyTarget: Int = 4
    /// Per-exercise notes (seat height, pin, grip).
    var notes: [String: String] = [:]
    var supersetsByDefault = true
    /// Exercise ID → YouTube video ID you picked to replace the default demo.
    var videoOverrides: [String: String] = [:]
    /// Look settings.
    var accent: String = "glacier"
    var background: String = "sky"
    var numberStyle: String = "standard"
    var celebrations = true
    /// "bar" or "ring".
    var restStyle: String = "bar"
    var compact = false
    /// Game icons unlock as you train. Off means every icon is open.
    var unlockIcons = false
    /// Whole-app theme. Glacier is the original look.
    var skin: String = "glacier"
    /// "theme" keeps the skin's own color, or a palette id replaces it.
    var skinColor: String = "theme"
    /// Picking a theme also switches to its matching icon.
    var skinIcon = true
    /// Equipment this save has already seen. New equipment added in an update starts out open.
    var knownEquipment: [String] = Equipment.allCases.map { $0.rawValue }
    /// Program, days per week, set days and muscle focus.
    var plan = Plan()
    /// Body weight, newest first, one per day.
    var weighIns: [WeighIn] = []
    /// Steps and walks from Health, newest first.
    var activity: [DayActivity] = []
    var activitySynced: Date? = nil

    init() {}

    // Tolerates missing keys so older saves keep loading as fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppData()
        open = try c.decodeIfPresent(Set<Equipment>.self, forKey: .open) ?? d.open
        // Saves from before 0.7.1 didn't track this; those knew the original eight.
        let known = try c.decodeIfPresent([String].self, forKey: .knownEquipment)
            ?? ["dumbbells", "smith", "bench", "cable", "lat", "legPress", "legMachine", "abMachine"]
        for eq in Equipment.allCases where !known.contains(eq.rawValue) { open.insert(eq) }
        knownEquipment = Equipment.allCases.map { $0.rawValue }
        if let p = try? c.decodeIfPresent(Plan.self, forKey: .plan) {
            plan = p
        } else {
            // Saves from before plans: the original four-day upper/lower, no set days.
            plan = Plan(program: .upperLower, days: 4, weekdays: nil)
        }
        hidden = try c.decodeIfPresent(Set<String>.self, forKey: .hidden) ?? d.hidden
        history = try c.decodeIfPresent([HistoryEntry].self, forKey: .history) ?? d.history
        session = try? c.decodeIfPresent(Session.self, forKey: .session)
        overrides = try c.decodeIfPresent([String: Prescription].self, forKey: .overrides) ?? d.overrides
        selectedRoutine = try c.decodeIfPresent(RoutineID.self, forKey: .selectedRoutine)
        healthViaShortcut = try c.decodeIfPresent(Bool.self, forKey: .healthViaShortcut) ?? d.healthViaShortcut
        shortcutName = try c.decodeIfPresent(String.self, forKey: .shortcutName) ?? d.shortcutName
        pendingWeight = try c.decodeIfPresent([String: Double].self, forKey: .pendingWeight) ?? d.pendingWeight
        snoozed = try c.decodeIfPresent([String: Int].self, forKey: .snoozed) ?? d.snoozed
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? d.appearance
        weeklyTarget = try c.decodeIfPresent(Int.self, forKey: .weeklyTarget) ?? d.weeklyTarget
        weeklyTarget = plan.days
        notes = try c.decodeIfPresent([String: String].self, forKey: .notes) ?? d.notes
        supersetsByDefault = try c.decodeIfPresent(Bool.self, forKey: .supersetsByDefault) ?? d.supersetsByDefault
        videoOverrides = try c.decodeIfPresent([String: String].self, forKey: .videoOverrides) ?? d.videoOverrides
        accent = try c.decodeIfPresent(String.self, forKey: .accent) ?? d.accent
        background = try c.decodeIfPresent(String.self, forKey: .background) ?? d.background
        numberStyle = try c.decodeIfPresent(String.self, forKey: .numberStyle) ?? d.numberStyle
        celebrations = try c.decodeIfPresent(Bool.self, forKey: .celebrations) ?? d.celebrations
        restStyle = try c.decodeIfPresent(String.self, forKey: .restStyle) ?? d.restStyle
        compact = try c.decodeIfPresent(Bool.self, forKey: .compact) ?? d.compact
        unlockIcons = try c.decodeIfPresent(Bool.self, forKey: .unlockIcons) ?? d.unlockIcons
        skin = try c.decodeIfPresent(String.self, forKey: .skin) ?? d.skin
        skinColor = try c.decodeIfPresent(String.self, forKey: .skinColor) ?? d.skinColor
        skinIcon = try c.decodeIfPresent(Bool.self, forKey: .skinIcon) ?? d.skinIcon
        weighIns = (try? c.decodeIfPresent([WeighIn].self, forKey: .weighIns)) ?? d.weighIns
        activity = (try? c.decodeIfPresent([DayActivity].self, forKey: .activity)) ?? d.activity
        activitySynced = try? c.decodeIfPresent(Date.self, forKey: .activitySynced)
    }
}

struct EquipmentChange: Identifiable {
    let id = UUID()
    let itemID: UUID
    let from: String?
}

struct Suggestion {
    var date: Date
    var sets: [HistorySet]
    var hitTop: Bool
    var nextWeight: Double?
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    @Published var data: AppData {
        didSet {
            scheduleSave()
            if data.accent != oldValue.accent || data.background != oldValue.background || data.numberStyle != oldValue.numberStyle
                || data.skin != oldValue.skin || data.skinColor != oldValue.skinColor {
                applyLook(accentChanged: data.accent != oldValue.accent || data.skin != oldValue.skin || data.skinColor != oldValue.skinColor)
            }
        }
    }
    /// Icons unlocked by the workout just finished, shown on the finish screen.
    @Published var newUnlocks: [AppIconOption] = []
    /// A record just set mid-workout, shown as a banner with confetti.
    @Published var celebration: Celebration?
    /// Exercises that already celebrated this workout, so it fires once each.
    private var celebrated: Set<String> = []
    /// Swaps made since the equipment sheet was opened.
    @Published var changes: [EquipmentChange] = []
    /// Shown as a summary sheet after finishing.
    @Published var lastFinished: HistoryEntry?
    /// The theme picker, shown above the app so it stays open while the look changes.
    @Published var showThemes = false
    /// The app icon in use. Updated only after iOS confirms a switch, so the picker never shows a stale one.
    @Published var currentIcon: String = AppIcons.current.id

    /// Switches the home screen icon and records it once it took.
    @discardableResult
    func setIcon(_ option: AppIconOption) async -> String? {
        let failure = await AppIcons.set(option)
        currentIcon = AppIcons.current.id
        return failure
    }

    private var saveTask: Task<Void, Never>?

    /// The running app's store, so Shortcuts actions change what's on screen instead of the file behind it.
    private(set) static weak var live: Store?

    /// Tests pass their own data; the app loads what's saved.
    init(data given: AppData? = nil) {
        data = given ?? Store.load()
        if given == nil { Store.live = self }
        applyLook(accentChanged: true)
        syncWidget()
    }

    // MARK: Look

    /// Pushes the look settings to the theme and shares the color with the widgets.
    func applyLook(accentChanged: Bool) {
        Palette.current = Palette.named(data.accent)
        Skin.current = Skin.named(data.skin)
        Skin.accentOverride = data.skinColor == "theme" ? nil : Palette.named(data.skinColor)
        Theme.backgroundStyle = BackgroundStyle(rawValue: data.background) ?? .sky
        Theme.numberStyle = NumberStyle(rawValue: data.numberStyle) ?? .standard
        styleNavigationBars()
        if accentChanged {
            SharedStore.defaults.set(Palette.current.id, forKey: Palette.defaultsKey)
            SharedStore.defaults.set(Skin.current.id, forKey: Skin.defaultsKey)
            SharedStore.defaults.set(data.skinColor, forKey: Skin.colorKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Navigation titles use the skin's type and the color that reads on its background.
    private func styleNavigationBars() {
        let skin = Skin.current
        let bar = UINavigationBar.appearance()
        if skin.isGlacier {
            bar.largeTitleTextAttributes = nil
            bar.titleTextAttributes = nil
            return
        }
        let head = skin.colors?.head.uiColor ?? .label
        bar.largeTitleTextAttributes = [.font: skin.display.uiFont(32, .heavy), .foregroundColor: head]
        bar.titleTextAttributes = [.font: skin.label.uiFont(17, .bold), .foregroundColor: head]
    }

    /// Changes everything that depends on the look in one go, so views rebuild once.
    var lookID: String { data.accent + data.background + data.numberStyle + data.skin + data.skinColor }

    // MARK: Persistence

    static var fileURL: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedStore.groupID)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ironlog.json")
    }

    private static func load() -> AppData {
        guard let raw = try? Data(contentsOf: fileURL) else { return AppData() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? decoder.decode(AppData.self, from: raw) { return data }
        // Never overwrite data we couldn't read: set it aside so it can be recovered.
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = fileURL.deletingLastPathComponent().appendingPathComponent("ironlog-unreadable-\(stamp).json")
        try? FileManager.default.copyItem(at: fileURL, to: aside)
        return AppData()
    }

    /// Backup JSON built straight from disk, for the Shortcuts action.
    static func backupData() -> Data? {
        let file = ExportFile(load())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(file)
    }

    private static func write(_ data: AppData) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let raw = try? encoder.encode(data) else { return }
        try? raw.write(to: fileURL, options: .atomic)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = data
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            Store.write(snapshot)
        }
    }

    func saveNow() {
        saveTask?.cancel()
        Store.write(data)
    }

    // MARK: Lookups

    /// The exercise's own sets, reps and rest: your edits or the default. Used by the editor.
    func basePrescription(_ id: String) -> Prescription {
        if let custom = data.overrides[id] { return custom }
        return Library.byID[id]?.preset ?? Preset.isolation
    }

    /// What to actually do today: the base, adjusted by the plan's focus, program and intensity.
    /// `routine` defaults to the workout in progress; `plan` defaults to yours (pass one to preview).
    /// `slot` is its place in the routine, worked out when you don't pass it.
    func prescription(_ id: String, routine: RoutineID? = nil, slot given: Int? = nil, plan override: Plan? = nil) -> Prescription {
        var p = basePrescription(id)
        let plan = override ?? data.plan
        let r = routine ?? data.session?.routine
        let slot = given ?? r.flatMap { slotIndex(of: id, in: $0, level: plan.intensity) }
        let main = (slot ?? 0) < 3
        p.sets = plan.sets(p.sets, for: Library.muscleByID[id], main: main)
        if plan.program.powerDays, let r, r.variant == "A",
           !isCustom(id), let ex = Library.byID[id], !ex.timed, ex.preset.rest >= 90,
           let slot, slot < 2 {
            p.low = 4
            p.high = 6
            p.rest = max(p.rest, 120)
        }
        p.rest = plan.intensity.rest(p.rest, main: main)
        return p
    }

    /// Where an exercise sits in a routine: its place in the workout in progress, else where today's
    /// lineup puts it, else the first slot that lists it. The same exercise can be a main lift in one
    /// slot and an accessory in another, and only main lifts get Max's extra set.
    private func slotIndex(of id: String, in routine: RoutineID, level: Intensity) -> Int? {
        if let s = data.session, s.routine == routine, let item = s.items.first(where: { $0.exerciseID == id }) {
            return item.slot
        }
        return plan(routine, level: level).firstIndex { $0?.id == id }
            ?? routine.slots.firstIndex { $0.candidates.contains(id) }
    }

    /// True when the plan marks this exercise's muscle to grow.
    func isFocus(_ id: String) -> Bool {
        guard let m = Library.muscleByID[id] else { return false }
        return data.plan.focus(for: m) == .grow
    }

    func isCustom(_ id: String) -> Bool { data.overrides[id] != nil }

    func setPrescription(_ p: Prescription, for id: String) {
        var fixed = p
        if fixed.high < fixed.low { fixed.high = fixed.low }
        if fixed == Library.byID[id]?.preset {
            data.overrides[id] = nil
        } else {
            data.overrides[id] = fixed
        }
        // Rebuild unstarted sets for this exercise in the current workout.
        if var s = data.session {
            for k in s.items.indices where s.items[k].exerciseID == id && !s.items[k].hasDone {
                s.items[k].sets = buildSets(id, slot: s.items[k].slot)
            }
            data.session = s
        }
    }

    func isAvailable(_ id: String) -> Bool {
        guard let ex = Library.byID[id] else { return false }
        return Generator.isAvailable(ex, open: data.open, hidden: data.hidden)
    }

    func missingReason(_ id: String) -> String {
        if data.hidden.contains(id) { return "Hidden" }
        guard let ex = Library.byID[id] else { return "" }
        let missing = ex.equipment.filter { !data.open.contains($0) }.map { $0.name }
        return missing.isEmpty ? "" : "Taken: " + missing.joined(separator: ", ")
    }

    var nextRoutine: RoutineID { data.plan.next(after: data.history.first?.routine) }
    var todayRoutine: RoutineID {
        if let s = data.selectedRoutine, data.plan.rotation.contains(s) { return s }
        return nextRoutine
    }

    /// Picks lined up with `routine.slots`. Slots outside the intensity come back nil.
    func plan(_ routine: RoutineID, level: Intensity? = nil) -> [Exercise?] {
        Generator.plan(for: routine, open: data.open, hidden: data.hidden, level: level ?? data.plan.intensity)
    }

    /// Switches intensity from the Train screen. It sticks until you change it again.
    func setIntensity(_ level: Intensity) {
        guard data.plan.intensity != level else { return }
        data.plan.intensity = level
        syncWidget()
    }

    func lastDone(_ routine: RoutineID) -> Date? {
        data.history.first { $0.routine == routine }?.date
    }

    // MARK: Progression

    func lastPerformance(_ id: String) -> (date: Date, sets: [HistorySet])? {
        for entry in data.history {
            if let item = entry.items.first(where: { $0.exerciseID == id }), !item.sets.isEmpty {
                return (entry.date, item.sets)
            }
        }
        return nil
    }

    /// Double progression: once every set reached the top of the range, suggest the next weight.
    func suggestion(_ id: String) -> Suggestion? {
        guard let ex = Library.byID[id], let last = lastPerformance(id) else { return nil }
        let p = prescription(id)
        let top = last.sets.map { $0.weight }.max() ?? 0
        // Extra sets from Max or a Grow focus don't raise the bar for a session done without them.
        let needed = min(p.sets, basePrescription(id).sets)
        let hit = !ex.timed && top > 0 && last.sets.count >= needed && last.sets.allSatisfy { $0.reps >= p.high }
        return Suggestion(date: last.date, sets: last.sets, hitTop: hit, nextWeight: hit ? top + ex.increment : nil)
    }

    func lastLine(_ id: String) -> String {
        guard let ex = Library.byID[id], let s = suggestion(id) else { return "First time logging this one" }
        let sets = s.sets.map { set -> String in
            if ex.timed { return "\(set.reps)s" }
            return set.weight > 0 ? "\(Store.fmt(set.weight))×\(set.reps)" : "\(set.reps)"
        }.joined(separator: ", ")
        var line = "Last \(s.date.formatted(.dateTime.month(.abbreviated).day())): \(sets)"
        if let next = s.nextWeight { line += " · try \(Store.fmt(next))" }
        return line
    }

    static func fmt(_ w: Double) -> String {
        w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w)
    }

    func buildSets(_ id: String, routine: RoutineID? = nil, slot: Int? = nil) -> [SetLog] {
        let p = prescription(id, routine: routine, slot: slot)
        let sug = suggestion(id)
        return (0..<max(1, p.sets)).map { i in
            var s = SetLog()
            if sug == nil, let pending = data.pendingWeight[id] {
                s.weight = Store.fmt(pending)
            }
            if let sug {
                var prev: HistorySet? = nil
                if i < sug.sets.count { prev = sug.sets[i] } else { prev = sug.sets.last }
                if let pending = data.pendingWeight[id] {
                    s.weight = Store.fmt(pending)
                } else if let next = sug.nextWeight {
                    s.weight = Store.fmt(next)
                } else if let prev, prev.weight > 0 {
                    s.weight = Store.fmt(prev.weight)
                }
                if let prev { s.hint = String(prev.reps) }
            }
            return s
        }
    }

    // MARK: Workout

    func startWorkout() {
        let routine = todayRoutine
        let level = data.plan.intensity
        let picks = plan(routine)
        let items = routine.active(level).map { i in
            ItemLog(slot: i, exerciseID: picks[i]?.id, sets: picks[i].map { buildSets($0.id, routine: routine, slot: i) } ?? [],
                    superset: data.supersetsByDefault && routine.pairs(i, level))
        }
        data.session = Session(routine: routine, start: Date(), items: items)
        celebrated = []
    }

    private func mutateItem(_ i: Int, _ body: (inout ItemLog) -> Void) {
        guard var s = data.session, s.items.indices.contains(i) else { return }
        body(&s.items[i])
        data.session = s
    }

    func binding(_ i: Int, _ j: Int, _ kp: WritableKeyPath<SetLog, String>) -> Binding<String> {
        Binding(
            get: { self.data.session?.items[safe: i]?.sets[safe: j]?[keyPath: kp] ?? "" },
            set: { value in
                self.mutateItem(i) { item in
                    if item.sets.indices.contains(j) { item.sets[j][keyPath: kp] = value }
                }
            }
        )
    }

    /// Returns true when a set was just completed (start the rest timer).
    @discardableResult
    func toggleSet(_ i: Int, _ j: Int) -> Bool {
        var completed = false
        mutateItem(i) { item in
            guard item.sets.indices.contains(j) else { return }
            if item.sets[j].done {
                item.sets[j].done = false
                return
            }
            if item.sets[j].reps.isEmpty { item.sets[j].reps = item.sets[j].hint }
            guard !item.sets[j].reps.isEmpty else { return }
            item.sets[j].done = true
            completed = true
        }
        if completed { checkRecord(i, j) }
        return completed
    }

    struct Celebration: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String
    }

    /// Celebrates a set that beats everything logged before for that exercise.
    private func checkRecord(_ i: Int, _ j: Int) {
        guard data.celebrations, let s = data.session, let item = s.items[safe: i], let id = item.exerciseID,
              let ex = Library.byID[id], !ex.timed, !celebrated.contains(id),
              let set = item.sets[safe: j], let w = Double(set.weight), let r = Int(set.reps) else { return }
        let previous = data.history.flatMap { e in e.items.filter { $0.exerciseID == id }.flatMap { $0.sets } }
        guard !previous.isEmpty else { return }
        let prevTop = previous.map { $0.weight }.max() ?? 0
        if w > 0 && w > prevTop {
            celebrated.insert(id)
            celebration = Celebration(title: "New record", detail: "\(ex.name): \(Store.fmt(w)) lb, heaviest yet")
            return
        }
        if w > 0 && w == prevTop {
            let prevReps = previous.filter { $0.weight >= w }.map { $0.reps }.max() ?? 0
            if r > prevReps {
                celebrated.insert(id)
                celebration = Celebration(title: "New record", detail: "\(ex.name): \(r) reps at \(Store.fmt(w)) lb")
            }
        }
    }

    func addSet(_ i: Int) {
        mutateItem(i) { item in
            let last = item.sets.last
            item.sets.append(SetLog(weight: last?.weight ?? "", hint: last?.hint ?? ""))
        }
    }

    /// Swipe-to-delete on a set. Deleting the last one skips the exercise.
    func removeSet(_ i: Int, _ j: Int) {
        mutateItem(i) { item in
            guard item.sets.indices.contains(j) else { return }
            item.sets.remove(at: j)
            if item.sets.isEmpty { item.skipped = true }
        }
    }

    func removeLastSet(_ i: Int) {
        mutateItem(i) { item in
            if item.sets.count > 1, item.sets.last?.done == false { item.sets.removeLast() }
        }
    }

    func setSkipped(_ i: Int, _ skipped: Bool) {
        mutateItem(i) { $0.skipped = skipped }
    }

    /// Swaps the exercise in a slot. If sets were already logged, those stay on the
    /// old exercise and the new one picks up the remaining sets.
    func swap(_ i: Int, to id: String) {
        guard var s = data.session, s.items.indices.contains(i) else { return }
        var item = s.items[i]
        if item.hasDone {
            let done = item.sets.filter { $0.done }
            let remaining = max(1, prescription(id, slot: item.slot).sets - done.count)
            item.sets = done
            s.items[i] = item
            let fresh = ItemLog(slot: item.slot, exerciseID: id, manual: true,
                                sets: Array(buildSets(id, slot: item.slot).prefix(remaining)))
            s.items.insert(fresh, at: i + 1)
        } else {
            item.exerciseID = id
            item.manual = true
            item.skipped = false
            item.sets = buildSets(id, slot: item.slot)
            s.items[i] = item
        }
        data.session = s
        changes.removeAll()
    }

    func hide(_ i: Int) {
        guard let id = data.session?.items[safe: i]?.exerciseID else { return }
        data.hidden.insert(id)
        mutateItem(i) { $0.manual = false }
        reconcile()
    }

    func unhide(_ id: String) {
        data.hidden.remove(id)
    }

    func toggleEquipment(_ eq: Equipment) {
        if data.open.contains(eq) { data.open.remove(eq) } else { data.open.insert(eq) }
        reconcile()
    }

    /// Re-picks anything not yet started after equipment changes.
    func reconcile() {
        guard var s = data.session else { return }
        for idx in s.items.indices {
            let item = s.items[idx]
            if item.hasDone { continue }
            if item.manual, let ex = item.exerciseID, isAvailable(ex) { continue }
            let used = Set(s.items.enumerated().filter { $0.offset != idx }.compactMap { $0.element.exerciseID })
            let slot = s.routine.slots[item.slot]
            let pick = slot.candidates.first { isAvailable($0) && !used.contains($0) }
            if pick != item.exerciseID {
                if !changes.contains(where: { $0.itemID == item.id }) {
                    changes.append(EquipmentChange(itemID: item.id, from: item.exerciseID))
                }
                s.items[idx].exerciseID = pick
                s.items[idx].manual = false
                s.items[idx].skipped = false
                s.items[idx].sets = pick.map { buildSets($0, slot: item.slot) } ?? []
            }
        }
        data.session = s
    }

    /// What to show on the lock screen after a set in item `i` is done.
    func progressInfo(after i: Int) -> (next: String, detail: String) {
        guard let s = data.session else { return ("", "") }
        if let item = s.items[safe: i], let id = item.exerciseID, let ex = Library.byID[id], !item.allDone {
            return (ex.name, "Set \(item.doneCount + 1) of \(item.sets.count)")
        }
        for item in s.items.dropFirst(i + 1) {
            if let id = item.exerciseID, let ex = Library.byID[id], !item.skipped, !item.allDone {
                return (ex.name, "Up next")
            }
        }
        for item in s.items {
            if let id = item.exerciseID, let ex = Library.byID[id], !item.skipped, !item.allDone {
                return (ex.name, "Still to do")
            }
        }
        return ("All sets done", "Finish when ready")
    }

    func finishWorkout() {
        guard let s = data.session else { return }
        let items: [HistoryItem] = s.items.compactMap { item in
            guard let id = item.exerciseID, !item.skipped, let ex = Library.byID[id] else { return nil }
            let sets = item.sets.filter { $0.done }.map {
                HistorySet(weight: Double($0.weight) ?? 0, reps: Int($0.reps) ?? 0)
            }
            return sets.isEmpty ? nil : HistoryItem(exerciseID: id, name: ex.name, sets: sets)
        }
        data.session = nil
        data.selectedRoutine = nil
        guard !items.isEmpty else { return }
        let entry = HistoryEntry(id: UUID().uuidString, date: s.start, routine: s.routine,
                                 duration: Date().timeIntervalSince(s.start), items: items)
        var lockedBefore: Set<String> = []
        if data.unlockIcons {
            let before = trainingTotals()
            lockedBefore = Set(AppIcons.all.filter { !isUnlocked($0, totals: before) }.map { $0.id })
        }
        data.history.insert(entry, at: 0)
        if lockedBefore.isEmpty {
            newUnlocks = []
        } else {
            let after = trainingTotals()
            newUnlocks = AppIcons.all.filter { lockedBefore.contains($0.id) && isUnlocked($0, totals: after) }
        }
        for item in items { data.pendingWeight[item.exerciseID] = nil }
        syncWidget()
        saveNow()
        lastFinished = entry
    }

    func discard() {
        data.session = nil
    }

    func deleteHistory(_ id: String) {
        data.history.removeAll { $0.id == id }
        syncWidget()
    }

    func eraseAll() {
        data = AppData()
        syncWidget()
    }

    func syncWidget() {
        if let last = data.history.first {
            SharedStore.defaults.set(last.routine.rawValue, forKey: "lastRoutine")
            SharedStore.defaults.set(last.date, forKey: "lastDate")
        } else {
            SharedStore.defaults.removeObject(forKey: "lastRoutine")
            SharedStore.defaults.removeObject(forKey: "lastDate")
        }

        var snap = WidgetSnapshot()
        let cutoff = Date().addingTimeInterval(-200 * 86_400)
        snap.workouts = data.history.filter { $0.date > cutoff }.map {
            WidgetSnapshot.Workout(date: $0.date, routine: $0.routine, minutes: $0.minutes,
                                   sets: $0.setCount, volume: $0.volume)
        }
        snap.weeklyTarget = data.plan.days
        snap.next = nextRoutine
        snap.plannedWeekdays = data.plan.weekdays
        snap.upcoming = data.plan.upcoming(from: nextRoutine, count: data.plan.days)
        snap.planName = data.plan.name
        let picks = plan(nextRoutine).compactMap { $0 }
        snap.nextFirst = picks.first?.name
        snap.nextCount = picks.count
        for entry in data.history.prefix(30) {
            if let r = records(for: entry).first {
                snap.record = WidgetSnapshot.Record(name: r.name, text: r.text, date: entry.date)
                break
            }
        }
        if let ex = trendExercises().first {
            snap.trend = WidgetSnapshot.Trend(name: ex.name, weights: trend(ex.id).map { $0.weight })
        }
        if let p = stallPrompts().first {
            snap.moveUp = WidgetSnapshot.MoveUp(id: p.id, name: p.name, weight: p.weight, sessions: p.sessions, next: p.next)
        }
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Last time's sets for the LAST column.
    func lastSet(_ id: String, _ j: Int) -> String {
        guard let ex = Library.byID[id], let last = lastPerformance(id) else { return "–" }
        guard let s = last.sets[safe: j] ?? last.sets.last else { return "–" }
        if ex.timed { return "\(s.reps)s" }
        return s.weight > 0 ? "\(Store.fmt(s.weight)) × \(s.reps)" : "\(s.reps)"
    }

    /// Weight to suggest in the nudge chip, if any.
    func nudgeWeight(_ id: String) -> Double? {
        data.pendingWeight[id] ?? suggestion(id)?.nextWeight
    }

    // MARK: Week and progress

    var weekCalendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal
    }

    func entriesThisWeek() -> [HistoryEntry] {
        guard let week = weekCalendar.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return data.history.filter { week.contains($0.date) }
    }

    func weekStreak() -> Int {
        let cal = weekCalendar
        guard var start = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return 0 }
        let starts = Set(data.history.compactMap { cal.dateInterval(of: .weekOfYear, for: $0.date)?.start })
        if !starts.contains(start), let prev = cal.date(byAdding: .weekOfYear, value: -1, to: start) { start = prev }
        var streak = 0
        while starts.contains(start) {
            streak += 1
            guard let prev = cal.date(byAdding: .weekOfYear, value: -1, to: start) else { break }
            start = prev
        }
        return streak
    }

    struct DayDot: Identifiable {
        let id: Int
        let letter: String
        let routine: RoutineID?
        let isToday: Bool
        let isFuture: Bool
        /// A training day in the plan (always true when there are no set days).
        let planned: Bool

        var done: Bool { routine != nil }
    }

    func weekDays() -> [DayDot] {
        let cal = weekCalendar
        guard let start = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return (0..<7).compactMap { i in
            guard let day = cal.date(byAdding: .day, value: i, to: start) else { return nil }
            // History is newest first, so this is the day's latest workout.
            let routine = data.history.first { cal.isDate($0.date, inSameDayAs: day) }?.routine
            let today = cal.isDateInToday(day)
            let planned = data.plan.isPlanned(weekday: cal.component(.weekday, from: day))
            return DayDot(id: i, letter: letters[i], routine: routine, isToday: today, isFuture: !today && day > Date(), planned: planned)
        }
    }

    // MARK: Plan

    /// Today is an off day in a plan with set days, and nothing's been logged today.
    var isRestDay: Bool {
        let cal = weekCalendar
        guard data.plan.isFixed else { return false }
        if data.history.contains(where: { cal.isDateInToday($0.date) }) { return false }
        return !data.plan.isPlanned(weekday: cal.component(.weekday, from: Date()))
    }

    /// The next planned training day after today.
    func nextPlannedDate(after date: Date = Date()) -> Date? {
        let cal = weekCalendar
        for k in 1...7 {
            guard let d = cal.date(byAdding: .day, value: k, to: date) else { continue }
            if data.plan.isPlanned(weekday: cal.component(.weekday, from: d)) { return d }
        }
        return nil
    }

    /// Working sets per muscle in one week of a plan, using what's open now.
    func weeklySets(for plan: Plan) -> [Muscle: Int] {
        var out: [Muscle: Int] = [:]
        for routine in plan.rotation {
            for (i, pick) in self.plan(routine, level: plan.intensity).enumerated() {
                guard let ex = pick, let m = Library.muscleByID[ex.id] else { continue }
                out[m, default: 0] += plan.sets(basePrescription(ex.id).sets, for: m, main: i < 3)
            }
        }
        return out
    }

    /// Sets done this week per muscle.
    func setsThisWeek() -> [Muscle: Int] {
        var out: [Muscle: Int] = [:]
        for entry in entriesThisWeek() {
            for item in entry.items {
                guard let m = Library.muscleByID[item.exerciseID] else { continue }
                out[m, default: 0] += item.sets.count
            }
        }
        return out
    }

    func applyPlan(_ plan: Plan) {
        var p = plan
        p.days = max(1, min(7, p.days))
        data.plan = p
        data.weeklyTarget = p.days
        data.selectedRoutine = nil
        syncWidget()
    }

    /// About how long a session takes: ~45s per set plus rest, and ~45s to set up each exercise.
    /// A superset pair shares one rest.
    func estimatedMinutes(_ routine: RoutineID, plan override: Plan? = nil) -> Int {
        let level = (override ?? data.plan).intensity
        let picks = plan(routine, level: level)
        var seconds = 45 * picks.compactMap { $0 }.count
        var i = 0
        while i < picks.count {
            guard let ex = picks[i] else { i += 1; continue }
            let p = prescription(ex.id, routine: routine, slot: i, plan: override)
            if data.supersetsByDefault, routine.pairs(i, level),
               i + 1 < picks.count, let partner = picks[i + 1] {
                let q = prescription(partner.id, routine: routine, slot: i + 1, plan: override)
                seconds += max(p.sets, q.sets) * (90 + max(p.rest, q.rest))
                i += 2
            } else {
                seconds += p.sets * (45 + p.rest)
                i += 1
            }
        }
        return max(5, Int((Double(seconds) / 300).rounded()) * 5)
    }

    struct StallPrompt: Identifiable {
        let id: String
        let name: String
        let weight: Double
        let sessions: Int
        let next: Double
    }

    /// Exercises stuck at the same top weight for `threshold` sessions in a row.
    func stallPrompts(threshold: Int = 6) -> [StallPrompt] {
        var seen = Set<String>()
        var out: [StallPrompt] = []
        for entry in data.history {
            for item in entry.items {
                if seen.contains(item.exerciseID) { continue }
                seen.insert(item.exerciseID)
                guard let ex = Library.byID[item.exerciseID], !ex.timed, data.pendingWeight[ex.id] == nil else { continue }
                let tops: [Double] = data.history.compactMap { e in
                    guard let it = e.items.first(where: { $0.exerciseID == ex.id }) else { return nil }
                    return it.sets.map { $0.weight }.max() ?? 0
                }
                guard let w = tops.first, w > 0 else { continue }
                let run = tops.prefix { $0 == w }.count
                if run >= threshold && tops.count >= (data.snoozed[ex.id] ?? 0) {
                    out.append(StallPrompt(id: ex.id, name: ex.name, weight: w, sessions: run, next: w + ex.increment))
                }
            }
        }
        return out
    }

    func acceptStall(_ p: StallPrompt) {
        data.pendingWeight[p.id] = p.next
        syncWidget()
    }

    func snoozeStall(_ p: StallPrompt) {
        let count = data.history.filter { $0.items.contains { $0.exerciseID == p.id } }.count
        data.snoozed[p.id] = count + 3
        syncWidget()
    }

    struct TrendPoint: Identifiable {
        let id: Int
        let date: Date
        let weight: Double
    }

    func trend(_ id: String, limit: Int = 12) -> [TrendPoint] {
        let points: [(Date, Double)] = data.history.compactMap { e in
            guard let it = e.items.first(where: { $0.exerciseID == id }) else { return nil }
            let w = it.sets.map { $0.weight }.max() ?? 0
            return w > 0 ? (e.date, w) : nil
        }
        return Array(points.prefix(limit).reversed()).enumerated().map {
            TrendPoint(id: $0.offset, date: $0.element.0, weight: $0.element.1)
        }
    }

    /// Exercises with at least two weighted sessions, most recent first.
    func trendExercises() -> [Exercise] {
        var seen = Set<String>()
        var out: [Exercise] = []
        for entry in data.history {
            for item in entry.items where !seen.contains(item.exerciseID) {
                seen.insert(item.exerciseID)
                if let ex = Library.byID[item.exerciseID], trend(ex.id).count >= 2 { out.append(ex) }
            }
        }
        return out
    }

    // MARK: Supersets

    /// The other half of item i's superset, if it has one.
    func partner(of i: Int) -> Int? {
        guard let s = data.session, s.items.indices.contains(i) else { return nil }
        if s.items[i].superset, s.items.indices.contains(i + 1) { return i + 1 }
        if i > 0, s.items[i - 1].superset { return i - 1 }
        return nil
    }

    func toggleSuperset(_ i: Int) {
        guard var s = data.session, s.items.indices.contains(i) else { return }
        if i > 0, s.items[i - 1].superset {
            s.items[i - 1].superset = false
        } else if s.items.indices.contains(i + 1) {
            s.items[i].superset.toggle()
            if s.items[i].superset, s.items.indices.contains(i + 2) { s.items[i + 1].superset = false }
        }
        data.session = s
    }

    // MARK: Quick edits from the keyboard bar

    private func locate(_ setID: UUID) -> (Int, Int)? {
        guard let s = data.session else { return nil }
        for (i, item) in s.items.enumerated() {
            if let j = item.sets.firstIndex(where: { $0.id == setID }) { return (i, j) }
        }
        return nil
    }

    func increment(forSet setID: UUID) -> Double {
        guard let loc = locate(setID), let id = data.session?.items[loc.0].exerciseID,
              let ex = Library.byID[id] else { return 5 }
        return ex.increment
    }

    func adjustWeight(setID: UUID, by delta: Double) {
        guard let loc = locate(setID) else { return }
        mutateItem(loc.0) { item in
            let current = Double(item.sets[loc.1].weight) ?? 0
            item.sets[loc.1].weight = Store.fmt(max(0, current + delta))
        }
    }

    func adjustReps(setID: UUID, by delta: Int) {
        guard let loc = locate(setID) else { return }
        mutateItem(loc.0) { item in
            let base = Int(item.sets[loc.1].reps) ?? Int(item.sets[loc.1].hint) ?? 0
            item.sets[loc.1].reps = String(max(0, base + delta))
        }
    }

    /// Copies the previous set's weight and reps (or last session's, for set 1).
    func copyPrevious(setID: UUID) {
        guard let loc = locate(setID) else { return }
        let (i, j) = loc
        mutateItem(i) { item in
            if j > 0 {
                item.sets[j].weight = item.sets[j - 1].weight
                item.sets[j].reps = item.sets[j - 1].reps
            } else if let id = item.exerciseID, let last = lastPerformance(id)?.sets.first {
                item.sets[j].weight = last.weight > 0 ? Store.fmt(last.weight) : ""
                item.sets[j].reps = String(last.reps)
            }
        }
    }

    // MARK: Notes

    func noteBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { self.data.notes[id] ?? "" },
            set: { value in
                self.data.notes[id] = value.isEmpty ? nil : value
            }
        )
    }

    // MARK: Icon unlocks

    struct TrainingTotals {
        var workouts: Int
        var records: Int
        var streak: Int
    }

    func trainingTotals() -> TrainingTotals {
        let recordCount = data.history.reduce(0) { $0 + records(for: $1).count }
        return TrainingTotals(workouts: data.history.count, records: recordCount, streak: weekStreak())
    }

    func isUnlocked(_ option: AppIconOption, totals: TrainingTotals? = nil) -> Bool {
        guard data.unlockIcons, let need = option.unlock else { return true }
        let t = totals ?? trainingTotals()
        switch need {
        case .workouts(let n): return t.workouts >= n
        case .records(let n): return t.records >= n
        case .streak(let n): return t.streak >= n
        }
    }

    // MARK: Personal records

    struct Record: Identifiable, Hashable {
        let id: String
        let exerciseID: String
        let name: String
        let text: String
    }

    /// Records set in `entry`, compared with everything logged before it.
    func records(for entry: HistoryEntry) -> [Record] {
        let older = data.history.filter { $0.date < entry.date && $0.id != entry.id }
        var out: [Record] = []
        for item in entry.items {
            guard let ex = Library.byID[item.exerciseID], !ex.timed else { continue }
            let previous = older.flatMap { e in e.items.filter { $0.exerciseID == item.exerciseID }.flatMap { $0.sets } }
            if previous.isEmpty { continue }
            let top = item.sets.map { $0.weight }.max() ?? 0
            let prevTop = previous.map { $0.weight }.max() ?? 0
            if top > 0 && top > prevTop {
                out.append(Record(id: item.exerciseID + "-w", exerciseID: item.exerciseID, name: ex.name,
                                  text: "Heaviest yet: \(Store.fmt(top)) lb"))
                continue
            }
            let reps = item.sets.filter { $0.weight >= top }.map { $0.reps }.max() ?? 0
            let prevReps = previous.filter { $0.weight >= top }.map { $0.reps }.max() ?? 0
            if reps > prevReps {
                let text = top > 0 ? "Most reps at \(Store.fmt(top)) lb: \(reps)" : "Most reps: \(reps)"
                out.append(Record(id: item.exerciseID + "-r", exerciseID: item.exerciseID, name: ex.name, text: text))
            }
        }
        return out
    }

    // MARK: Body weight

    /// One weigh-in a day: logging again replaces that day's. Pass `replacing` when editing.
    func logWeight(_ pounds: Double, on date: Date = Date(), replacing id: UUID? = nil) {
        let day = DayActivity.key(date)
        var list = data.weighIns.filter { $0.id != id && DayActivity.key($0.date) != day }
        list.append(WeighIn(date: date, pounds: pounds))
        data.weighIns = list.sorted { $0.date > $1.date }
    }

    func deleteWeighIn(_ id: UUID) {
        data.weighIns.removeAll { $0.id == id }
    }

    // MARK: Steps and walks

    static let walksShortcut = "Ironlog Walks"

    /// Called by the Shortcuts action. Returns a line describing what arrived.
    static func receiveSteps(_ text: String) throws -> String {
        let days = try StepImport.days(from: text)
        if let live {
            live.data.activity = DayActivity.merge(days, into: live.data.activity)
            live.data.activitySynced = Date()
            live.saveNow()
        } else {
            // Not running: change the file, but only one that reads cleanly.
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard let raw = try? Data(contentsOf: fileURL), var saved = try? decoder.decode(AppData.self, from: raw) else {
                throw BackupError.unreadable
            }
            saved.activity = DayActivity.merge(days, into: saved.activity)
            saved.activitySynced = Date()
            write(saved)
        }
        let today = days.first { $0.day == DayActivity.key(Date()) }
        let walks = days.reduce(0) { $0 + $1.walks.count }
        return "\((today?.steps ?? 0).formatted()) steps today, \(walks.counted("walk")) in the last week"
    }

    struct StepDay: Identifiable {
        let id: Int
        let letter: String
        let steps: Int
        let walkMinutes: Int
        let isToday: Bool
    }

    /// Monday to Sunday of this week.
    func stepsThisWeek() -> [StepDay] {
        let cal = weekCalendar
        guard let start = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return (0..<7).compactMap { i in
            guard let day = cal.date(byAdding: .day, value: i, to: start) else { return nil }
            let key = DayActivity.key(day)
            let a = data.activity.first { $0.day == key }
            return StepDay(id: i, letter: letters[i], steps: a?.steps ?? 0, walkMinutes: a?.walkMinutes ?? 0, isToday: cal.isDateInToday(day))
        }
    }

    /// Walks this week, newest first.
    func walksThisWeek() -> [Walk] {
        guard let week = weekCalendar.dateInterval(of: .weekOfYear, for: Date()) else { return [] }
        return data.activity.flatMap { $0.walks }.filter { week.contains($0.start) }.sorted { $0.start > $1.start }
    }

    /// Average steps over the last seven finished days that have data.
    func averageSteps() -> Int? {
        let today = DayActivity.key(Date())
        guard let from = Calendar.current.date(byAdding: .day, value: -7, to: Date()) else { return nil }
        let first = DayActivity.key(from)
        let days = data.activity.filter { $0.day < today && $0.day >= first }
        guard !days.isEmpty else { return nil }
        return days.reduce(0) { $0 + $1.steps } / days.count
    }

    /// Runs the walks shortcut and comes back here.
    func walksShortcutURL() -> URL? {
        var c = URLComponents()
        c.scheme = "shortcuts"
        c.host = "x-callback-url"
        c.path = "/run-shortcut"
        c.queryItems = [
            URLQueryItem(name: "name", value: Store.walksShortcut),
            URLQueryItem(name: "x-success", value: "ironlog://walks-synced"),
        ]
        return c.url
    }

    // MARK: Apple Health through Shortcuts

    func healthShortcutURL(minutes: Int) -> URL? {
        var c = URLComponents()
        c.scheme = "shortcuts"
        c.host = "x-callback-url"
        c.path = "/run-shortcut"
        c.queryItems = [
            URLQueryItem(name: "name", value: data.shortcutName),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: String(minutes)),
            URLQueryItem(name: "x-success", value: "ironlog://health-saved"),
        ]
        return c.url
    }

    // MARK: Backup

    struct ExportFile: Codable {
        var app = "ironlog-ios"
        var exported = Date()
        var history: [HistoryEntry]
        var hidden: Set<String>
        var open: Set<Equipment>
        var overrides: [String: Prescription]
        var notes: [String: String]? = nil
        var videoOverrides: [String: String]? = nil
        var weighIns: [WeighIn]? = nil
        var activity: [DayActivity]? = nil

        init(_ data: AppData) {
            history = data.history
            hidden = data.hidden
            open = data.open
            overrides = data.overrides
            notes = data.notes
            videoOverrides = data.videoOverrides
            weighIns = data.weighIns
            activity = data.activity
        }
    }

    func exportFileURL() -> URL? {
        let file = ExportFile(data)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let raw = try? encoder.encode(file) else { return nil }
        let stamp = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ironlog-backup-\(stamp).json")
        do {
            try raw.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    enum ImportError: LocalizedError {
        case unreadable
        var errorDescription: String? { "That file isn't an Ironlog backup." }
    }

    /// Imports either a backup from this app or one exported from the web version.
    /// Returns how many workouts were added.
    func importBackup(_ raw: Data) throws -> Int {
        let existing = Set(data.history.map { $0.id })
        var added: [HistoryEntry] = []

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let native = try? decoder.decode(ExportFile.self, from: raw), native.app == "ironlog-ios" {
            added = native.history.filter { !existing.contains($0.id) }
            data.hidden.formUnion(native.hidden)
            for (k, v) in native.overrides where data.overrides[k] == nil { data.overrides[k] = v }
            for (k, v) in native.notes ?? [:] where data.notes[k] == nil { data.notes[k] = v }
            for (k, v) in native.videoOverrides ?? [:] where data.videoOverrides[k] == nil { data.videoOverrides[k] = v }
            // What's already on the phone wins for a day both have.
            let weighed = Set(data.weighIns.map { DayActivity.key($0.date) })
            data.weighIns = (data.weighIns + (native.weighIns ?? []).filter { !weighed.contains(DayActivity.key($0.date)) })
                .sorted { $0.date > $1.date }
            let walked = Set(data.activity.map { $0.day })
            data.activity = (data.activity + (native.activity ?? []).filter { !walked.contains($0.day) })
                .sorted { $0.day > $1.day }
        } else {
            guard let obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  (obj["app"] as? String) == "ironlog",
                  let history = obj["history"] as? [[String: Any]]
            else { throw ImportError.unreadable }

            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let iso = ISO8601DateFormatter()

            for h in history {
                guard let id = h["id"] as? String, !existing.contains(id),
                      let dateText = h["date"] as? String,
                      let date = isoFrac.date(from: dateText) ?? iso.date(from: dateText),
                      let day = h["day"] as? String, let routine = RoutineID(rawValue: day)
                else { continue }
                let duration = ((h["dur"] as? Double) ?? 0) / 1000
                let rawItems = h["items"] as? [[String: Any]] ?? []
                let items: [HistoryItem] = rawItems.compactMap { it in
                    guard let exID = it["ex"] as? String else { return nil }
                    let rawSets = it["sets"] as? [[String: Any]] ?? []
                    let sets: [HistorySet] = rawSets.compactMap { s in
                        guard (s["done"] as? Bool) == true else { return nil }
                        let w = Double("\(s["w"] ?? "")") ?? 0
                        let r = Int("\(s["r"] ?? "")") ?? 0
                        return HistorySet(weight: w, reps: r)
                    }
                    if sets.isEmpty { return nil }
                    let name = (it["name"] as? String) ?? Library.byID[exID]?.name ?? exID
                    return HistoryItem(exerciseID: exID, name: name, sets: sets)
                }
                if !items.isEmpty {
                    added.append(HistoryEntry(id: id, date: date, routine: routine, duration: duration, items: items))
                }
            }
            if let banned = obj["banned"] as? [String] {
                data.hidden.formUnion(banned.filter { Library.byID[$0] != nil })
            }
        }

        data.history = (data.history + added).sorted { $0.date > $1.date }
        syncWidget()
        return added.count
    }
}
