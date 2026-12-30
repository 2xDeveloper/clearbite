import SwiftUI

/// The verdict for one food: the risk ring, what drove it, the AI's take, and "I ate this".
struct ResultView: View {
    @Environment(AppStore.self) private var store
    let scanID: UUID
    var onClose: (() -> Void)? = nil
    var onScanAgain: (() -> Void)? = nil
    @State private var showIngredients = false
    @State private var checkInDue: Date?

    var body: some View {
        if let s = store.scan(scanID) {
            content(s)
        } else {
            VStack {
                Text("This scan was deleted.").foregroundStyle(CB.sub)
                if let onClose { SecondaryButton(title: "Close", action: onClose).padding(24) }
            }
        }
    }

    private func content(_ s: ScanRecord) -> some View {
        VStack(spacing: 0) {
            HStack {
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("closeResult")
                }
                Spacer()
                if let onScanAgain {
                    Button(action: onScanAgain) {
                        Label("Scan another", systemImage: "barcode.viewfinder")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CB.sub)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Capsule().fill(CB.surface2))
                    }
                    .accessibilityIdentifier("scanAnother")
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            ScrollView {
                VStack(spacing: 22) {
                    hero(s)
                    ringBlock(s)
                    factorCard(s)
                    aiCard(s)
                    if !s.items.isEmpty { seenCard(s) }
                    if let ingredients = s.ingredients { ingredientsCard(ingredients) }
                    Disclaimer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)

            bottomBar(s)
        }
        .background(CB.bg.ignoresSafeArea())
        .task {
            if s.ai == nil { await store.loadTip(s.id) }
        }
    }

    // MARK: Parts

