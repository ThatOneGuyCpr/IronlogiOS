import Foundation

// Exercise history, estimated one-rep max, plateaus, light weeks and the two-week check-in.
// Views are in CoachViews.swift.

// MARK: - One-rep max

/// Epley: weight × (1 + reps / 30). Close for sets of about 12 or fewer, rough above that.
enum OneRepMax {
    static let trusted = 12

    static func estimate(_ s: HistorySet) -> Double {
        guard s.weight > 0, s.reps > 0 else { return 0 }
        return s.reps == 1 ? s.weight : s.weight * (1 + Double(s.reps) / 30)
    }

    /// About how many reps that max allows at a weight.
    static func reps(at weight: Double, max: Double) -> Double {
        weight > 0 ? 30 * (max / weight - 1) : 0
    }
}

// MARK: - One exercise, one workout

struct LiftSession: Identifiable, Equatable {
    /// The workout's ID.
    let id: String
    let date: Date
    let routine: RoutineID
    let sets: [HistorySet]
    let light: Bool

    var top: Double { sets.map { $0.weight }.max() ?? 0 }
    var repsAtTop: Int { sets.filter { $0.weight == top }.reduce(0) { $0 + $1.reps } }
    var mostReps: Int { sets.map { $0.reps }.max() ?? 0 }
    /// The set with the highest estimate, or the most reps when there's no weight.
    var best: HistorySet? {
        sets.max { top > 0 ? OneRepMax.estimate($0) < OneRepMax.estimate($1) : $0.reps < $1.reps }
    }
    var oneRepMax: Double { best.map { OneRepMax.estimate($0) } ?? 0 }
    /// What to compare between sessions: estimated max, or reps for bodyweight work.
    var score: Double { top > 0 ? oneRepMax : Double(mostReps) }
}

enum LiftMath {
    /// Sessions in a row at one weight before calling it a plateau.
    static let plateau = 6

    /// How many sessions the lift has been stuck, counting the last one that improved.
    /// Only looks at the current run at one top weight, and more total reps at that weight counts as
    /// improving. `sessions` is newest first.
    static func stuckFor(_ sessions: [LiftSession]) -> Int {
        guard let top = sessions.first?.top, top > 0 else { return 0 }
        let run = Array(sessions.prefix { $0.top == top }.reversed())
        var best = 0
        var lastGain = 0
        for (i, s) in run.enumerated() where i == 0 || s.repsAtTop > best {
            best = s.repsAtTop
            lastGain = i
        }
        return run.count - lastGain
    }

    /// Two sessions in a row at least 7% under the best of the six weeks before, with no heavier weight to explain it.
    static func slipping(_ sessions: [LiftSession]) -> Bool {
        guard sessions.count >= 4, let newest = sessions.first, newest.top > 0 else { return false }
        let recent = sessions.prefix(2)
        let before = sessions.dropFirst(2).filter { newest.date.timeIntervalSince($0.date) <= 42 * 86_400 }
        guard before.count >= 2, let best = before.map({ $0.score }).max(), let top = before.map({ $0.top }).max() else { return false }
        return recent.allSatisfy { $0.score <= best * 0.93 && $0.top <= top }
    }

    enum Change { case up, flat, down }

    static func change(from before: [LiftSession], to after: [LiftSession]) -> Change? {
        guard let weighted = after.first.map({ $0.top > 0 }) else { return nil }
        let a = after.filter { ($0.top > 0) == weighted }
        let b = before.filter { ($0.top > 0) == weighted }
        guard let was = b.map({ $0.score }).max(), was > 0, let now = a.map({ $0.score }).max() else { return nil }
        let heavier = (a.map { $0.top }.max() ?? 0) > (b.map { $0.top }.max() ?? 0)
        if heavier || now > was * 1.005 { return .up }
        return now < was * 0.95 ? .down : .flat
    }

    /// About 10% lighter, on a weight the equipment has. nil when that's too big a drop (light dumbbells).
    static func lighter(_ weight: Double, step: Double) -> Double? {
        let target = (weight * 0.9 / step).rounded() * step
        let w = target < weight ? target : weight - step
        return w >= weight * 0.8 ? w : nil
    }
}

