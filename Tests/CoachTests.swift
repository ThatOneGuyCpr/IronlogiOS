import XCTest
@testable import Ironlog

/// Estimated max, plateaus, light weeks and the two-week check-in.
@MainActor
final class CoachTests: XCTestCase {
    private let now = Date()

    private func entry(_ daysAgo: Double, _ items: [(String, Double, [Int])], light: Bool = false, level: Intensity? = nil) -> HistoryEntry {
        HistoryEntry(id: UUID().uuidString, date: now.addingTimeInterval(-daysAgo * 86_400), routine: .fullA, duration: 2400,
                     items: items.map { id, w, reps in
                         HistoryItem(exerciseID: id, name: id, sets: reps.map { HistorySet(weight: w, reps: $0) })
                     },
                     light: light ? true : nil, level: level)
    }

    private func store(_ history: [HistoryEntry], _ level: Intensity = .normal) -> Store {
        var d = AppData()
        d.plan = Plan(program: .fullBody, days: 3, intensity: level)
        d.history = history.sorted { $0.date > $1.date }
        return Store(data: d)
    }

    // MARK: Estimates

    func testOneRepMax() {
        XCTAssertEqual(OneRepMax.estimate(HistorySet(weight: 200, reps: 1)), 200)
        XCTAssertEqual(OneRepMax.estimate(HistorySet(weight: 200, reps: 9)), 260, accuracy: 0.01)
        XCTAssertEqual(OneRepMax.estimate(HistorySet(weight: 200, reps: 0)), 0)
        XCTAssertEqual(OneRepMax.reps(at: 200, max: 260), 9, accuracy: 0.01)
    }

    func testBestSetIsNotAlwaysTheHeaviest() {
        let s = LiftSession(id: "a", date: now, routine: .fullA,
                            sets: [HistorySet(weight: 100, reps: 3), HistorySet(weight: 90, reps: 12)], light: false)
        XCTAssertEqual(s.best?.weight, 90)
        XCTAssertEqual(s.top, 100)
    }

    func testLighterStepsMatchTheEquipment() {
        XCTAssertEqual(LiftMath.lighter(200, step: 10), 180)
        XCTAssertEqual(LiftMath.lighter(45, step: 5), 40)
        XCTAssertEqual(LiftMath.lighter(25, step: 5), 20)
        XCTAssertNil(LiftMath.lighter(15, step: 5), "a third off is too much")
    }

    // MARK: Plateaus

    func testFlatRepsNearTheTopSuggestsMovingUp() {
        let p = store((1...6).map { entry(Double($0) * 5, [("legpress", 200, [10, 10, 10])]) }).stallPrompts().first
        XCTAssertEqual(p?.kind, .moveUp)
        XCTAssertEqual(p?.next, 210)
        XCTAssertEqual(p?.sessions, 6)
    }

    func testFlatRepsAtTheBottomSuggestsDroppingBack() {
        let p = store((1...6).map { entry(Double($0) * 5, [("legpress", 200, [8, 7, 6])]) }).stallPrompts().first
        XCTAssertEqual(p?.kind, .lighter)
        XCTAssertEqual(p?.next, 180)
    }

    func testBigDumbbellJumpsAskForReps() {
        let s = store((1...6).map { entry(Double($0) * 5, [("db_lat_raise", 15, [14, 13, 12])]) })
        let p = s.stallPrompts().first
        XCTAssertEqual(p?.kind, .moreReps)
        s.acceptStall(p!)
        XCTAssertNil(s.data.pendingWeight["db_lat_raise"])
        XCTAssertTrue(s.stallPrompts().isEmpty, "asks again after three more sessions")
    }

    func testClimbingRepsIsNotAPlateau() {
        let s = store((1...8).map { entry(Double($0) * 5, [("legpress", 200, [12 - $0 / 2, 9, 8])]) })
        XCTAssertTrue(s.stallPrompts().isEmpty)
    }

    func testDroppingBackLoadsTheLighterWeight() {
        let s = store((1...6).map { entry(Double($0) * 5, [("legpress", 200, [8, 7, 6])]) })
        s.acceptStall(s.stallPrompts()[0])
        XCTAssertEqual(s.buildSets("legpress").map { $0.weight }, ["180", "180", "180"])
        XCTAssertTrue(s.stallPrompts().isEmpty)
    }

    // MARK: Light week

    private var tiredHistory: [HistoryEntry] {
        (1...6).map { entry(Double($0) * 4, [("legpress", 200, [8, 7, 6]), ("db_bench", 60, [8, 8, 7]), ("cable_row", 120, [8, 8, 8])]) }
    }

    func testSeveralStalledLiftsSuggestALightWeek() {
        let s = store(tiredHistory)
        XCTAssertEqual(Set(s.tiredLifts().map { $0.id }), ["legpress", "db_bench", "cable_row"])
        s.snoozeLightWeek()
        XCTAssertTrue(s.tiredLifts().isEmpty)
    }

    func testTwoStalledLiftsDoNot() {
        XCTAssertTrue(store((1...6).map { entry(Double($0) * 4, [("legpress", 200, [8, 7, 6]), ("db_bench", 60, [8, 8, 7])]) }).tiredLifts().isEmpty)
    }

