import SwiftUI

/// The pause while the profile is built: a spinning ring and steps ticking off. The AI call runs underneath,
/// and the screen stays at least a few seconds so it doesn't flash past.
struct AnalyzingView: View {
    @Environment(AppStore.self) private var store
    let onDone: (SkinProfile) -> Void

    @State private var spin = false
    @State private var pulse = false
    @State private var done = 0

    private var steps: [String] {
        let count = Survey.visible(store.draft).filter { $0.isAnswered(store.draft) }.count
        return ["Reading your \(count) answers", "Matching them to diet and acne research", "Weighing your food triggers", "Writing your skin profile"]
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.06), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(AngularGradient(colors: [CB.violet.opacity(0), CB.violet, CB.pink], center: .center),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                AppMark(size: 70)
                    .scaleEffect(pulse ? 1.06 : 0.94)
            }
            .frame(width: 170, height: 170)

            Text("Building your skin profile")
                .font(CB.title(26))
                .foregroundStyle(CB.text)
                .padding(.top, 40)

            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                    HStack(spacing: 12) {
                        ZStack {
                            if i < done {
                                Circle().fill(CB.brandDiagonal)
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            } else if i == done {
                                ProgressView().controlSize(.small).tint(CB.sub)
                            } else {
                                Circle().stroke(Color.white.opacity(0.2), lineWidth: 1.5)
                            }
                        }
                        .frame(width: 22, height: 22)
                        Text(step)
                            .font(.system(size: 16, weight: i <= done ? .medium : .regular))
                            .foregroundStyle(i <= done ? CB.text : CB.faint)
                    }
                    .animation(.easeOut(duration: 0.3), value: done)
                }
            }
            .padding(.top, 30)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
        .onAppear {
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .task { await run() }
    }

    private func run() async {
        let answers = store.draft
        async let built = store.buildProfile(answers)
        for i in 1...3 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            done = i
        }
        let profile = await built
        done = 4
        Haptics.success()
        try? await Task.sleep(nanoseconds: 600_000_000)
        onDone(profile)
    }
}
