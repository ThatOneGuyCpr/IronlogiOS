import Charts
import SwiftUI

// Progress cards for body weight, steps and walks, plus their sheets.

// MARK: - Weight card

struct WeightCard: View {
    @EnvironmentObject private var store: Store
    @State private var logging = false

    var body: some View {
        let all = WeightMath.points(store.data.weighIns)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Body weight")
                Spacer()
                if !all.isEmpty {
                    NavigationLink("All weigh-ins") { WeightLogView() }
                        .font(Theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accentText)
                        .buttonStyle(.plain)
                }
            }
            if let last = all.last {
                numbers(last)
                if all.count >= 2 { chart(all) }
            } else {
                Text("Weigh in a few mornings a week, before breakfast. The line smooths out daily swings so you can see where you're heading.")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Log weight") { logging = true }
                .buttonStyle(OutlineButtonStyle())
        }
        .glacierCard()
        .sheet(isPresented: $logging) {
            WeighInSheet(entry: nil)
                .themedText()
                .presentationDetents([.medium, .large])
        }
    }

    private func numbers(_ last: WeightMath.Point) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.1f", last.trend))
                        .font(Theme.num(30))
                        .foregroundStyle(Theme.ink)
                    Text("lb trend")
                        .font(Theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                }
                Text("Last weighed \(Store.fmt(last.pounds)) on \(last.date.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(Theme.font(size: 13))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            if let rate = WeightMath.weeklyRate(store.data.weighIns) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(rateText(rate))
                        .font(Theme.num(17, .bold))
                        .foregroundStyle(Theme.ink)
                    Text("lb a week")
                        .font(Theme.font(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.sub)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func rateText(_ rate: Double) -> String {
        let r = (rate * 10).rounded() / 10
        if r == 0 { return "0.0" }
        return (r > 0 ? "+" : "−") + String(format: "%.1f", abs(r))
    }

    private func chart(_ all: [WeightMath.Point]) -> some View {
        let from = (all.last?.date ?? Date()).addingTimeInterval(-90 * 86_400)
        let points = all.filter { $0.date >= from }
        let values = points.flatMap { [$0.pounds, $0.trend] }
        let low = (values.min() ?? 0) - 1
        let high = (values.max() ?? 1) + 1
        let first = points.first?.date ?? from
        let span = (points.last?.date ?? first).timeIntervalSince(first)
        // Each label starts at its date and has a third of the width, so none get cut off.
        let marks = span >= 3 * 86_400 ? [0, 1, 2].map { first.addingTimeInterval(span * Double($0) / 3) } : [first]
        return Chart {
            ForEach(points) { p in
                PointMark(x: .value("Date", p.date), y: .value("Weight", p.pounds))
                    .symbol(Theme.squareCorners ? BasicChartSymbolShape.square : BasicChartSymbolShape.circle)
                    .symbolSize(22)
                    .foregroundStyle(Theme.sub.opacity(0.55))
            }
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Trend", p.trend))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: Theme.squareCorners ? .square : .round, lineJoin: Theme.squareCorners ? .miter : .round))
                    .foregroundStyle(Theme.accent)
            }
        }
        .chartYScale(domain: low...high)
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
        .frame(height: 140)
        .accessibilityLabel("Weight trend, \(Store.fmt((points.first?.trend ?? 0).rounded())) to \(Store.fmt((points.last?.trend ?? 0).rounded())) pounds")
    }
}

// MARK: - Weigh-in sheet

struct WeighInSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    /// nil logs a new one.
    let entry: WeighIn?
    @State private var text = ""
    @State private var date = Date()
    @FocusState private var typing: Bool

    private var pounds: Double? { WeighIn.parse(text) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            TextField(placeholder, text: $text)
                                .keyboardType(.decimalPad)
                                .font(Theme.num(34))
                                .foregroundStyle(Theme.ink)
                                .focused($typing)
                                .accessibilityLabel("Weight in pounds")
                            Text("lb")
                                .font(Theme.font(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.sub)
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        DatePicker("When", selection: $date, in: ...Date())
                            .foregroundStyle(Theme.ink)
                    } footer: {
                        if replaces {
                            FormFooter("You already weighed in that day. Saving replaces it.")
                        }
                    }
                }
                .listRowBackground(Theme.row)
            }
            .themedList()
            .navigationTitle(entry == nil ? "Log weight" : "Edit weigh-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let pounds else { return }
                        store.logWeight(pounds, on: date, replacing: entry?.id)
                        dismiss()
                    }
                    .disabled(pounds == nil)
                }
            }
            .onAppear {
                if let entry {
                    text = Store.fmt(entry.pounds)
                    date = entry.date
                }
                typing = true
            }
        }
    }

    private var placeholder: String {
        store.data.weighIns.first.map { Store.fmt($0.pounds) } ?? "Weight"
    }

    private var replaces: Bool {
        let day = DayActivity.key(date)
        return store.data.weighIns.contains { $0.id != entry?.id && DayActivity.key($0.date) == day }
    }
}

struct WeightLogView: View {
    @EnvironmentObject private var store: Store
    @State private var editing: WeighIn?

