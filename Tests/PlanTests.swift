import XCTest
@testable import Ironlog

/// The plan math: what each program, day count and intensity actually gives you.
@MainActor
final class PlanTests: XCTestCase {
    /// Every library program at every day count it offers.
    private var plans: [Plan] {
        ProgramID.library.flatMap { p in p.dayOptions.map { Plan.standard(p, days: $0) } }
    }

    private func label(_ p: Plan) -> String { "\(p.name) \(p.intensity.name)" }

    private func store(_ plan: Plan) -> Store {
        var d = AppData()
        d.plan = plan
        return Store(data: d)
    }

    // MARK: Routines

    func testEveryRoutineHasSixSevenThenEightExercises() {
        for r in RoutineID.allCases {
            XCTAssertEqual(r.active(.normal).count, 6, r.title)
            XCTAssertEqual(r.active(.high).count, 7, r.title)
            XCTAssertEqual(r.active(.max).count, 8, r.title)
            XCTAssertEqual(Array(r.active(.normal).prefix(3)), [0, 1, 2], "\(r.title) drops a main lift")
        }
    }

    func testEverySlotListsRealExercises() {
        for r in RoutineID.allCases {
            for slot in r.slots {
                XCTAssertFalse(slot.candidates.isEmpty, "\(r.title) \(slot.label)")
                for id in slot.candidates { XCTAssertNotNil(Library.byID[id], "\(r.title) \(slot.label): \(id)") }
            }
        }
    }

    func testLineupsFillEverySlotWithoutRepeats() {
        for r in RoutineID.allCases {
            for level in Intensity.allCases {
                let picks = Generator.plan(for: r, open: Set(Equipment.allCases), level: level).compactMap { $0?.id }
                XCTAssertEqual(picks.count, level.exercises, "\(r.title) \(level.name)")
                XCTAssertEqual(Set(picks).count, picks.count, "\(r.title) \(level.name) repeats an exercise")
            }
        }
    }

    func testSupersetsNeedBothHalves() {
        for r in RoutineID.allCases {
            for level in Intensity.allCases {
                for i in r.active(level) where r.pairs(i, level) {
                    XCTAssertTrue(r.active(level).contains(i + 1), "\(r.title) \(level.name) slot \(i)")
                }
            }
        }
    }

    // MARK: Rotation

    func testRotationMatchesDaysAndWraps() {
        for p in plans where p.program != .lowerFocus || p.days == 4 {
            XCTAssertEqual(p.rotation.count, p.days, label(p))
        }
        for p in plans {
            let r = p.rotation
            XCTAssertEqual(p.next(after: nil), r[0], label(p))
            XCTAssertEqual(p.next(after: r[r.count - 1]), r[0], label(p))
            for i in 0..<(r.count - 1) { XCTAssertEqual(p.next(after: r[i]), r[i + 1], label(p)) }
        }
    }

    func testSwitchingPlansStartsTheNewRotation() {
        XCTAssertEqual(Plan.standard(.fullBody, days: 3).next(after: .upperA), .fullA)
    }

    // MARK: Sets and rest

    func testFocusAndIntensitySets() {
        var p = Plan(program: .fullBody, days: 3)
        XCTAssertEqual(p.sets(3, for: .chest), 3)
        p.focus = ["chest": .grow, "quads": .light]
        XCTAssertEqual(p.sets(3, for: .chest), 4)
        XCTAssertEqual(p.sets(3, for: .quads), 2)
        XCTAssertEqual(p.with(.max).sets(3, for: .chest, main: true), 5)
        XCTAssertEqual(p.with(.max).sets(3, for: .chest, main: false), 4)
        XCTAssertEqual(p.sets(1, for: .quads), 2, "never under 2")
        XCTAssertEqual(p.with(.max).sets(8, for: .chest, main: true), 6, "never over 6")
    }

    func testRest() {
        XCTAssertEqual(Intensity.normal.rest(90, main: true), 75)
        XCTAssertEqual(Intensity.normal.rest(60, main: false), 45)
        XCTAssertEqual(Intensity.normal.rest(30, main: false), 30, "never cut below the floor")
        XCTAssertEqual(Intensity.normal.rest(65, main: true), 60)
        XCTAssertEqual(Intensity.high.rest(90, main: true), 90)
        XCTAssertEqual(Intensity.max.rest(90, main: true), 105)
    }

