import SwiftUI

/// Every scan, newest first, grouped by day.
struct HistoryTab: View {
    @Environment(AppStore.self) private var store
    @State private var open: UUID?
    @State private var filter = Filter.all

    enum Filter: String, CaseIterable { case all = "All", eaten = "Eaten", high = "High risk" }

    private var shown: [ScanRecord] {
        switch filter {
        case .all: store.scans
        case .eaten: store.scans.filter { $0.eatenAt != nil }
        case .high: store.scans.filter { $0.risk >= 60 }
        }
    }

    private var days: [(Date, [ScanRecord])] {
        let groups = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.eatenAt ?? $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!.sorted { ($0.eatenAt ?? $0.date) > ($1.eatenAt ?? $1.date) }) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    if !store.scans.isEmpty { weekCard.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0)) }
                }
                if shown.isEmpty {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "clock").font(.system(size: 28)).foregroundStyle(CB.faint)
                            Text(store.scans.isEmpty ? "Nothing scanned yet" : "Nothing here").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.text)
                            Text("Scans and photos you take show up here.").font(.system(size: 14)).foregroundStyle(CB.sub)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .listRowBackground(Color.clear)
                    }
                }
                ForEach(days, id: \.0) { day, scans in
                    Section {
                        ForEach(scans) { s in
                            Button { open = s.id } label: { ScanRow(scan: s) }
                                .listRowBackground(CB.surface)
                                .listRowInsets(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                                .swipeActions {
                                    Button(role: .destructive) { store.deleteScan(s.id) } label: { Label("Delete", systemImage: "trash") }
                                    if s.eatenAt == nil {
                                        Button { store.markEaten(s.id) } label: { Label("Ate it", systemImage: "fork.knife") }.tint(CB.violet)
                                    }
                                }
                        }
                    } header: {
                        Text(dayTitle(day)).font(.system(size: 13, weight: .semibold)).foregroundStyle(CB.faint).textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(CB.bg.ignoresSafeArea())
            .navigationTitle("History")
        }
        .sheet(item: Binding(get: { open.map(IDBox.init) }, set: { open = $0?.id })) { box in
            ResultSheet(scanID: box.id)
        }
    }

    private var weekCard: some View {
        let week = store.scans.filter { ($0.eatenAt ?? .distantPast) > Date().addingTimeInterval(-7 * 86_400) }
        let avg = week.isEmpty ? 0 : week.map(\.risk).reduce(0, +) / week.count
        let high = week.filter { $0.risk >= 60 }.count
        return HStack(spacing: 16) {
            RiskRing(risk: avg, size: 70, lineWidth: 7, caption: "avg")
            VStack(alignment: .leading, spacing: 3) {
                Text("Last 7 days").font(.system(size: 13, weight: .semibold)).foregroundStyle(CB.faint)
                Text("\(week.count) eaten · \(high) high-risk").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.text)
                Text(week.isEmpty ? "Tap \"I ate this\" on a result to log it." : avg < 34 ? "Your skin's eating well." : avg < 60 ? "A mixed week." : "A rough week for your skin.")
                    .font(.system(size: 13)).foregroundStyle(CB.sub)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 16)
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}
