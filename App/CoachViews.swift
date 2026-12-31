import Charts
import SwiftUI

// Cards for plateaus, light weeks and the two-week check-in, plus the exercise history screens.

/// Room above and below the data. A flat line would otherwise lose its scale.
enum ChartRange {
    static func around(_ values: [Double]) -> ClosedRange<Double> {
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = Swift.max((high - low) * 0.12, high * 0.02, 1)
        return Swift.max(0, low - pad)...(high + pad)
    }
}

// MARK: - Card

/// A suggestion with one main answer and one way out.
struct CoachCard<Detail: View>: View {
    let icon: String
    let title: String
    let text: String
    let yes: String
    var no: String? = nil
    var onYes: () -> Void
    var onNo: () -> Void = {}
    @ViewBuilder var detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(Theme.font(size: 16, weight: .heavy))
                    .frame(width: 36, height: 36)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
                    .foregroundStyle(Theme.accentInk)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.font(size: 16, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text(text)
                        .font(Theme.font(size: 14))
                        .foregroundStyle(Theme.sub)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            detail
            HStack(spacing: 8) {
                Button(action: onYes) {
                    Text(yes)
                        .font(Theme.font(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous))
                        .foregroundStyle(Theme.accentInk)
                }
                .buttonStyle(.plain)
                if let no {
                    Button(no, action: onNo)
                        .buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .padding(18)
        .background(Theme.promptBg, in: RoundedRectangle(cornerRadius: Theme.radius(24), style: .continuous))
        // The tint is see-through, so patterned themes need something solid under it.
        .background(Theme.skin.isGlacier ? Color.clear : Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius(24), style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius(24), style: .continuous).stroke(Theme.promptBorder, lineWidth: 1))
    }
}

extension CoachCard where Detail == EmptyView {
    init(icon: String, title: String, text: String, yes: String, no: String? = nil,
         onYes: @escaping () -> Void, onNo: @escaping () -> Void = {}) {
        self.init(icon: icon, title: title, text: text, yes: yes, no: no, onYes: onYes, onNo: onNo) { EmptyView() }
    }
}

// MARK: - Plateau

struct StallCard: View {
    @EnvironmentObject private var store: Store
    let prompt: Store.StallPrompt

    var body: some View {
        let name = prompt.name.lowercased()
        let now = Store.fmt(prompt.weight)
        let next = Store.fmt(prompt.next)
        let stuck = "You've done about the same at \(now) lb for \(prompt.sessions) sessions."
        switch prompt.kind {
        case .moveUp:
            CoachCard(icon: "arrow.up", title: "Ready to move up on \(name)?",
                      text: "\(stuck) Try \(next) lb next time, even if the reps dip at first.",
                      yes: "Move to \(next) lb", no: "Not yet", onYes: accept, onNo: snooze)
        case .lighter:
            CoachCard(icon: "arrow.down", title: "Stuck on \(name)",
                      text: "\(stuck) Drop to \(next) lb, get your reps back up to \(prompt.reps), then climb again.",
                      yes: "Drop to \(next) lb", no: "Not yet", onYes: accept, onNo: snooze)
        case .moreReps:
            CoachCard(icon: "repeat", title: "Stuck on \(name)",
                      text: "\(stuck) The jump to \(next) lb is a big one, so stay here until every set hits \(prompt.reps).",
                      yes: "Got it", onYes: accept)
        }
    }

