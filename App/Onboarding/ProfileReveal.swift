import SwiftUI

/// The payoff at the end of the quiz.
struct ProfileReveal: View {
    let profile: SkinProfile
    let onStart: () -> Void
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("YOUR SKIN PROFILE")
                            .font(.system(size: 13, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(CB.faint)
                        Text(profile.headline)
                            .font(CB.title(34))
                            .foregroundStyle(CB.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("profileHeadline")
                        Text(profile.acneType)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 30)
                            .background(Capsule().fill(CB.brand))
                    }
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 12)

                    ProfileSections(profile: profile, personal: Personal(
                        sensitivity: Dictionary(uniqueKeysWithValues: Trigger.allCases.map { ($0, profile.quizSensitivity($0)) }),
                        tendency: profile.tendency
                    ))
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 24)

                    Disclaimer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 24)
                .padding(.bottom, 20)
            }
            PrimaryButton(title: "Start scanning", symbol: "barcode.viewfinder", action: onStart)
                .accessibilityIdentifier("startScanning")
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.1)) { shown = true }
        }
    }
}

/// Summary, trigger bars, insights and plan. Shared by the reveal and the Profile tab.
struct ProfileSections: View {
    let profile: SkinProfile
    let personal: Personal
    var stats: [Trigger: TriggerStat] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(profile.summary)
                .font(.system(size: 17))
                .foregroundStyle(CB.sub)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Your food triggers")
                VStack(spacing: 16) {
                    ForEach(Trigger.allCases.sorted { personal.factor($0) > personal.factor($1) }) { t in
                        TriggerBar(trigger: t, value: personal.factor(t), note: profile.watch[t.rawValue], stat: stats[t])
                    }
                }
                .card()
            }

            if !profile.insights.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "What stands out")
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(profile.insights, id: \.self) { line in
                            HStack(alignment: .top, spacing: 12) {
                                Circle().fill(CB.brandDiagonal).frame(width: 8, height: 8).padding(.top, 7)
                                Text(line).font(.system(size: 15)).foregroundStyle(CB.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .card()
                }
            }

            if !profile.plan.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "Your plan")
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(Array(profile.plan.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .top, spacing: 14) {
                                Text("\(i + 1)")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(CB.brandDiagonal))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(step.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text)
                                    Text(step.detail).font(.system(size: 14)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .card()
                }
            }
        }
    }
}

struct TriggerBar: View {
    let trigger: Trigger
    let value: Double
    var note: String?
    var stat: TriggerStat?

    private var colors: [Color] {
        switch value {
        case ..<0.9: RiskLevel.low.gradient
        case ..<1.1: [CB.violet.opacity(0.7), CB.violet]
        case ..<1.35: RiskLevel.medium.gradient
        default: RiskLevel.high.gradient
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: trigger.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CB.sub)
                    .frame(width: 20)
                Text(trigger.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(CB.text)
                Spacer()
                Text(SensitivityWord.of(value))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.last ?? CB.sub)
            }
            GradientBar(value: (value - 0.5) / 1.5, height: 7, colors: colors)
            if let stat, stat.total > 0 {
                Text("Check-ins: breakouts after \(stat.worse) of \(stat.total)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CB.faint)
            } else if let note, value > 1.1 {
                Text(note).font(.system(size: 13)).foregroundStyle(CB.faint).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
