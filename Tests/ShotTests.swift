import SwiftUI
import XCTest
@testable import Ironlog

@MainActor
final class ShotTests: XCTestCase {
    private func sample(_ skin: String, empty: Bool = false) -> Store {
        var d = AppData()
        d.skin = skin
        d.plan = Plan.standard(.fullBody, days: 3)
        let now = Date()
        if !empty {
            let drift: [Double] = [0.4, -0.9, 1.3, -0.2, 0.8, -1.4, 0.1, 1.0, -0.6, 0.3, -1.1, 0.9]
            for i in 0..<24 {
                let when: Date = now.addingTimeInterval(-Double(i) * 2.6 * 86_400)
                let raw: Double = 150.0 + Double(i) * 0.12 + drift[i % 12]
                d.weighIns.append(WeighIn(date: when, pounds: (raw * 10).rounded() / 10))
            }
            let steps: [Int] = [6240, 3120, 9875, 11402, 2890, 7010, 8120, 4400, 10020, 5110]
            for i in 0..<10 {
                let day: Date = now.addingTimeInterval(-Double(i) * 86_400)
                var walks: [Walk] = []
                if i % 3 != 1 { walks.append(Walk(start: day.addingTimeInterval(-3600), minutes: 18 + i * 3, steps: 1900 + i * 310)) }
                d.activity.append(DayActivity(day: DayActivity.key(day), steps: steps[i], walks: walks))
            }
            d.activitySynced = now
            let routines: [RoutineID] = [.fullA, .fullB, .fullC]
            for i in 0..<6 {
                let when: Date = now.addingTimeInterval(-Double(i * 2 + 1) * 86_400)
                let one = HistorySet(weight: 200 - Double(i * 5), reps: 10)
                let item = HistoryItem(exerciseID: "legpress", name: "Leg Press", sets: [one, one, one])
                d.history.append(HistoryEntry(id: "\(i)", date: when, routine: routines[i % 3], duration: 2100, items: [item]))
            }
        }
        return Store(data: d)
    }

    private func shot<V: View>(_ name: String, _ store: Store, height: CGFloat, @ViewBuilder _ view: () -> V) {
        let size = CGSize(width: 393, height: height)
        let host = UIHostingController(rootView: view().environmentObject(store).environmentObject(RestController()).themedText())
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = Theme.skin.scheme == .dark ? .dark : .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        let img = UIGraphicsImageRenderer(size: size, format: f).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? FileManager.default.createDirectory(atPath: "/tmp/shots", withIntermediateDirectories: true)
        try! img.pngData()!.write(to: URL(fileURLWithPath: "/tmp/shots/\(name).png"))
        window.isHidden = true
    }

    private func lifts(_ skin: String, tired: Bool = false) -> Store {
        let s = sample(skin)
        s.data.plan.weekdays = nil
        s.data.plan.intensity = .max
        let now = Date()
        s.data.history = []
        for i in 0..<14 {
            let when: Date = now.addingTimeInterval(-Double(i) * 2.3 * 86_400 - 3600)
            let w: Double = tired ? 200 : 230 - Double(i / 3) * 10
            let r: Int = tired ? 8 : 11 - i % 3
            func item(_ id: String, _ weight: Double, _ reps: Int) -> HistoryItem {
                HistoryItem(exerciseID: id, name: Library.byID[id]!.name, sets: [HistorySet(weight: weight, reps: reps), HistorySet(weight: weight, reps: reps - 1), HistorySet(weight: weight, reps: reps - 2)])
            }
            var items: [HistoryItem] = [item("legpress", w, r)]
            if i % 2 == 0 {
                items.append(item("db_bench", 60, tired ? 8 : 10))
                items.append(item("cable_row", tired ? 120 : 140 - Double(i / 4) * 10, 8))
                items.append(item("db_lat_raise", 15, 14))
            }
            s.data.history.append(HistoryEntry(id: "e\(i)", date: when, routine: .fullA, duration: 3300, items: items, light: i == 5 && !tired ? true : nil, level: .max))
        }
        return s
    }

    func testShots() {
        let ok = lifts("swiss")
        shot("checkin", ok, height: 1300) { TodayView() }
        shot("history", ok, height: 1500) { NavigationStack { ExerciseHistoryView(exercise: Library.byID["legpress"]!) } }
        shot("history-rough", ok, height: 1100) { NavigationStack { ExerciseHistoryView(exercise: Library.byID["db_lat_raise"]!) } }
        let few = lifts("swiss", tired: true); few.snoozeLightWeek(); shot("stalls-few", few, height: 1500) { ProgressTab() }
        shot("list", ok, height: 700) { NavigationStack { ExerciseHistoryList() } }
        shot("detail", ok, height: 1000) { NavigationStack { HistoryDetail(entry: ok.data.history[0]) } }
        let bad = lifts("swiss", tired: true)
        shot("tired", bad, height: 1300) { TodayView() }
        shot("stalls", bad, height: 2300) { ProgressTab() }
        bad.startLightWeek()
        shot("light", bad, height: 1300) { TodayView() }
        bad.startWorkout()
        shot("light-workout", bad, height: 1300) { WorkoutView() }
        shot("onebit-checkin", lifts("onebit"), height: 1300) { TodayView() }
        shot("glacier-history", lifts("glacier"), height: 1500) { NavigationStack { ExerciseHistoryView(exercise: Library.byID["legpress"]!) } }
    }
}