    private func hero(_ s: ScanRecord) -> some View {
        VStack(spacing: 12) {
            if s.source == .photo, let image = ImageTools.load(s.photoFile) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(height: 190)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            } else if s.imageURL != nil {
                ScanThumb(scan: s, size: 96)
            }
            VStack(spacing: 4) {
                Text(s.title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(CB.text)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("resultTitle")
                if let brand = s.brand {
                    Text(brand).font(.system(size: 15, weight: .medium)).foregroundStyle(CB.sub)
                } else if s.source == .photo, let c = s.confidence {
                    Text("From your photo · \(c) confidence").font(.system(size: 14, weight: .medium)).foregroundStyle(CB.faint)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func ringBlock(_ s: ScanRecord) -> some View {
        let a = s.assessment
        return VStack(spacing: 14) {
            RiskRing(risk: a.risk, size: 196)
            LevelTag(level: a.level)
            HStack(spacing: 0) {
                compare("Average person", a.averageRisk)
                Rectangle().fill(CB.stroke).frame(width: 1, height: 34)
                compare("You", a.risk)
            }
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(CB.surface))
            Text(compareLine(a))
                .font(.system(size: 14))
                .foregroundStyle(CB.sub)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func compare(_ label: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)%").font(CB.number(22)).foregroundStyle(RiskLevel(risk: value).color)
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(CB.faint)
        }
        .frame(maxWidth: .infinity)
    }

    private func compareLine(_ a: Assessment) -> String {
        let diff = a.risk - a.averageRisk
        if diff >= 4 {
            if let f = a.factors.first(where: { $0.personal?.hasPrefix("Counts extra") == true }), let t = f.kind.trigger {
                return "Higher for you, because you're more sensitive to \(t.short)."
            }
            return "Higher for you, because your skin is more breakout-prone."
        }
        if diff <= -4 { return "Lower for you than for most people." }
        return "About the same for you as for most people."
    }

    private func factorCard(_ s: ScanRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "What's driving it")
            VStack(spacing: 14) {
                if s.assessment.factors.isEmpty {
                    HStack(spacing: 12) {
                        IconTile(symbol: "checkmark", size: 36, tint: CB.low)
                        Text("Nothing in this is linked to breakouts.").font(.system(size: 15)).foregroundStyle(CB.text)
                        Spacer()
                    }
                }
                ForEach(s.assessment.factors) { f in
                    FactorRow(factor: f)
                }
            }
            .card()
        }
    }

    @ViewBuilder
    private func aiCard(_ s: ScanRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "Why, for you")
                Spacer()
                if let ai = s.ai {
                    Text(ai.fromAI ? "AI" : "ClearBite")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(ai.fromAI ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.surface2)))
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                if let ai = s.ai {
                    Text(ai.summary).font(.system(size: 16)).foregroundStyle(CB.text).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("aiSummary")
                    if !ai.tip.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "lightbulb.fill").foregroundStyle(CB.mid).padding(.top, 2)
                            Text(ai.tip).font(.system(size: 15)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !ai.swaps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Better swaps").font(.system(size: 13, weight: .semibold)).foregroundStyle(CB.faint)
                            FlowLayout(spacing: 8) {
                                ForEach(ai.swaps, id: \.self) { swap in
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.triangle.swap").font(.system(size: 11, weight: .bold)).foregroundStyle(CB.low)
                                        Text(swap).font(.system(size: 14, weight: .medium)).foregroundStyle(CB.text)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .background(Capsule().fill(CB.low.opacity(0.1)))
                                    .overlay(Capsule().stroke(CB.low.opacity(0.25), lineWidth: 1))
                                }
                            }
                        }
                    }
                } else {
                    HStack(spacing: 10) {
                        ProgressView().tint(CB.sub)
                        Text("Asking the AI about this for your skin…").font(.system(size: 15)).foregroundStyle(CB.sub)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                }
            }
            .card()
        }
    }

    private func seenCard(_ s: ScanRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "What the AI saw")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(s.items, id: \.self) { item in
                    HStack(spacing: 10) {
                        Circle().fill(CB.faint).frame(width: 5, height: 5)
                        Text(item).font(.system(size: 15)).foregroundStyle(CB.text)
                    }
                }
            }
            .card()
        }
    }

    private func ingredientsCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showIngredients.toggle() }
            } label: {
                HStack {
                    SectionLabel(text: "Ingredients")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CB.faint)
                        .rotationEffect(.degrees(showIngredients ? 180 : 0))
                }
            }
            if showIngredients {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(CB.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .card()
                Text("Ingredients and nutrition from Open Food Facts.")
                    .font(.system(size: 12))
                    .foregroundStyle(CB.faint)
            }
        }
    }

    @ViewBuilder
    private func bottomBar(_ s: ScanRecord) -> some View {
        VStack(spacing: 8) {
            if let eaten = s.eatenAt {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(CB.low)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Logged \(eaten.formatted(.relative(presentation: .named)))").font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text)
                        Text(checkInLine(s)).font(.system(size: 13)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("checkInLine")
                    }
                    Spacer()
                    Button("Undo") {
                        Haptics.tap()
                        store.unmarkEaten(s.id)
                        checkInDue = nil
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CB.sub)
                }
                .card(padding: 14)
            } else {
                PrimaryButton(title: "I ate this", symbol: "fork.knife") {
                    checkInDue = store.markEaten(s.id)
                    Haptics.success()
                }
                .accessibilityIdentifier("ateThis")
                if let onClose {
                    Button("Just checking", action: onClose)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CB.sub)
                        .frame(height: 34)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(CB.bg.opacity(0.96).ignoresSafeArea())
    }

    private func checkInLine(_ s: ScanRecord) -> String {
        let pending = store.checkIns.filter { $0.outcome == nil && $0.scanIDs.contains(s.id) }.sorted { $0.due < $1.due }
        if let first = pending.first {
            let day = first.due.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
            return "We'll check in on your skin \(day)\(pending.count > 1 ? ", and again in two weeks" : "")."
        }
        if s.risk >= store.settings.threshold, !store.settings.remindersOn { return "Check-ins are off. Turn them on in Profile." }
        return s.risk >= store.settings.threshold ? "Added to today's log." : "Low enough that no check-in is needed."
    }
}

struct FactorRow: View {
    let factor: Factor

    /// Red for a big push, amber for a real one, grey for a small nudge, green for what helps.
    var tint: Color {
        switch factor.points {
        case ..<0: CB.low
        case 12...: CB.high
        case 5...: CB.mid
        default: CB.sub
        }
    }

    var body: some View {
        let bad = factor.points > 0
        let tint = tint
        HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: factor.kind.symbol, size: 36, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(factor.kind.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text)
                Text(factor.detail).font(.system(size: 13)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                if let personal = factor.personal {
                    Text(personal).font(.system(size: 12, weight: .semibold)).foregroundStyle(CB.pink).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 6)
            Text(bad ? "+\(factor.points)" : "\(factor.points)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Capsule().fill(tint.opacity(0.12)))
        }
        .accessibilityElement(children: .combine)
    }
}

/// A result opened from a list.
struct ResultSheet: View {
    let scanID: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ResultView(scanID: scanID, onClose: { dismiss() })
            .presentationDragIndicator(.visible)
            .presentationBackground(CB.bg)
    }
}
