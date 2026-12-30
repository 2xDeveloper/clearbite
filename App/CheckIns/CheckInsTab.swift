import SwiftUI

/// Check-ins: the ones due now, what's coming, and what they've shown so far.
struct CheckInsTab: View {
    @Environment(AppStore.self) private var store
    @State private var notificationsOff = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        intro
                        if notificationsOff && store.settings.remindersOn { notificationsCard }
                        due
                        learned
                        upcoming
                        past
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
                .onChange(of: store.openCheckIn) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .top) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { store.openCheckIn = nil }
                }
            }
            .background(CB.bg.ignoresSafeArea())
            .navigationTitle("Check-ins")
        }
        .task {
            notificationsOff = await Reminders.status() == .denied
        }
    }

    private var intro: some View {
        Text("A few days after a high-risk food, ClearBite asks how your skin is doing. Every answer tunes your scores.")
            .font(.system(size: 15))
            .foregroundStyle(CB.sub)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var notificationsCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.slash.fill").foregroundStyle(CB.mid)
            Text("Notifications are off, so check-ins only show up here.").font(.system(size: 14)).foregroundStyle(CB.text)
            Spacer()
            Button("Turn on") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.system(size: 14, weight: .semibold))
        }
        .card(padding: 14)
    }

    @ViewBuilder
    private var due: some View {
        let list = store.dueCheckIns
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Due now")
            if list.isEmpty {
                HStack(spacing: 12) {
                    IconTile(symbol: "checkmark", size: 40, tint: CB.low)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You're all caught up").font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text)
                        Text(store.upcomingCheckIns.isEmpty ? "Log a high-risk food with \"I ate this\" to start one." : "Next one \(nextText).")
                            .font(.system(size: 14)).foregroundStyle(CB.sub)
                    }
                }
                .card(padding: 16)
            } else {
                ForEach(list) { c in
                    DueCard(checkIn: c, highlighted: store.openCheckIn == c.id).id(c.id)
                }
            }
        }
    }

    private var nextText: String {
        guard let next = store.upcomingCheckIns.first else { return "" }
        return next.due.formatted(.relative(presentation: .named))
    }

    @ViewBuilder
    private var learned: some View {
        let stats = store.stats.values.filter { $0.total > 0 }.sorted { $0.factor > $1.factor }
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "What your check-ins show")
            if stats.isEmpty {
                Text("Answer a few check-ins and your real triggers start showing up here.")
                    .font(.system(size: 14))
                    .foregroundStyle(CB.sub)
                    .card(padding: 16)
            } else {
                VStack(spacing: 16) {
                    ForEach(stats) { s in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: s.trigger.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 20)
                                Text(s.trigger.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text)
                                Spacer()
                                Text(verdict(s)).font(.system(size: 13, weight: .semibold)).foregroundStyle(color(s))
                            }
                            GeometryReader { geo in
                                HStack(spacing: 2) {
                                    Rectangle().fill(CB.high).frame(width: geo.size.width * CGFloat(s.worse) / CGFloat(max(1, s.total)))
                                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: geo.size.width * CGFloat(s.same) / CGFloat(max(1, s.total)))
                                    Rectangle().fill(CB.low).frame(width: geo.size.width * CGFloat(s.better) / CGFloat(max(1, s.total)))
                                }
                                .clipShape(Capsule())
                            }
                            .frame(height: 7)
                            Text("Breakouts after \(s.worse) of \(s.total) check-in\(s.total == 1 ? "" : "s")")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(CB.faint)
                        }
                    }
                }
                .card()
            }
        }
    }

    private func verdict(_ s: TriggerStat) -> String {
        if s.total < 2 { return "Too early" }
        if s.factor >= 1.2 { return "Likely trigger" }
        if s.factor <= 0.88 { return "Probably fine" }
        return "Unclear"
    }

    private func color(_ s: TriggerStat) -> Color {
        if s.total < 2 { return CB.faint }
        if s.factor >= 1.2 { return CB.high }
        if s.factor <= 0.88 { return CB.low }
        return CB.mid
    }

    @ViewBuilder
    private var upcoming: some View {
        let list = store.upcomingCheckIns
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Coming up")
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                        HStack(spacing: 12) {
                            IconTile(symbol: c.kind == .long ? "calendar" : "clock.fill", size: 38, lit: false)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.foodsText).font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text).lineLimit(1)
                                Text("\(c.kind == .long ? "Two-week check" : "Check-in") \(c.due.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour()))")
                                    .font(.system(size: 13)).foregroundStyle(CB.sub)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        if i < list.count - 1 { Divider().overlay(CB.stroke).padding(.leading, 50) }
                    }
                }
                .card(padding: 12)
            }
        }
    }

    @ViewBuilder
    private var past: some View {
        let list = store.answeredCheckIns
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Answered")
                VStack(spacing: 0) {
                    ForEach(Array(list.prefix(20).enumerated()), id: \.element.id) { i, c in
                        HStack(spacing: 12) {
                            Image(systemName: c.outcome?.symbol ?? "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(c.outcome == .worse ? CB.high : c.outcome == .better ? CB.low : CB.sub)
                                .frame(width: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.foodsText).font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text).lineLimit(1)
                                Text("\(c.outcome?.title ?? "") · \((c.answeredAt ?? c.due).formatted(.dateTime.month(.abbreviated).day()))")
                                    .font(.system(size: 13)).foregroundStyle(CB.sub)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 10)
                        if i < min(20, list.count) - 1 { Divider().overlay(CB.stroke).padding(.leading, 50) }
                    }
                }
                .card(padding: 12)
            }
        }
    }
}

/// A check-in waiting for an answer.
struct DueCard: View {
    @Environment(AppStore.self) private var store
    let checkIn: CheckIn
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(symbol: "bell.badge.fill", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(checkIn.kind == .long ? "Two-week skin check" : "Any new breakouts?")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(CB.text)
                    Text("Since \(checkIn.foodsText), \(checkIn.created.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 14)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !checkIn.triggerList.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(checkIn.triggerList) { t in
                        Text(t.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CB.sub)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Capsule().fill(CB.surface2))
                    }
                }
            }
            HStack(spacing: 8) {
                ForEach(CheckIn.Outcome.allCases, id: \.self) { o in
                    Button {
                        Haptics.success()
                        withAnimation(.easeInOut) { store.answer(checkIn.id, o) }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: o.symbol).font(.system(size: 20, weight: .semibold))
                            Text(o.title).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(o == .worse ? CB.high : o == .better ? CB.low : CB.text)
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(CB.surface2))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("answer.\(o.rawValue)")
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(CB.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(highlighted ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.stroke), lineWidth: highlighted ? 2 : 1)
        )
    }
}
