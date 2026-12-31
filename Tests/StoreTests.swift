import XCTest
@testable import Ironlog

/// Progression, saving and loading.
@MainActor
final class StoreTests: XCTestCase {
    private func workout(_ exercise: String, sets: Int, weight: Double, reps: Int, daysAgo: Int = 2) -> HistoryEntry {
        HistoryEntry(id: UUID().uuidString, date: Date().addingTimeInterval(-Double(daysAgo) * 86_400), routine: .fullA, duration: 2400,
                     items: [HistoryItem(exerciseID: exercise, name: Library.byID[exercise]!.name,
                                         sets: Array(repeating: HistorySet(weight: weight, reps: reps), count: sets))])
    }

    private func store(_ level: Intensity, _ history: [HistoryEntry]) -> Store {
        var d = AppData()
        d.plan = Plan(program: .fullBody, days: 3, intensity: level)
        d.history = history
        return Store(data: d)
    }

    // MARK: Moving up

    func testHittingTheTopOfTheRangeMovesYouUp() {
        let s = store(.normal, [workout("legpress", sets: 3, weight: 200, reps: 12)])
        XCTAssertEqual(s.suggestion("legpress")?.nextWeight, 210)
    }

    func testMissingRepsOrSetsDoesNot() {
        XCTAssertNil(store(.normal, [workout("legpress", sets: 3, weight: 200, reps: 11)]).suggestion("legpress")?.nextWeight)
        XCTAssertNil(store(.normal, [workout("legpress", sets: 2, weight: 200, reps: 12)]).suggestion("legpress")?.nextWeight)
    }

    /// Fixed in 0.12: a session finished on Normal lost its move-up after switching to Max.
    func testSwitchingToMaxKeepsAnEarnedMoveUp() {
        let s = store(.max, [workout("legpress", sets: 3, weight: 200, reps: 12)])
        XCTAssertEqual(s.suggestion("legpress")?.nextWeight, 210)
    }

    func testStallPromptAfterSixSessions() {
        let same = (1...6).map { workout("legpress", sets: 3, weight: 200, reps: 9, daysAgo: $0 * 2) }
        XCTAssertEqual(store(.normal, same).stallPrompts().first?.next, 210)
        XCTAssertTrue(store(.normal, Array(same.prefix(5))).stallPrompts().isEmpty)
    }

    // MARK: Workouts

    func testSwappingKeepsAnAccessoryAnAccessory() {
        var d = AppData()
        d.plan = Plan(program: .upperLower, days: 4, intensity: .max)
        d.selectedRoutine = .upperB
        let s = Store(data: d)
        s.startWorkout()
        s.swap(7, to: "db_fly")
        XCTAssertEqual(s.data.session?.items[7].sets.count, 3)
    }

    func testTakenEquipmentSwapsUnstartedExercises() {
        let s = store(.high, [])
        s.startWorkout()
        s.toggleEquipment(.legPress)
        let first = s.data.session?.items[0]
        XCTAssertEqual(first?.exerciseID, "smith_squat")
        XCTAssertEqual(first?.sets.count, 3)
    }

    // MARK: Loading

    func testSaveFromBeforePlansStillLoads() throws {
        let old = #"{"open":["dumbbells","smith"],"history":[],"hidden":["db_fly"],"weeklyTarget":4}"#
        let d = try JSONDecoder().decode(AppData.self, from: Data(old.utf8))
        XCTAssertEqual(d.plan, Plan(program: .upperLower, days: 4))
        XCTAssertEqual(d.hidden, ["db_fly"])
        XCTAssertTrue(d.open.contains(.preacher), "equipment added since starts out open")
        XCTAssertFalse(d.open.contains(.cable), "equipment marked taken stays taken")
        XCTAssertTrue(d.weighIns.isEmpty)
    }

    func testSaveRoundTrip() throws {
        var d = AppData()
        d.plan = Plan(program: .fullBody, days: 3, weekdays: [2, 4, 6], focus: ["chest": .grow], intensity: .high)
        d.weighIns = [WeighIn(date: Date(timeIntervalSince1970: 1_790_000_000), pounds: 150.4)]
        d.activity = [DayActivity(day: "2026-12-30", steps: 5000, walks: [Walk(start: Date(timeIntervalSince1970: 1_790_000_000), minutes: 22, steps: 2300)])]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(AppData.self, from: encoder.encode(d))
        XCTAssertEqual(back.plan, d.plan)
        XCTAssertEqual(back.weighIns, d.weighIns)
        XCTAssertEqual(back.activity, d.activity)
    }

    func testBackupBringsBackWorkoutsWeightAndWalks() throws {
        let source = store(.normal, [workout("legpress", sets: 3, weight: 200, reps: 12)])
        source.logWeight(150)
        source.data.activity = [DayActivity(day: "2026-01-02", steps: 4000, walks: [])]
        let file = try Data(contentsOf: XCTUnwrap(source.exportFileURL()))

        let target = Store(data: AppData())
        XCTAssertEqual(try target.importBackup(file), 1)
        XCTAssertEqual(target.data.weighIns.map { $0.pounds }, [150])
        XCTAssertEqual(target.data.activity.first?.steps, 4000)
        XCTAssertEqual(try target.importBackup(file), 0, "importing twice adds nothing")
        XCTAssertEqual(target.data.weighIns.count, 1)
        XCTAssertEqual(target.data.activity.count, 1)
    }
}