// MARK: - Store

extension Store {
    // MARK: History of an exercise

    /// Newest first.
    func sessions(of id: String, includeLight: Bool = false) -> [LiftSession] {
        data.history.compactMap { e in
            let light = e.light == true
            guard includeLight || !light, let item = e.items.first(where: { $0.exerciseID == id }), !item.sets.isEmpty else { return nil }
            return LiftSession(id: e.id, date: e.date, routine: e.routine, sets: item.sets, light: light)
        }
    }

    /// Everything you've logged, most recent first.
    func loggedExercises() -> [Exercise] {
        var seen = Set<String>()
        return data.history.flatMap { $0.items }.compactMap { item in
            seen.insert(item.exerciseID).inserted ? Library.byID[item.exerciseID] : nil
        }
    }

    // MARK: Plateaus

    struct StallPrompt: Identifiable {
        enum Kind {
            /// Strong enough for the next weight.
            case moveUp
            /// The next weight would land under the rep range: drop back and build up again.
            case lighter
            /// The next weight is too big a jump and there's nothing useful below: earn it with reps.
            case moreReps
        }

        let id: String
        let name: String
        let weight: Double
        let sessions: Int
        /// The weight to load next, or the one to work toward for `moreReps`.
        let next: Double
        let kind: Kind
        /// Top of the rep range.
        let reps: Int
    }

    /// Exercises stuck at the same weight and reps for `threshold` sessions in a row.
    func stallPrompts(threshold: Int = LiftMath.plateau) -> [StallPrompt] {
        guard !isLightWeek else { return [] }
        return loggedExercises().compactMap { ex in
            guard !ex.timed, data.pendingWeight[ex.id] == nil else { return nil }
            let all = sessions(of: ex.id)
            let stuck = LiftMath.stuckFor(all)
            guard stuck >= threshold, all.count >= (data.snoozed[ex.id] ?? 0), let last = all.first else { return nil }
            let p = basePrescription(ex.id)
            let up = last.top + ex.increment
            var kind = StallPrompt.Kind.moveUp
            var next = up
            // Reps may dip at first, so one under the range still counts as ready.
            let ready = ex.bodyweight ? last.mostReps >= p.high : OneRepMax.reps(at: up, max: last.oneRepMax) >= Double(p.low - 1)
            if !ready {
                if !ex.bodyweight, let down = LiftMath.lighter(last.top, step: ex.increment) {
                    kind = .lighter
                    next = down
                } else {
                    kind = .moreReps
                }
            }
            return StallPrompt(id: ex.id, name: ex.name, weight: last.top, sessions: stuck, next: next, kind: kind, reps: p.high)
        }
    }

    func acceptStall(_ p: StallPrompt) {
        guard p.kind != .moreReps else { return snoozeStall(p) }
        data.pendingWeight[p.id] = p.next
        syncWidget()
    }

    func snoozeStall(_ p: StallPrompt) {
        data.snoozed[p.id] = sessions(of: p.id).count + 3
        syncWidget()
    }

    // MARK: Light week

    var isLightWeek: Bool { isLight(at: Date()) }

    private func isLight(at now: Date) -> Bool {
        data.lightUntil.map { now < $0 } ?? false
    }

    /// Lifts that are stuck or slipping at the same time, when there are enough of them to be about recovery
    /// rather than one exercise. Empty means no prompt.
    func tiredLifts(now: Date = Date()) -> [Exercise] {
        if isLight(at: now) { return [] }
        if let s = data.lightSnoozed, now < s { return [] }
        // Give a light week four weeks to show up in the numbers before suggesting another.
        if let last = data.lightUntil, now.timeIntervalSince(last) < 28 * 86_400 { return [] }
        let tired = loggedExercises().filter { ex in
            guard !ex.timed else { return false }
            let all = sessions(of: ex.id)
            guard let last = all.first, now.timeIntervalSince(last.date) <= 14 * 86_400 else { return false }
            return LiftMath.stuckFor(all) >= LiftMath.plateau || LiftMath.slipping(all)
        }
        return tired.count >= 3 ? tired : []
    }