    func testSlipping() {
        func s(_ days: Double, _ w: Double, _ r: Int) -> LiftSession {
            LiftSession(id: "\(days)", date: now.addingTimeInterval(-days * 86_400), routine: .fullA, sets: [HistorySet(weight: w, reps: r)], light: false)
        }
        XCTAssertTrue(LiftMath.slipping([s(1, 180, 8), s(5, 180, 9), s(9, 200, 10), s(13, 200, 9)]))
        XCTAssertFalse(LiftMath.slipping([s(1, 210, 6), s(5, 210, 6), s(9, 200, 12), s(13, 200, 12)]), "fewer reps after moving up is expected")
        XCTAssertFalse(LiftMath.slipping([s(1, 180, 8), s(5, 200, 10), s(9, 200, 10), s(13, 200, 9)]), "one bad day")
    }

    func testLightWeekCutsSetsAndWeightThenPicksUpWhereYouLeftOff() {
        let s = store([entry(3, [("legpress", 200, [12, 12, 12])])])
        XCTAssertEqual(s.suggestion("legpress")?.nextWeight, 210)
        s.startLightWeek()
        XCTAssertTrue(s.isLightWeek)
        XCTAssertNil(s.nudgeWeight("legpress"))

        s.data.selectedRoutine = .fullA
        s.startWorkout()
        let item = s.data.session?.items.first { $0.exerciseID == "legpress" }
        XCTAssertEqual(item?.sets.map { $0.weight }, ["180", "180"])
        for j in 0..<2 { s.toggleSet(0, j) }
        s.finishWorkout()
        XCTAssertEqual(s.data.history.first?.light, true)
        XCTAssertEqual(s.data.history.first?.level, .normal)

        s.endLightWeek()
        XCTAssertEqual(s.buildSets("legpress", routine: .fullA, slot: 0).map { $0.weight }, ["210", "210", "210"])
        XCTAssertEqual(s.sessions(of: "legpress").count, 1)
        XCTAssertEqual(s.sessions(of: "legpress", includeLight: true).count, 2)
    }

    func testLightWeekLeavesPlanPreviewsAlone() {
        let s = store([])
        let before = s.estimatedMinutes(.fullA, plan: s.data.plan)
        s.startLightWeek()
        XCTAssertEqual(s.estimatedMinutes(.fullA, plan: s.data.plan), before)
        XCTAssertLessThan(s.estimatedMinutes(.fullA), before)
    }

    // MARK: Check-in

    /// Three lifts, twice before the two-week window and every other workout inside it.
    private func block(_ was: Int, _ now: Int, level: Intensity, workouts: Int = 6) -> [HistoryEntry] {
        func items(_ r: Int) -> [(String, Double, [Int])] {
            [("legpress", 200, [r, r]), ("db_bench", 60, [r, r]), ("cable_row", 120, [r, r])]
        }
        return [entry(20, items(was), level: level), entry(17, items(was), level: level)]
            + (0..<workouts).map { entry(Double($0) * 2 + 0.5, $0 % 2 == 0 ? items(now) : [("plank", 0, [40])], level: level) }
    }

    func testClimbingMeansStay() {
        let c = store(block(9, 11, level: .max), .max).checkIn()
        XCTAssertEqual(c?.suggested, .max)
        XCTAssertEqual(c?.up, 3)
        XCTAssertEqual(c?.workouts, 6)
        XCTAssertEqual(c?.planned, 6)
    }

    func testStallingOnMaxStepsDown() {
        XCTAssertEqual(store(block(9, 9, level: .max), .max).checkIn()?.suggested, .high)
    }

    func testFlatOnNormalStepsUp() {
        XCTAssertEqual(store(block(9, 9, level: .normal)).checkIn()?.suggested, .high)
    }

    func testMissedWorkoutsStepDownButNeverUp() {
        XCTAssertEqual(store(block(9, 11, level: .max, workouts: 3), .max).checkIn()?.suggested, .high)
        XCTAssertEqual(store(block(9, 9, level: .normal, workouts: 3)).checkIn()?.suggested, .normal)
    }

    func testCheckInWaitsTwoWeeksAndNeedsHistory() {
        let s = store(block(9, 9, level: .max), .max)
        s.answerCheckIn(.high)
        XCTAssertEqual(s.data.plan.intensity, .high)
        XCTAssertNil(s.checkIn())
        XCTAssertNil(store((0..<6).map { entry(Double($0) * 2, [("legpress", 200, [9])]) }).checkIn(), "nothing to compare with")
    }

    func testCheckInUsesWhatYouMostlyTrainedOn() {
        XCTAssertEqual(store(block(9, 11, level: .high), .normal).checkIn()?.level, .high)
    }

    // MARK: Saving

    func testNewFieldsSurviveASave() throws {
        let s = store([entry(1, [("legpress", 200, [10])], light: true, level: .max)])
        s.startLightWeek()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(AppData.self, from: encoder.encode(s.data))
        XCTAssertEqual(back.history.first?.light, true)
        XCTAssertEqual(back.history.first?.level, .max)
        XCTAssertNotNil(back.lightUntil)
    }
}
