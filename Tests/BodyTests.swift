import XCTest
@testable import Ironlog

/// Weight trend, step import and walk detection.
@MainActor
final class BodyTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    private func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    private func weighIns(_ values: [(Int, Double)]) -> [WeighIn] {
        values.map { WeighIn(date: at($0.0, 8, 0), pounds: $0.1) }
    }

    // MARK: Weight

    func testTypedWeights() {
        XCTAssertEqual(WeighIn.parse("150.4"), 150.4)
        XCTAssertEqual(WeighIn.parse(" 150,4 "), 150.4)
        XCTAssertNil(WeighIn.parse(""))
        XCTAssertNil(WeighIn.parse("15"))
        XCTAssertNil(WeighIn.parse("1504"))
    }

    func testTrendIgnoresOneOddDay() {
        let p = WeightMath.points(weighIns([(1, 150), (2, 150), (3, 154), (4, 150)]))
        XCTAssertLessThan(p[2].trend, 151)
        XCTAssertEqual(p[3].trend, 150, accuracy: 0.6)
    }

    func testTrendCatchesUpAfterAGap() {
        let p = WeightMath.points(weighIns([(1, 150), (29, 146)]))
        XCTAssertEqual(p[1].trend, 146, accuracy: 0.2)
    }

    func testWeeklyRate() {
        let steady = (0..<4).map { (1 + $0 * 7, 150 - Double($0)) }
        XCTAssertEqual(try XCTUnwrap(WeightMath.weeklyRate(weighIns(steady))), -1, accuracy: 0.01)
        XCTAssertNil(WeightMath.weeklyRate(weighIns([(1, 150), (9, 149)])), "needs three")
        XCTAssertNil(WeightMath.weeklyRate(weighIns([(1, 150), (2, 149), (3, 148)])), "needs a week")
    }

    func testOneWeighInADay() {
        let s = Store(data: AppData())
        let now = Date()
        s.logWeight(150, on: now)
        s.logWeight(149, on: now)
        XCTAssertEqual(s.data.weighIns.map { $0.pounds }, [149])
        s.logWeight(151, on: now.addingTimeInterval(-3 * 86_400))
        XCTAssertEqual(s.data.weighIns.map { $0.pounds }, [149, 151])
        s.logWeight(152, on: now.addingTimeInterval(-3 * 86_400), replacing: s.data.weighIns[1].id)
        XCTAssertEqual(s.data.weighIns.map { $0.pounds }, [149, 152])
    }

    // MARK: Reading the shortcut's text

    func testReadsShortcutsDates() throws {
        let text = "Dec 30, 2026 at 6:12\u{202F}PM\nDec 30, 2026 at 6:13 PM\n#\nDec 30, 2026 at 6:13\u{202F}PM\nDec 30, 2026 at 6:14 PM\n#\n1,104\n98 count\n#\nMy Apple Watch\nMy Apple Watch\n"
        let s = try StepImport.parse(text, calendar: cal)
        XCTAssertEqual(s.map { $0.steps }, [1104, 98])
        XCTAssertEqual(s[0].start, at(30, 18, 12))
        XCTAssertEqual(s[1].end, at(30, 18, 14))
    }

    func testReadsISODates() throws {
        let s = try StepImport.parse("2026-12-30T18:12:05-05:00\n#\n2026-12-30T18:13:05-05:00\n#\n40\n#\niPhone", calendar: cal)
        XCTAssertEqual(s.first?.start, at(30, 18, 12, 5))
    }

    func testExplainsWhatWentWrong() {
        func problem(_ text: String) -> StepImport.Problem? {
            do { _ = try StepImport.parse(text, calendar: cal); return nil } catch { return error as? StepImport.Problem }
        }
        XCTAssertEqual(problem("#\n#\n#\n"), .empty)
        XCTAssertEqual(problem("Dec 30, 2026 at 6:12 PM\n#\n40"), .sections(2))
        XCTAssertEqual(problem("Dec 30, 2026 at 6:12 PM\n#\nDec 30, 2026 at 6:13 PM\n#\n40\n41\n#\niPhone"),
                       .uneven(starts: 1, ends: 1, values: 2, sources: 1))
        XCTAssertEqual(problem("40\n#\n41\n#\n42\n#\n43"), .unreadable("40"))
    }

    // MARK: Counting

    private func minutes(_ day: Int, _ hour: Int, _ from: Int, _ count: Int, _ steps: Double, _ source: String) -> [StepImport.Sample] {
        (0..<count).map { i in
            let start = at(day, hour, from).addingTimeInterval(Double(i) * 60)
            return StepImport.Sample(start: start, end: start.addingTimeInterval(60), steps: steps, source: source)
        }
    }

    func testWatchAndPhoneStepsCountOnce() {
        let watch = minutes(30, 18, 0, 10, 100, "My Apple Watch")
        let phone = minutes(30, 18, 0, 10, 97, "My iPhone") + minutes(30, 9, 0, 5, 50, "My iPhone")
        let day = StepImport.summarize(phone + watch, calendar: cal)
        XCTAssertEqual(day.first?.steps, 1250, "the Watch's 1,000 plus the phone's 250 while the Watch was off")
    }

    func testFindsAWalkAcrossAShortStop() {
        let walk = minutes(30, 18, 0, 9, 105, "Watch") + minutes(30, 18, 11, 12, 105, "Watch")
        let w = StepImport.walks(in: walk)
        XCTAssertEqual(w.count, 1)
        XCTAssertEqual(w.first?.minutes, 23)
        XCTAssertEqual(w.first?.start, at(30, 18, 0))
        XCTAssertEqual(w.first?.steps, 2205)
    }

    func testPotteringAroundIsNotAWalk() {
        XCTAssertTrue(StepImport.walks(in: minutes(30, 12, 0, 40, 25, "Watch")).isEmpty, "slow steps all lunch")
        XCTAssertTrue(StepImport.walks(in: minutes(30, 12, 0, 8, 110, "Watch")).isEmpty, "too short")
    }

    func testALongPauseSplitsWalks() {
        let two = minutes(30, 8, 0, 12, 100, "Watch") + minutes(30, 8, 20, 15, 100, "Watch")
        XCTAssertEqual(StepImport.walks(in: two).map { $0.minutes }, [12, 15])
    }

    func testOneLongSampleStillReadsAsAWalk() {
        let s = StepImport.Sample(start: at(30, 18, 0), end: at(30, 18, 20), steps: 2100, source: "Watch")
        XCTAssertEqual(StepImport.walks(in: [s]).first?.minutes, 20)
    }

    func testMergeOnlyTrustsWholeDays() {
        let saved = [DayActivity(day: "2026-12-24", steps: 6000, walks: []), DayActivity(day: "2026-12-30", steps: 5000, walks: [])]
        let update = [DayActivity(day: "2026-12-24", steps: 900, walks: []), DayActivity(day: "2026-12-30", steps: 4800, walks: [])]
        let merged = DayActivity.merge(update, into: saved)
        XCTAssertEqual(merged.map { $0.day }, ["2026-12-30", "2026-12-24"])
        XCTAssertEqual(merged.map { $0.steps }, [4800, 6000])
    }
}
