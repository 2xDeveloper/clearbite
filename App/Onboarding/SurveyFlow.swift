import SwiftUI

/// The quiz: one question per screen, a short intro before each part, answers saved as they go.
struct SurveyFlow: View {
    @Environment(AppStore.self) private var store
    let onDone: () -> Void
    let onExit: () -> Void

    enum Page: Hashable {
        case intro(SurveySection)
        case question(String)
    }

    @State private var current: Page = .intro(.you)
    @State private var forward = true
    @State private var started = false

    private var pages: [Page] {
        var out: [Page] = []
        var lastSection: SurveySection?
        for q in Survey.visible(store.draft) {
            if q.section != lastSection {
                out.append(.intro(q.section))
                lastSection = q.section
            }
            out.append(.question(q.id))
        }
        return out
    }

    private var index: Int { pages.firstIndex(of: current) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                page(current)
                    .id(current)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .onAppear(perform: resume)
    }

    private var header: some View {
        let section: SurveySection = {
            switch current {
            case .intro(let s): return s
            case .question(let id): return Survey.questions.first { $0.id == id }?.section ?? .you
            }
        }()
        return VStack(spacing: 12) {
            HStack {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(CB.sub)
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("surveyBack")
                Spacer()
                Text(section.title.uppercased())
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(CB.faint)
                Spacer()
                Text("\(Int((Double(index) / Double(max(1, pages.count - 1)) * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(CB.faint)
                    .frame(width: 44)
            }
            GradientBar(value: Double(index) / Double(max(1, pages.count - 1)), height: 5)
                .padding(.horizontal, 20)
                .animation(.easeInOut(duration: 0.4), value: index)
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func page(_ p: Page) -> some View {
        switch p {
        case .intro(let section):
            SectionIntro(section: section, number: (SurveySection.allCases.firstIndex(of: section) ?? 0) + 1,
                         count: Survey.visible(store.draft).filter { $0.section == section }.count) { next() }
        case .question(let id):
            if let q = Survey.questions.first(where: { $0.id == id }) {
                QuestionView(question: q, next: next)
            }
        }
    }

    /// Coming back to a half-done quiz starts at the first question without an answer.
    private func resume() {
        guard !started else { return }
        started = true
        let visible = Survey.visible(store.draft)
        if let firstOpen = visible.first(where: { !$0.isAnswered(store.draft) }), firstOpen.id != visible.first?.id {
            current = .question(firstOpen.id)
        } else if visible.allSatisfy({ $0.isAnswered(store.draft) }), let first = visible.first {
            // A retake: everything's answered, so start at the top question rather than the intro.
            current = .question(first.id)
        }
    }

    private func next() {
        let list = pages
        guard let i = list.firstIndex(of: current) else { return }
        if i + 1 < list.count {
            forward = true
            withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) { current = list[i + 1] }
        } else {
            onDone()
        }
    }

    private func back() {
        let list = pages
        guard let i = list.firstIndex(of: current), i > 0 else {
            onExit()
            return
        }
        forward = false
        withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) { current = list[i - 1] }
    }
}

struct SectionIntro: View {
    let section: SurveySection
    let number: Int
    let count: Int
    let onGo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            IconTile(symbol: section.symbol, size: 84)
            Text("PART \(number) OF \(SurveySection.allCases.count)")
                .font(.system(size: 13, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(CB.faint)
                .padding(.top, 28)
            Text(section.title)
                .font(CB.title(38))
                .foregroundStyle(CB.text)
                .padding(.top, 8)
            Text(section.intro)
                .font(.system(size: 17))
                .foregroundStyle(CB.sub)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            Text("\(count) quick question\(count == 1 ? "" : "s")")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(CB.faint)
                .padding(.top, 16)
            Spacer()
            Spacer()
            PrimaryButton(title: "Let's go", symbol: "arrow.right", action: onGo)
                .accessibilityIdentifier("sectionGo")
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }
}

/// One question, in whichever form it takes.
struct QuestionView: View {
    @Environment(AppStore.self) private var store
    let question: SurveyQuestion
    let next: () -> Void
    @State private var advancing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(question.title)
                        .font(CB.title(30))
                        .foregroundStyle(CB.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("q.\(question.id)")
                    if let subtitle = question.subtitle {
                        Text(subtitle)
                            .font(.system(size: 16))
                            .foregroundStyle(CB.sub)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                    content.padding(.top, 26)
                }
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            footer
        }
    }