    /// The plan screen's weekly sets have to match the sets a real workout loads.
    func testWorkoutsLoadTheSetsThePlanPromises() {
        for base in plans {
            for level in Intensity.allCases {
                let plan = base.with(level)
                let s = store(plan)
                var loaded: [Muscle: Int] = [:]
                for r in plan.rotation {
                    s.data.selectedRoutine = r
                    s.startWorkout()
                    for item in s.data.session?.items ?? [] {
                        guard let id = item.exerciseID, let m = Library.muscleByID[id] else { return XCTFail("\(label(plan)) \(r.title) has an empty slot") }
                        loaded[m, default: 0] += item.sets.count
                    }
                    s.discard()
                }
                XCTAssertEqual(loaded, s.weeklySets(for: plan), label(plan))
            }
        }
    }

    /// Fixed in 0.12: on Max, accessories like Upper B's chest fly were treated as main lifts.
    func testMaxAddsSetsToTheFirstThreeLiftsOnly() {
        let s = store(Plan(program: .upperLower, days: 4, intensity: .max))
        for r in RoutineID.allCases where r != .arms {
            let picks = s.plan(r)
            for (i, ex) in picks.enumerated() {
                guard let ex else { continue }
                XCTAssertEqual(s.prescription(ex.id, routine: r, slot: i).sets, i < 3 ? 4 : 3, "\(r.title) \(ex.name)")
                XCTAssertEqual(s.prescription(ex.id, routine: r).sets, i < 3 ? 4 : 3, "\(r.title) \(ex.name), slot worked out")
            }
        }
    }

    func testHeavyDaysOnlyChangeTheFirstTwoLifts() {
        let s = store(Plan(program: .powerSize, days: 4, intensity: .high))
        let a = s.plan(.upperA).compactMap { $0 }
        XCTAssertEqual(s.prescription(a[0].id, routine: .upperA).high, 6)
        XCTAssertEqual(s.prescription(a[1].id, routine: .upperA).rest, 120)
        XCTAssertEqual(s.prescription(a[2].id, routine: .upperA).high, 12)
        let b = s.plan(.upperB).compactMap { $0 }
        XCTAssertGreaterThan(s.prescription(b[0].id, routine: .upperB).high, 6)
    }

    // MARK: Results

    func testBalancedPlansTrainEveryMuscle() {
        for p in plans where p.days >= 3 {
            for level in Intensity.allCases {
                let sets = store(p).weeklySets(for: p.with(level))
                for m in Muscle.allCases { XCTAssertGreaterThan(sets[m] ?? 0, 0, "\(label(p.with(level))): \(m.name)") }
            }
        }
    }

    func testFullBodyNormalWeek() {
        let p = Plan.standard(.fullBody, days: 3)
        let sets = store(p).weeklySets(for: p)
        XCTAssertEqual(sets, [.chest: 9, .back: 9, .quads: 9, .hams: 9, .shoulders: 6, .biceps: 3, .triceps: 3, .calves: 3, .abs: 3])
    }

    /// Two days can't fit nine muscles into six slots. The plan screen says so; abs are what gives.
    func testTwoDayNormalOnlySkipsAbs() {
        let p = Plan.standard(.fullBody, days: 2)
        let sets = store(p).weeklySets(for: p)
        XCTAssertEqual(Muscle.allCases.filter { (sets[$0] ?? 0) == 0 }, [.abs])
    }

    func testSessionLengths() {
        let expected: [Intensity: ClosedRange<Int>] = [.normal: 30...40, .high: 40...50, .max: 55...70]
        for (program, days) in [(ProgramID.fullBody, 3), (.upperLower, 4), (.ppl, 3)] {
            let p = Plan.standard(program, days: days)
            let s = store(p)
            for level in Intensity.allCases {
                for r in p.rotation {
                    let m = s.estimatedMinutes(r, plan: p.with(level))
                    XCTAssertTrue(expected[level]!.contains(m), "\(r.title) \(level.name): \(m) min")
                }
            }
        }
    }

    func testLongerLevelsNeverGetShorter() {
        for p in plans {
            let s = store(p)
            for r in p.rotation {
                let m = Intensity.allCases.map { s.estimatedMinutes(r, plan: p.with($0)) }
                XCTAssertEqual(m, m.sorted(), "\(label(p)) \(r.title)")
            }
        }
    }
}