    func startLightWeek(now: Date = Date()) {
        let cal = Calendar.current
        data.lightUntil = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: now))
        syncWidget()
    }

    func endLightWeek() {
        data.lightUntil = Date()
        syncWidget()
    }

    func snoozeLightWeek(now: Date = Date()) {
        data.lightSnoozed = now.addingTimeInterval(14 * 86_400)
    }

    /// A light week's weight, or the same weight when the equipment has nothing close enough below it.
    func lightWeight(_ weight: Double, for id: String) -> Double {
        LiftMath.lighter(weight, step: Library.byID[id]?.increment ?? 5) ?? weight
    }

    // MARK: Two-week check-in

    struct CheckIn: Equatable {
        /// What you mostly trained on.
        let level: Intensity
        let suggested: Intensity
        let up: Int
        let flat: Int
        let down: Int
        let workouts: Int
        let planned: Int
        let minutes: Int
        let reason: String
    }

    /// How the last two weeks went, or nil when it isn't time or there isn't enough to compare.
    func checkIn(now: Date = Date()) -> CheckIn? {
        let twoWeeks: TimeInterval = 14 * 86_400
        if let last = data.intensityChecked, now.timeIntervalSince(last) < twoWeeks { return nil }
        guard !isLight(at: now), tiredLifts(now: now).isEmpty else { return nil }
        let start = now.addingTimeInterval(-twoWeeks)
        let recent = data.history.filter { $0.light != true && $0.date > start && $0.date <= now }
        guard recent.count >= 3 else { return nil }

        var up = 0, flat = 0, down = 0
        for ex in loggedExercises() where !ex.timed {
            let all = sessions(of: ex.id)
            let after = all.filter { $0.date > start && $0.date <= now }
            let before = all.filter { $0.date <= start && start.timeIntervalSince($0.date) <= 42 * 86_400 }
            switch LiftMath.change(from: before, to: after) {
            case .up: up += 1
            case .flat: flat += 1
            case .down: down += 1
            case nil: break
            }
        }
        let total = up + flat + down
        guard total >= 3 else { return nil }

        // Workouts from before 0.13 didn't record their intensity.
        let counts = Dictionary(grouping: recent) { $0.level ?? data.plan.intensity }.mapValues { $0.count }
        let level = Intensity.allCases.max { (counts[$0] ?? 0, $0 == data.plan.intensity ? 1 : 0) < (counts[$1] ?? 0, $1 == data.plan.intensity ? 1 : 0) } ?? data.plan.intensity
        let planned = data.plan.days * 2
        let missed = recent.count * 10 < planned * 7
        let climbing = up * 2 >= total

        var suggested = level
        var reason = ""
        if missed && level != .normal {
            suggested = level == .max ? .high : .normal
            reason = "You missed a few, and shorter workouts are easier to fit in."
        } else if climbing {
            reason = "It's working, so there's no reason to change it."
        } else if level == .max {
            suggested = .high
            reason = "The extra work isn't showing up in your lifts. A little less may help you recover."
        } else if level == .high && down > up {
            suggested = .normal
            reason = "More lifts slipped than climbed. Doing less for two weeks may help you recover."
        } else if level == .normal && !missed && down == 0 {
            suggested = .high
            reason = "You're recovering fine but not moving up much. One more exercise a day may help."
        } else if missed {
            reason = "You missed a few, so give this level a full two weeks first."
        } else {
            reason = "Mixed results. Give it another two weeks before changing anything."
        }
        let minutes = recent.reduce(0) { $0 + $1.minutes } / recent.count
        return CheckIn(level: level, suggested: suggested, up: up, flat: flat, down: down,
                       workouts: recent.count, planned: planned, minutes: minutes, reason: reason)
    }

    func answerCheckIn(_ level: Intensity, now: Date = Date()) {
        setIntensity(level)
        data.intensityChecked = now
    }
}