    private func accept() { withAnimation { store.acceptStall(prompt) } }
    private func snooze() { withAnimation { store.snoozeStall(prompt) } }
}

// MARK: - Train screen cards

/// Light week or check-in, whichever matters now. Usually nothing.
struct CoachCards: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if store.isLightWeek, let until = store.data.lightUntil {
            lightWeek(until)
        } else {
            let tired = store.tiredLifts()
            if !tired.isEmpty {
                tiredCard(tired)
            } else if let c = store.checkIn() {
                checkIn(c)
            }
        }
    }

    private func lightWeek(_ until: Date) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                SectionTitle("Light week")
                Text("One fewer set per exercise and about 10% lighter through \(until.addingTimeInterval(-1).formatted(.dateTime.weekday(.wide))).")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("End it") { withAnimation { store.endLightWeek() } }
                .font(Theme.font(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accentText)
                .buttonStyle(.plain)
                .accessibilityLabel("End light week")
        }
        .glacierCard()
    }

    private func tiredCard(_ lifts: [Exercise]) -> some View {
        let names = lifts.prefix(3).map { $0.name.lowercased() }
        let list = names.formatted(.list(type: .and))
        let who = lifts.count > 3 ? "\(lifts.count) lifts, including \(list)," : list.prefix(1).uppercased() + list.dropFirst()
        return CoachCard(icon: "leaf", title: "Take a light week?",
                         text: "\(who) have stalled or slipped at the same time. That's usually fatigue. For 7 days you'd do one fewer set per exercise with about 10% less weight, then pick up where you left off.",
                         yes: "Start light week", no: "Not now",
                         onYes: { withAnimation { store.startLightWeek() } },
                         onNo: { withAnimation { store.snoozeLightWeek() } })
    }

    private func checkIn(_ c: Store.CheckIn) -> some View {
        let change = c.suggested != c.level
        return CoachCard(icon: "chart.line.uptrend.xyaxis", title: "Two weeks on \(c.level.name)", text: c.reason,
                         yes: change ? "Switch to \(c.suggested.name)" : "Stay on \(c.level.name)",
                         no: change ? "Stay on \(c.level.name)" : nil,
                         onYes: { withAnimation { store.answerCheckIn(c.suggested) } },
                         onNo: { withAnimation { store.answerCheckIn(c.level) } }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    tally(c.up, "lifts up")
                    tally(c.flat, "steady")
                    tally(c.down, "down")
                }
                Text("\(c.workouts) of \(c.planned) planned workouts, about \(c.minutes) min each")
                    .font(Theme.font(size: 13))
                    .foregroundStyle(Theme.sub)
            }
        }
    }

    private func tally(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(n)").font(Theme.num(22)).foregroundStyle(Theme.ink)
            Text(label).font(Theme.font(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Exercise history

struct ExerciseHistoryList: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        List {
            ForEach(store.loggedExercises()) { ex in
                NavigationLink {
                    ExerciseHistoryView(exercise: ex)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.name)
                                .font(Theme.font(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Text(store.sessions(of: ex.id, includeLight: true).count.counted("session"))
                                .font(Theme.font(size: 13))
                                .foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        if let best = LiftSummary(store.sessions(of: ex.id), ex).headline {
                            Text(best)
                                .font(Theme.num(16, .semibold))
                                .foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
            .listRowBackground(Theme.row)
        }
        .scrollContentBackground(.hidden)
        .tabBarClearance()
        .background { SkyBackground(calm: true) }
        .navigationTitle("All exercises")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

/// The numbers that sum up one exercise.
struct LiftSummary {
    let weighted: Bool
    let timed: Bool
    /// The session with the best estimate (or most reps, or longest hold).
    let peak: LiftSession?
    let heaviest: HistorySet?

    init(_ sessions: [LiftSession], _ ex: Exercise) {
        let hasWeight = !ex.timed && sessions.contains { $0.top > 0 }
        timed = ex.timed
        weighted = hasWeight
        // Oldest first, so a tie goes to the day you first did it.
        peak = sessions.reversed().filter { !hasWeight || $0.top > 0 }.max { $0.score < $1.score }
        heaviest = sessions.flatMap { $0.sets }.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
    }

    /// "245 lb", "18 reps" or "60s".
    var headline: String? {
        guard let peak else { return nil }
        if weighted { return "\(Int(peak.oneRepMax.rounded())) lb" }
        return timed ? "\(peak.mostReps)s" : "\(peak.mostReps) reps"
    }

    var headlineLabel: String { weighted ? "est. 1-rep max" : timed ? "longest hold" : "most reps" }
}

struct ExerciseHistoryView: View {
    @EnvironmentObject private var store: Store
    let exercise: Exercise
    @State private var showTop = false

    var body: some View {
        let all = store.sessions(of: exercise.id, includeLight: true)
        let counted = all.filter { !$0.light }
        let sum = LiftSummary(counted, exercise)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if all.isEmpty {
                    Text("Nothing logged yet. Finish a workout with this exercise and it shows up here.")
                        .font(Theme.font(size: 15))
                        .foregroundStyle(Theme.sub)
                        .glacierCard()
                } else {
                    numbers(sum, count: all.count)
                    chartCard(counted, sum)
                    log(all, sum)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .tabBarClearance()
        .background { SkyBackground(calm: true) }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func numbers(_ sum: LiftSummary, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                stat(sum.headline ?? "–", sum.headlineLabel)
                if sum.weighted, let h = sum.heaviest {
                    stat("\(Store.fmt(h.weight)) × \(h.reps)", "heaviest set")
                }
                stat("\(count)", count == 1 ? "session" : "sessions")
            }
            if sum.weighted, let best = sum.peak?.best {
                Text("From \(Store.fmt(best.weight)) lb × \(best.reps) on \((sum.peak?.date ?? Date()).formatted(.dateTime.month(.abbreviated).day()))."
                     + (best.reps > OneRepMax.trusted ? " Estimates from more than \(OneRepMax.trusted) reps are rough, so watch the direction more than the number." : ""))
                    .font(Theme.font(size: 13))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glacierCard()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(Theme.num(22))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(Theme.font(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Chart

    private struct Point: Identifiable {
        let id: String
        let date: Date
        let value: Double
    }

    @ViewBuilder
    private func chartCard(_ sessions: [LiftSession], _ sum: LiftSummary) -> some View {
        let points = sessions.filter { !sum.weighted || $0.top > 0 }.prefix(30).reversed().map {
            Point(id: $0.id, date: $0.date, value: sum.weighted && showTop ? $0.top : $0.score)
        }
        if points.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if sum.weighted {
                        metric("Est. 1-rep max", on: !showTop) { showTop = false }
                        metric("Top weight", on: showTop) { showTop = true }
                    } else {
                        SectionTitle(sum.timed ? "Longest hold" : "Most reps")
                    }
                    Spacer()
                    let d = (points.last?.value ?? 0) - (points.first?.value ?? 0)
                    Text(abs(d) < 0.5 ? "No change" : (d > 0 ? "+" : "−") + "\(Store.fmt(abs(d).rounded()))" + (sum.weighted ? " lb" : sum.timed ? "s" : ""))
                        .font(Theme.font(size: 13, weight: .bold))
                        .foregroundStyle(d > 0 ? Theme.goodText : Theme.sub)
                }
                chart(points)
            }
            .glacierCard()
        }
    }

    private func metric(_ name: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Text(name)
                .font(Theme.font(size: 13, weight: .bold))
                .padding(.horizontal, 11)
                .frame(minHeight: 32)
                .background(on ? Theme.accent : Theme.chip, in: RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous))
                .foregroundStyle(on ? Theme.accentInk : Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chart(_ points: [Point]) -> some View {
        let first = points.first?.date ?? Date()
        let span = (points.last?.date ?? first).timeIntervalSince(first)
        let marks = span >= 3 * 86_400 ? [0, 1, 2].map { first.addingTimeInterval(span * Double($0) / 3) } : [first]
        return Chart(points) { p in
            LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: Theme.squareCorners ? .square : .round, lineJoin: Theme.squareCorners ? .miter : .round))
                .foregroundStyle(Theme.accent)
            PointMark(x: .value("Date", p.date), y: .value("Value", p.value))
                .symbol(Theme.squareCorners ? BasicChartSymbolShape.square : BasicChartSymbolShape.circle)
                .symbolSize(p.id == points.last?.id ? 70 : 24)
                .foregroundStyle(Theme.accent)
        }
        .chartYScale(domain: ChartRange.around(points.map { $0.value }))
        .chartXAxis {
            AxisMarks(values: marks) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(Theme.font(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.sub)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Theme.faint)
                AxisValueLabel().font(Theme.font(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
            }
        }
        .frame(height: 160)
        .accessibilityLabel("\(exercise.name), \(Int((points.first?.value ?? 0).rounded())) to \(Int((points.last?.value ?? 0).rounded()))")
    }

    // MARK: Sessions

    private func log(_ sessions: [LiftSession], _ sum: LiftSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Sessions").padding(.bottom, 8)
            ForEach(sessions) { s in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line(s))
                            .font(Theme.font(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(s.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + " · \(s.routine.title)" + (s.light ? " · Light week" : ""))
                            .font(Theme.font(size: 13))
                            .foregroundStyle(Theme.sub)
                    }
                    Spacer(minLength: 0)
                    if s.id == sum.peak?.id {
                        Image(systemName: "trophy.fill")
                            .font(Theme.font(size: 13))
                            .foregroundStyle(Theme.accentText)
                            .accessibilityLabel("Best")
                    }
                    if sum.weighted, s.top > 0 {
                        Text("\(Int(s.oneRepMax.rounded()))")
                            .font(Theme.num(16, .semibold))
                            .foregroundStyle(s.light ? Theme.sub : Theme.ink)
                            .accessibilityLabel("Estimated max \(Int(s.oneRepMax.rounded())) pounds")
                    }
                }
                .padding(.vertical, 11)
                .overlay(alignment: .top) { Rectangle().fill(Theme.faint).frame(height: 1) }
            }
        }
        .glacierCard()
    }

    /// "200 lb × 10, 10, 9", or every weight when they differ.
    private func line(_ s: LiftSession) -> String {
        if exercise.timed { return s.sets.map { "\($0.reps)s" }.joined(separator: ", ") }
        if s.top == 0 { return s.sets.map { "\($0.reps)" }.joined(separator: ", ") + " reps" }
        if s.sets.allSatisfy({ $0.weight == s.top }) {
            return "\(Store.fmt(s.top)) lb × " + s.sets.map { "\($0.reps)" }.joined(separator: ", ")
        }
        return s.sets.map { "\(Store.fmt($0.weight)) × \($0.reps)" }.joined(separator: ", ")
    }
}
