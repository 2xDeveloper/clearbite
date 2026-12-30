import SwiftUI

/// First run: welcome, the quiz, a privacy and reminders step, the analysis, then the profile reveal.
/// Also used to retake the quiz from Profile (starting at the quiz with the old answers filled in).
struct OnboardingFlow: View {
    @Environment(AppStore.self) private var store
    var retake = false
    var onClose: (() -> Void)? = nil

    enum Step: Equatable { case welcome, survey, ready, analyzing, reveal }
    @State private var step: Step = .welcome
    @State private var built: SkinProfile?

    var body: some View {
        ZStack {
            CB.bg.ignoresSafeArea()
            switch step {
            case .welcome:
                WelcomeView { go(.survey) }
                    .transition(.opacity)
            case .survey:
                SurveyFlow(onDone: { go(.ready) }, onExit: { retake ? onClose?() : go(.welcome) })
                    .transition(.opacity)
            case .ready:
                ReadyView(onBack: { go(.survey) }, onGo: { go(.analyzing) })
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            case .analyzing:
                AnalyzingView { profile in
                    built = profile
                    go(.reveal)
                }
                .transition(.opacity)
            case .reveal:
                if let built {
                    ProfileReveal(profile: built) {
                        store.commitProfile(built)
                        onClose?()
                    }
                    .transition(.opacity)
                }
            }
        }
        .onAppear {
            if retake { step = .survey }
        }
    }

    private func go(_ next: Step) {
        withAnimation(.easeInOut(duration: 0.35)) { step = next }
    }
}

struct WelcomeView: View {
    let onStart: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 20)
            AppMark(size: 76)
                .opacity(appeared ? 1 : 0)
                .scaleEffect(appeared ? 1 : 0.8)
            Text("ClearBite")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(CB.sub)
                .padding(.top, 22)
            Text("Find the foods behind your breakouts.")
                .font(CB.title(38))
                .foregroundStyle(CB.text)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 18) {
                feature("barcode.viewfinder", "Scan any barcode or snap a photo", "Get your personal acne-risk score in seconds.")
                feature("person.text.rectangle.fill", "Scored for your skin", "A 3-minute quiz tunes every score to you.")
                feature("bell.badge.fill", "Check-ins that learn", "After risky foods, we ask how your skin's doing, and get smarter.")
            }
            .padding(.top, 34)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 16)

            Spacer(minLength: 24)
            PrimaryButton(title: "Start my skin quiz", symbol: "arrow.right", action: onStart)
                .accessibilityIdentifier("startQuiz")
            Text("About 3 minutes. Your answers stay on your phone.")
                .font(.system(size: 13))
                .foregroundStyle(CB.faint)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.8).delay(0.1)) { appeared = true }
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: symbol, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text)
                Text(detail).font(.system(size: 14)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The logo: a gradient circle with a bite out of it and a sparkle.
struct AppMark: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle()
                .fill(CB.brandDiagonal)
                .mask(
                    ZStack {
                        Circle()
                        Circle().frame(width: size * 0.42).offset(x: size * 0.42, y: -size * 0.36).blendMode(.destinationOut)
                        Circle().frame(width: size * 0.3).offset(x: size * 0.2, y: -size * 0.48).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                )
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(.white)
                .offset(x: -size * 0.04, y: size * 0.04)
        }
        .frame(width: size, height: size)
    }
}

/// After the last question: what happens to the answers, and whether to turn on check-ins.
struct ReadyView: View {
    @Environment(AppStore.self) private var store
    let onBack: () -> Void
    let onGo: () -> Void
    @State private var working = false

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(CB.sub)
                        .frame(width: 44, height: 44)
                }
                Spacer()
            }
            .padding(.horizontal, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    IconTile(symbol: "checkmark", size: 64)
                    Text("That's everything.")
                        .font(CB.title(32))
                        .foregroundStyle(CB.text)
                    Text("ClearBite will turn your answers into a skin profile and tune every score to you.")
                        .font(.system(size: 17))
                        .foregroundStyle(CB.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            IconTile(symbol: "bell.badge.fill", size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Check in after risky foods").font(.system(size: 16, weight: .semibold))
                                Text("A few days after a high-risk food, we'll ask if you broke out. That's how ClearBite learns your real triggers.")
                                    .font(.system(size: 14)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Toggle("Send me check-ins", isOn: $store.settings.remindersOn)
                            .font(.system(size: 15, weight: .medium))
                            .tint(CB.pink)
                            .accessibilityIdentifier("remindersToggle")
                    }
                    .card()

                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "lock.fill").foregroundStyle(CB.sub).padding(.top, 2)
                        Text("Your answers are saved on your phone. To write your profile, a summary goes to our AI (OpenAI) and isn't stored or used for training.")
                            .font(.system(size: 13)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }

            PrimaryButton(title: "Build my skin profile", symbol: "sparkles", busy: working) {
                working = true
                Task {
                    if store.settings.remindersOn, Reminders.promptsAllowed { await Reminders.request() }
                    onGo()
                }
            }
            .accessibilityIdentifier("buildProfile")
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
    }
}
