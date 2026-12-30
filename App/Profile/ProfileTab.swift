import SwiftUI

/// The skin profile, reminder settings, and data controls.
struct ProfileTab: View {
    @Environment(AppStore.self) private var store
    @State private var retaking = false
    @State private var confirmDelete = false
    @State private var showAbout = false
    @State private var previewSent = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let profile = store.profile {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(profile.headline)
                                .font(CB.title(28))
                                .foregroundStyle(CB.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(profile.acneType)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 30)
                                .background(Capsule().fill(CB.brand))
                        }
                        ProfileSections(profile: profile, personal: store.personal, stats: store.stats)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "Check-ins")
                        VStack(spacing: 0) {
                            Toggle("Remind me after risky foods", isOn: $store.settings.remindersOn)
                                .tint(CB.pink)
                                .padding(.vertical, 6)
                            if store.settings.remindersOn {
                                Divider().overlay(CB.stroke)
                                Picker("First check-in", selection: $store.settings.delayDays) {
                                    ForEach([2, 3, 4, 5, 7], id: \.self) { Text("After \($0) days").tag($0) }
                                }
                                .padding(.vertical, 4)
                                Divider().overlay(CB.stroke)
                                Toggle("Two-week follow-up too", isOn: $store.settings.followUp)
                                    .tint(CB.pink)
                                    .padding(.vertical, 6)
                                Divider().overlay(CB.stroke)
                                Picker("Which foods", selection: $store.settings.threshold) {
                                    Text("High risk only").tag(60)
                                    Text("Medium and high").tag(34)
                                }
                                .padding(.vertical, 4)
                                Divider().overlay(CB.stroke)
                                Picker("Time of day", selection: $store.settings.hour) {
                                    ForEach([8, 12, 15, 18, 20], id: \.self) { h in
                                        Text(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened)).tag(h)
                                    }
                                }
                                .padding(.vertical, 4)
                                Divider().overlay(CB.stroke)
                                Button {
                                    Task {
                                        if Reminders.promptsAllowed { await Reminders.request() }
                                        let sample = store.checkIns.last ?? CheckIn(created: Date().addingTimeInterval(-3 * 86_400), due: Date(), scanIDs: [], foods: ["Coca-Cola"], triggers: ["sugar"], kind: .short)
                                        Reminders.preview(sample)
                                        previewSent = true
                                    }
                                } label: {
                                    HStack {
                                        Text(previewSent ? "Sent. Lock your phone to see it." : "Send a test check-in in 5 seconds")
                                        Spacer()
                                        Image(systemName: "paperplane.fill")
                                    }
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(CB.pink)
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                        .font(.system(size: 15))
                        .card(padding: 14)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "More")
                        VStack(spacing: 0) {
                            row("arrow.counterclockwise", "Retake the skin quiz") {
                                if let p = store.profile { store.draft = p.answers }
                                retaking = true
                            }
                                .accessibilityIdentifier("retakeQuiz")
                            Divider().overlay(CB.stroke).padding(.leading, 40)
                            row("info.circle", "How scores work") { showAbout = true }
                            Divider().overlay(CB.stroke).padding(.leading, 40)
                            row("lock.shield", "Privacy policy") {
                                UIApplication.shared.open(ServerConfig.baseURL.appendingPathComponent("privacy"))
                            }
                            Divider().overlay(CB.stroke).padding(.leading, 40)
                            row("trash", "Delete all my data", tint: CB.high) { confirmDelete = true }
                        }
                        .card(padding: 8)
                    }

                    Disclaimer()
                    Text("ClearBite \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                        .font(.system(size: 12))
                        .foregroundStyle(CB.faint)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(CB.bg.ignoresSafeArea())
            .navigationTitle("Profile")
        }
        .fullScreenCover(isPresented: $retaking) {
            OnboardingFlow(retake: true) { retaking = false }
                .environment(store)
        }
        .sheet(isPresented: $showAbout) { AboutScores() }
        .confirmationDialog("Delete everything?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete all my data", role: .destructive) { store.deleteEverything() }
        } message: {
            Text("Your quiz, profile, scans, photos and check-ins will be erased from this phone. This can't be undone.")
        }
    }

    private func row(_ symbol: String, _ title: String, tint: Color = CB.text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint == CB.text ? CB.sub : tint).frame(width: 26)
                Text(title).font(.system(size: 16)).foregroundStyle(tint)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(CB.faint)
            }
            .padding(.horizontal, 8)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct AboutScores: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    para("What the number means", "Your acne-risk score is how hard a food pushes on breakouts for you, from 0 to 100%. Under 34% is low, 34 to 59% is medium, and 60% or more is high. Most whole foods score low.")
                    para("Where it comes from", "Barcodes are looked up in Open Food Facts, a free public food database, and ClearBite reads the nutrition facts and ingredients for one serving. For photos, AI estimates the amounts in your food: grams of carbs and sugar, millilitres of milk and so on. ClearBite does the math the same way for both.")
                    para("What counts", "The research links acne most clearly to blood sugar spikes (glycemic load) and added sugar, especially in drinks, plus milk (lower-fat milk most of all) and whey protein. Cheese and yogurt count less. Grease, chocolate and alcohol only nudge the score, and plain meat, eggs and fish barely move it. Omega-3 fish, fiber and vegetables lower it.")
                    para("Why yours is different", "Your quiz sets how sensitive you are to each trigger, which can make it count up to 30% more or 25% less for you. Every check-in you answer nudges that, so scores get more personal over time.")
                    para("What it isn't", "Food is one part of acne, next to hormones, genetics, sleep, stress and skincare. ClearBite is an estimate, not a diagnosis. If your acne is painful, deep or scarring, a dermatologist can help a lot.")
                }
                .padding(22)
            }
            .background(CB.bg.ignoresSafeArea())
            .navigationTitle("How scores work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationBackground(CB.bg)
    }

    private func para(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.text)
            Text(text).font(.system(size: 15)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
        }
    }
}