    var body: some View {
        List {
            ForEach(store.data.weighIns) { w in
                Button {
                    editing = w
                } label: {
                    HStack {
                        Text(w.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                            .font(Theme.font(size: 16))
                            .foregroundStyle(Theme.sub)
                        Spacer()
                        Text("\(Store.fmt(w.pounds)) lb")
                            .font(Theme.num(16, .semibold))
                            .foregroundStyle(Theme.ink)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit")
                .swipeActions {
                    Button("Delete", role: .destructive) { store.deleteWeighIn(w.id) }
                }
            }
            .listRowBackground(Theme.row)
        }
        .scrollContentBackground(.hidden)
        .tabBarClearance()
        .background { SkyBackground(calm: true) }
        .navigationTitle("Weigh-ins")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $editing) { w in
            WeighInSheet(entry: w)
                .themedText()
                .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Walks card

struct WalksCard: View {
    @EnvironmentObject private var store: Store
    @State private var showSetup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Walks and steps")
            if store.data.activity.isEmpty {
                Text("A shortcut can send your steps over from Health whenever you open Ironlog. Walks of 10 minutes or more get picked out for you.")
                    .font(Theme.font(size: 14))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Set it up") { showSetup = true }
                    .buttonStyle(OutlineButtonStyle())
            } else {
                week
            }
        }
        .glacierCard()
        .sheet(isPresented: $showSetup) {
            WalkSetupView().themedText()
        }
    }

    private var week: some View {
        let days = store.stepsThisWeek()
        let walks = store.walksThisWeek()
        let minutes = walks.reduce(0) { $0 + $1.minutes }
        let most = max(1, days.map { $0.steps }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                stat("\(walks.count)", walks.count == 1 ? "walk this week" : "walks this week")
                stat("\(minutes)", "walk minutes")
                stat(store.averageSteps().map { $0.formatted() } ?? "–", "steps a day")
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days) { d in
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: Theme.radius(5), style: .continuous)
                            .fill(d.walkMinutes > 0 ? Theme.accent : Theme.sub.opacity(0.35))
                            .frame(height: max(3, 64 * CGFloat(d.steps) / CGFloat(most)))
                        Text(d.letter)
                            .font(Theme.font(size: 12, weight: .semibold))
                            .foregroundStyle(d.isToday ? Theme.accentText : Theme.sub)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("\(d.steps) steps" + (d.walkMinutes > 0 ? ", walked \(d.walkMinutes) minutes" : ""))
                }
            }
            .frame(height: 86, alignment: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                if let w = walks.first {
                    Text("Last walk: \(w.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())), \(w.minutes) min, \(w.steps.formatted()) steps")
                } else {
                    Text("No walks of 10 minutes or more yet this week.")
                }
                if let synced = store.data.activitySynced {
                    Text("Updated \(synced.formatted(.dateTime.month(.abbreviated).day().hour().minute())). Days with a walk are in color.")
                }
            }
            .font(Theme.font(size: 13))
            .foregroundStyle(Theme.sub)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(Theme.num(22))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Theme.font(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Setup

struct WalkSetupView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        step(1, "In Shortcuts, tap + and name the shortcut exactly \"\(Store.walksShortcut)\".")
                        step(2, "Add Find Health Samples. Set Type to Steps, then add a filter: Start Date is in the last 7 days. Leave Group By and Limit off.")
                        step(3, "Add a Text action. Put the Health Samples variable in it four times, each on its own line, with a line holding just # between them.")
                        step(4, "Tap each Health Samples and pick what it shows, in this order: Start Date, End Date, Value, Source.")
                        step(5, "Add Send Steps to Ironlog and give it the Text.")
                    } header: {
                        FormHeader("Make the shortcut")
                    }
                    Section {
                        Text("Start Date\n#\nEnd Date\n#\nValue\n#\nSource")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .textCase(nil)
                    } header: {
                        FormHeader("The Text action should look like this")
                    }
                    Section {
                        Button("Run it now") {
                            if let url = store.walksShortcutURL() { openURL(url) }
                        }
                        .foregroundStyle(Theme.accentText)
                        LabeledContent("Last update") {
                            Text(store.data.activitySynced?.formatted(.dateTime.month(.abbreviated).day().hour().minute()) ?? "Never")
                                .foregroundStyle(Theme.sub)
                        }
                        .foregroundStyle(Theme.ink)
                    } header: {
                        FormHeader("Try it")
                    } footer: {
                        FormFooter("Choose Always Allow when it asks. If it says it can't share that much, turn on Allow Sharing Large Amounts of Data in Settings, under Shortcuts, Advanced.")
                    }
                    Section {
                        step(1, "In Shortcuts, open Automation, tap +, and pick App.")
                        step(2, "Choose Ironlog, Is Opened, and Run Immediately.")
                        step(3, "Pick \"\(Store.walksShortcut)\".")
                    } header: {
                        FormHeader("Make it automatic")
                    } footer: {
                        FormFooter("It runs when you open Ironlog because iPhone blocks Health while it's locked, so an overnight run would fail.")
                    }
                }
                .listRowBackground(Theme.row)
            }
            .themedList()
            .navigationTitle("Walks from Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(Theme.num(15, .bold))
                .foregroundStyle(Theme.accentText)
                .frame(width: 16, alignment: .leading)
            Text(text)
                .font(Theme.font(size: 15))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