    @ViewBuilder
    private var content: some View {
        switch question.kind {
        case .single:
            VStack(spacing: 10) {
                ForEach(question.options) { option in
                    OptionRow(option: option, selected: store.draft.has(question.id, option.id), multi: false) {
                        pickSingle(option.id)
                    }
                }
            }
        case .multi:
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(question.options) { option in
                    MultiTile(title: option.title, selected: store.draft.has(question.id, option.id)) {
                        toggleMulti(option.id)
                    }
                    .accessibilityIdentifier("option.\(option.id)")
                }
            }
        case .slider(let spec):
            SliderQuestion(id: question.id, spec: spec)
        case .faceMap:
            FaceMapQuestion(id: question.id)
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch question.kind {
        case .single:
            EmptyView()
        case .multi, .faceMap:
            VStack(spacing: 6) {
                PrimaryButton(title: "Continue", enabled: question.isAnswered(store.draft)) { next() }
                    .accessibilityIdentifier("continue")
                if !question.isAnswered(store.draft), case .faceMap = question.kind {
                    Button("I don't really break out") {
                        store.draft.picks[question.id] = ["none"]
                        next()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(CB.sub)
                    .frame(height: 36)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        case .slider:
            PrimaryButton(title: "Continue") { next() }
                .accessibilityIdentifier("continue")
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
        }
    }

    private func pickSingle(_ id: String) {
        guard !advancing else { return }
        Haptics.pick()
        store.draft.picks[question.id] = [id]
        advancing = true
        // A beat to see the pick land before moving on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            advancing = false
            next()
        }
    }

    private func toggleMulti(_ id: String) {
        Haptics.pick()
        var picked = store.draft.picks(question.id)
        let exclusive: Set<String> = ["none", "nothing"]
        if picked.contains(id) {
            picked.removeAll { $0 == id }
        } else if exclusive.contains(id) {
            picked = [id]
        } else {
            picked.removeAll { exclusive.contains($0) }
            picked.append(id)
        }
        store.draft.picks[question.id] = picked
    }
}

struct OptionRow: View {
    let option: SurveyOption
    let selected: Bool
    let multi: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol = option.symbol {
                    IconTile(symbol: symbol, size: 40, lit: selected)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(CB.text)
                        .multilineTextAlignment(.leading)
                    if let detail = option.detail {
                        Text(detail)
                            .font(.system(size: 14))
                            .foregroundStyle(CB.sub)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                ZStack {
                    Circle().stroke(selected ? Color.clear : Color.white.opacity(0.22), lineWidth: 2)
                    if selected {
                        Circle().fill(CB.brandDiagonal)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, option.detail == nil && option.symbol == nil ? 18 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? CB.surface2 : CB.surface))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(selected ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.stroke), lineWidth: selected ? 2 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("option.\(option.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct MultiTile: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(CB.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selected ? AnyShapeStyle(CB.brandDiagonal) : AnyShapeStyle(Color.white.opacity(0.25)))
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? CB.surface2 : CB.surface))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.stroke), lineWidth: selected ? 2 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: selected)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SliderQuestion: View {
    @Environment(AppStore.self) private var store
    let id: String
    let spec: SliderSpec

    var body: some View {
        let value = Binding<Double>(
            get: { store.draft.numbers[id] ?? spec.initial },
            set: { new in
                let stepped = (new / spec.step).rounded() * spec.step
                if stepped != store.draft.numbers[id] { Haptics.pick() }
                store.draft.numbers[id] = stepped
            }
        )
        VStack(spacing: 28) {
            Text(spec.format(value.wrappedValue))
                .font(CB.number(46))
                .foregroundStyle(CB.text)
                .contentTransition(.numericText(value: value.wrappedValue))
                .animation(.snappy, value: value.wrappedValue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .card()
            VStack(spacing: 10) {
                Slider(value: value, in: spec.min...spec.max, step: spec.step)
                    .tint(CB.pink)
                    .accessibilityIdentifier("slider.\(id)")
                HStack {
                    Text(spec.lowLabel)
                    Spacer()
                    Text(spec.highLabel)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(CB.faint)
            }
        }
        .onAppear {
            if store.draft.numbers[id] == nil { store.draft.numbers[id] = spec.initial }
        }
    }
}
