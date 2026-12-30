import Foundation
import Observation
import UIKit

/// Everything the app knows, saved as one JSON file on the phone. Nothing here leaves the phone except
/// what the AI calls send.
@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    var profile: SkinProfile? { didSet { save() } }
    var scans: [ScanRecord] = [] { didSet { save() } }
    var checkIns: [CheckIn] = [] { didSet { save() } }
    var settings = Settings() { didSet { save() } }
    var draft = SurveyAnswers() { didSet { save() } }

    // Screen state, not saved.
    var tab: AppTab = .scan
    var openCheckIn: UUID?
    var tipsLoading: Set<UUID> = []
    @ObservationIgnored private var loading = true

    private struct Saved: Codable {
        var profile: SkinProfile?
        var scans: [ScanRecord]
        var checkIns: [CheckIn]
        var settings: Settings
        var draft: SurveyAnswers?
    }

    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClearBite", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    nonisolated static var photoFolder: URL {
        let dir = folder.appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated private static var file: URL { folder.appendingPathComponent("state.json") }

    init() {
        #if DEBUG
        if TestHooks.args.contains("-resetAll") { try? FileManager.default.removeItem(at: Self.folder) }
        #endif
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            profile = saved.profile
            scans = saved.scans
            checkIns = saved.checkIns
            settings = saved.settings
            draft = saved.draft ?? SurveyAnswers()
        }
        loading = false
        if catchUp() { save() }
        #if DEBUG
        applyTestHooks()
        #endif
    }

    /// When an update changes the scoring, works the profile's numbers and every saved score out again, so old
    /// scans match new ones. Barcode explanations are cleared so they're rewritten for the new score.
    private func catchUp() -> Bool {
        var changed = false
        if var p = profile, p.numbersVersion != ProfileBuilder.version {
            ProfileBuilder.refreshNumbers(&p)
            profile = p
            changed = true
        }
        let who = personal
        for i in scans.indices where scans[i].engineVersion != AcneEngine.version {
            scans[i].assessment = AcneEngine.assess(scans[i].components, personal: who)
            scans[i].engineVersion = AcneEngine.version
            if scans[i].source == .barcode { scans[i].ai = nil }
            changed = true
        }
        return changed
    }

    private func save() {
        guard !loading else { return }
        let saved = Saved(profile: profile, scans: scans, checkIns: checkIns, settings: settings, draft: draft)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Who this person is

    var stats: [Trigger: TriggerStat] {
        var out = Dictionary(uniqueKeysWithValues: Trigger.allCases.map { ($0, TriggerStat(trigger: $0)) })
        for c in checkIns {
            guard let outcome = c.outcome else { continue }
            for t in c.triggerList {
                switch outcome {
                case .worse: out[t]?.worse += 1
                case .same: out[t]?.same += 1
                case .better: out[t]?.better += 1
                }
            }
        }
        return out
    }

    /// Quiz sensitivity times what check-ins showed.
    var personal: Personal {
        guard let profile else { return .average }
        let s = stats
        var sens: [Trigger: Double] = [:]
        for t in Trigger.allCases {
            sens[t] = min(2.0, max(0.5, profile.quizSensitivity(t) * (s[t]?.factor ?? 1)))
        }
        return Personal(sensitivity: sens, tendency: profile.tendency)
    }

    var promptSummary: String {
        guard let profile else { return "No profile yet." }
        var text = ProfileBuilder.promptSummary(profile, personal: personal)
        let learned = stats.values.filter { $0.total > 0 }.map { "\($0.trigger.short): breakouts after \($0.worse) of \($0.total) check-ins" }
        if !learned.isEmpty { text += ". From check-ins: " + learned.joined(separator: "; ") }
        return text
    }

    // MARK: The quiz

    func buildProfile(_ answers: SurveyAnswers) async -> SkinProfile {
        var p = ProfileBuilder.build(answers)
        do {
            let r = try await AIClient.profile(survey: Survey.transcript(answers), facts: ProfileBuilder.facts(p))
            if !r.headline.isEmpty { p.headline = r.headline }
            if !r.acneType.isEmpty { p.acneType = r.acneType }
            if !r.summary.isEmpty { p.summary = r.summary }
            if !r.insights.isEmpty { p.insights = Array(r.insights.prefix(5)) }
            if !r.plan.isEmpty { p.plan = r.plan.prefix(5).map { PlanStep(title: $0.title, detail: $0.detail) } }
            var watch: [String: String] = [:]
            for w in r.watchList where Trigger(rawValue: w.trigger) != nil { watch[w.trigger] = w.note }
            if !watch.isEmpty { p.watch = watch }
            p.fromAI = true
        } catch {
            // The numbers are all local, so the profile works without the AI. Only the words are simpler.
        }
        return p
    }

    func commitProfile(_ p: SkinProfile) {
        profile = p
        draft = SurveyAnswers()
        tab = .scan
    }

    // MARK: Scanning

    enum LookupOutcome: Equatable {
        case found(UUID)
        case notFound(String)
        case notProduct(String)
        case failed(String)
    }

    func lookup(_ raw: String) async -> LookupOutcome {
        guard let code = Barcode.productNumber(from: raw) else { return .notProduct(raw) }
        // The same thing scanned again within the hour opens the same result.
        if let recent = scans.first(where: { $0.barcode == code && $0.date.timeIntervalSinceNow > -3600 }) {
            return .found(recent.id)
        }
        do {
            guard let product = try await FoodDatabase.lookup(code) else { return .notFound(code) }
            let c = ProductAnalyzer.components(product)
            let record = ScanRecord(
                source: .barcode, title: product.name, brand: product.brand, barcode: code, imageURL: product.imageURL,
                ingredients: product.ingredients, serving: product.servingSize, components: c,
                assessment: AcneEngine.assess(c, personal: personal)
            )
            scans.insert(record, at: 0)
            return .found(record.id)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    enum PhotoError: LocalizedError {
        case notFood(String)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .notFood(let what): "That looks like \(what.lowercased()), not food. Try a photo of your meal, drink or its label."
            case .unreadable: "Couldn't read that photo. Try another one."
            }
        }
    }

    func analyzePhoto(_ data: Data, hint: String? = nil) async throws -> UUID {
        guard let jpeg = ImageTools.prepare(data, maxSide: 1024, quality: 0.72) else { throw PhotoError.unreadable }
        let r = try await AIClient.photo(jpeg: jpeg, profile: promptSummary, hint: hint)
        guard r.isFood else { throw PhotoError.notFood(r.title.isEmpty ? "something else" : r.title) }
        let c = r.engineComponents
        let id = UUID()
        let fileName = "\(id.uuidString).jpg"
        if let small = ImageTools.prepare(data, maxSide: 900, quality: 0.8) {
            try? small.write(to: Self.photoFolder.appendingPathComponent(fileName))
        }
        let record = ScanRecord(
            id: id, source: .photo, title: r.title.isEmpty ? "Your food" : r.title, photoFile: fileName, components: c,
            assessment: AcneEngine.assess(c, personal: personal),
            ai: AINote(summary: r.summary, tip: r.tip, swaps: Array(r.swaps.prefix(3)), fromAI: true),
            items: r.items.map { $0.portion.isEmpty ? $0.name : "\($0.name), \($0.portion)" },
            confidence: r.confidence
        )
        scans.insert(record, at: 0)
        return id
    }

    func scan(_ id: UUID?) -> ScanRecord? {
        guard let id else { return nil }
        return scans.first { $0.id == id }
    }

    /// The AI's explanation for a barcode result. Falls back to ClearBite's own words.
    func loadTip(_ id: UUID) async {
        guard let s = scan(id), s.ai == nil, !tipsLoading.contains(id) else { return }
        tipsLoading.insert(id)
        defer { tipsLoading.remove(id) }
        let factors = s.assessment.factors.map { "\($0.kind.title) (\($0.points > 0 ? "+" : "")\($0.points) points): \($0.detail)" }
        var note: AINote
        do {
            let r = try await AIClient.tip(
                name: s.title, brand: s.brand, ingredients: s.ingredients, serving: s.serving,
                risk: s.assessment.risk, average: s.assessment.averageRisk, factors: factors, profile: promptSummary
            )
            note = AINote(summary: r.summary, tip: r.tip, swaps: Array(r.swaps.prefix(3)), fromAI: true)
        } catch {
            note = LocalWords.note(for: s)
        }
        if let i = scans.firstIndex(where: { $0.id == id }) { scans[i].ai = note }
    }

    func deleteScan(_ id: UUID) {
        guard let i = scans.firstIndex(where: { $0.id == id }) else { return }
        if scans[i].eatenAt != nil { unmarkEaten(id) }
        if let file = scans[i].photoFile { try? FileManager.default.removeItem(at: Self.photoFolder.appendingPathComponent(file)) }
        scans.remove(at: i)
    }

    // MARK: Eating and check-ins

    /// Logs the food as eaten. Risky foods get a check-in; returns when the first one is due.
    @discardableResult
    func markEaten(_ id: UUID) -> Date? {
        guard let i = scans.firstIndex(where: { $0.id == id }) else { return nil }
        scans[i].eatenAt = Date()
        let s = scans[i]
        guard settings.remindersOn, s.risk >= settings.threshold else { return nil }
        let triggers = AcneEngine.triggersHit(s.assessment).map(\.rawValue)
        var kinds: [(CheckIn.Kind, Int)] = [(.short, settings.delayDays)]
        if settings.followUp { kinds.append((.long, 14)) }
        var firstDue: Date?
        for (kind, days) in kinds {
            let target: CheckIn
            if let j = checkIns.firstIndex(where: { $0.outcome == nil && $0.kind == kind && Calendar.current.isDateInToday($0.created) }) {
                checkIns[j].scanIDs.append(id)
                checkIns[j].foods.append(s.title)
                for t in triggers where !checkIns[j].triggers.contains(t) { checkIns[j].triggers.append(t) }
                target = checkIns[j]
            } else {
                target = CheckIn(created: Date(), due: dueDate(days: days), scanIDs: [id], foods: [s.title], triggers: triggers, kind: kind)
                checkIns.append(target)
            }
            Reminders.schedule(target)
            if kind == .short { firstDue = target.due }
        }
        return firstDue
    }

    func unmarkEaten(_ id: UUID) {
        if let i = scans.firstIndex(where: { $0.id == id }) { scans[i].eatenAt = nil }
        for c in checkIns where c.outcome == nil && c.scanIDs.contains(id) {
            guard let j = checkIns.firstIndex(where: { $0.id == c.id }) else { continue }
            let index = checkIns[j].scanIDs.firstIndex(of: id)!
            checkIns[j].scanIDs.remove(at: index)
            if index < checkIns[j].foods.count { checkIns[j].foods.remove(at: index) }
            if checkIns[j].scanIDs.isEmpty {
                Reminders.cancel(c.id)
                checkIns.remove(at: j)
            } else {
                let left = checkIns[j].scanIDs.compactMap { scan($0) }
                checkIns[j].triggers = Array(Set(left.flatMap { AcneEngine.triggersHit($0.assessment).map(\.rawValue) })).sorted()
                Reminders.schedule(checkIns[j])
            }
        }
    }

    func answer(_ id: UUID, _ outcome: CheckIn.Outcome) {
        guard let i = checkIns.firstIndex(where: { $0.id == id }) else { return }
        checkIns[i].outcome = outcome
        checkIns[i].answeredAt = Date()
        Reminders.cancel(id)
    }

    func dueDate(days: Int, from now: Date = Date()) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: now)) ?? now
        return cal.date(bySettingHour: settings.hour, minute: 0, second: 0, of: day) ?? day
    }

    var dueCheckIns: [CheckIn] { checkIns.filter(\.isDue).sorted { $0.due < $1.due } }
    var upcomingCheckIns: [CheckIn] { checkIns.filter { $0.outcome == nil && $0.due > Date() }.sorted { $0.due < $1.due } }
    var answeredCheckIns: [CheckIn] { checkIns.filter { $0.outcome != nil }.sorted { ($0.answeredAt ?? $0.due) > ($1.answeredAt ?? $1.due) } }

    func eatenToday() -> [ScanRecord] {
        scans.filter { $0.eatenAt.map { Calendar.current.isDateInToday($0) } ?? false }
    }

    // MARK: Everything

    func deleteEverything() {
        Reminders.cancelAll()
        try? FileManager.default.removeItem(at: Self.photoFolder)
        scans = []
        checkIns = []
        settings = Settings()
        draft = SurveyAnswers()
        profile = nil
        tab = .scan
    }

    #if DEBUG
    private func applyTestHooks() {
        let args = TestHooks.args
        if args.contains("-seedProfile"), profile == nil {
            profile = ProfileBuilder.build(TestHooks.seedAnswers)
            if TestHooks.mockAI, var p = profile {
                p.headline = "Oily, hormone-led, sugar-sensitive skin"
                p.fromAI = true
                profile = p
            }
        }
        if args.contains("-seedHistory"), scans.isEmpty {
            seedHistory()
        }
        if let t = TestHooks.value(after: "-tab"), let n = Int(t) {
            tab = [AppTab.scan, .history, .checkIns, .profile][max(0, min(3, n))]
        }
    }

    private func seedHistory() {
        let p = personal
        func record(_ title: String, _ brand: String?, _ c: Components, daysAgo: Double, eaten: Bool, source: ScanRecord.Source = .barcode, note: AINote? = nil) -> ScanRecord {
            var r = ScanRecord(source: source, title: title, brand: brand, components: c, assessment: AcneEngine.assess(c, personal: p), ai: note)
            r.date = Date().addingTimeInterval(-daysAgo * 86_400)
            if eaten { r.eatenAt = r.date }
            return r
        }
        func food(drink: Bool = false, _ fill: (inout Amounts) -> Void) -> Components {
            var a = Amounts()
            fill(&a)
            var c = Components()
            c.isDrink = drink
            c.amounts = a
            c.sugarGrams = a.sugar
            c.addedSugar = a.addedSugar >= 3
            return c
        }
        var coke = food(drink: true) { $0.carbs = 35; $0.gi = 63; $0.sugar = 35; $0.addedSugar = 35; $0.ultraProcessed = true }
        coke.notes = ["sugar": "35 g added sugar per 330 ml, in a drink, which hits fastest.", "processed": "Ultra-processed (NOVA group 4)."]
        let latte = food(drink: true) { $0.carbs = 40; $0.gi = 55; $0.sugar = 38; $0.addedSugar = 24; $0.milk = 300; $0.skimMilk = true; $0.satFat = 4 }
        let salmon = food { $0.carbs = 50; $0.gi = 70; $0.sugar = 4; $0.addedSugar = 2; $0.fiber = 5; $0.satFat = 3; $0.oilyFish = 120; $0.produce = 120 }
        let fries = food { $0.carbs = 40; $0.gi = 63; $0.fiber = 4; $0.satFat = 3; $0.deepFried = true; $0.ultraProcessed = true }
        let yogurt = food { $0.carbs = 6; $0.gi = 35; $0.sugar = 6; $0.yogurt = 170; $0.satFat = 0.5 }
        let items = [
            record("Coca-Cola Original Taste", "Coca-Cola", coke, daysAgo: 0.1, eaten: true),
            record("Caramel iced latte", nil, latte, daysAgo: 3.2, eaten: true, source: .photo,
                   note: AINote(summary: "Lower-fat milk plus caramel syrup: the two biggest diet links to breakouts in one cup.", tip: "Try it with oat milk and half the syrup.", swaps: ["Iced oat latte, no syrup", "Cold brew with a splash of milk"], fromAI: true)),
            record("Salmon rice bowl", nil, salmon, daysAgo: 1.1, eaten: true, source: .photo,
                   note: AINote(summary: "Omega-3 from the salmon and fiber from the veggies make this a skin-friendly meal.", tip: "A great pick. Brown rice would make it even better.", swaps: [], fromAI: true)),
            record("Waffle fries", "Chick-fil-A", fries, daysAgo: 5.3, eaten: true),
            record("Greek yogurt, plain", "Fage", yogurt, daysAgo: 6.2, eaten: false),
        ]
        scans = items
        let latteID = items[1].id, cokeID = items[0].id, friesID = items[3].id
        checkIns = [
            CheckIn(created: items[1].date, due: Date().addingTimeInterval(-3600), scanIDs: [latteID], foods: [items[1].title], triggers: ["dairy", "sugar"], kind: .short),
            CheckIn(created: items[0].date, due: dueDate(days: settings.delayDays), scanIDs: [cokeID], foods: [items[0].title], triggers: ["sugar"], kind: .short),
            CheckIn(created: items[3].date, due: items[3].date.addingTimeInterval(3 * 86_400), scanIDs: [friesID], foods: [items[3].title], triggers: ["fried", "sugar"], kind: .short,
                    outcome: .worse, answeredAt: items[3].date.addingTimeInterval(3 * 86_400 + 600)),
        ]
    }
    #endif
}

/// ClearBite's own words for a result, used when the AI can't be reached.
enum LocalWords {
    static func note(for s: ScanRecord) -> AINote {
        let top = s.assessment.factors.filter { $0.points > 0 }
        let helpers = s.assessment.factors.filter { $0.points < 0 }
        let summary: String
        if s.risk < 20 {
            summary = helpers.isEmpty ? "Nothing in this pushes breakouts much." : "Nothing in this pushes breakouts much, and the \(helpers.map { $0.kind.title.lowercased() }.joined(separator: " and ")) helps."
        } else if top.isEmpty {
            summary = helpers.isEmpty ? "Nothing in this is linked to breakouts." : "Nothing in this pushes breakouts, and the \(helpers.map { $0.kind.title.lowercased() }.joined(separator: " and ")) helps."
        } else {
            let names = top.prefix(2).map { $0.kind.title.lowercased() }
            summary = "Most of this score comes from \(names.joined(separator: " and "))."
        }
        let tip: String
        switch top.first?.kind {
        case .sugar?: tip = s.components.isDrink ? "Liquid sugar hits fastest. Have it with a meal, not on its own." : "Pair it with protein or fiber to soften the sugar spike."
        case .dairy?: tip = "If dairy shows up in your check-ins, try a plant-based version for a few weeks."
        case .whey?: tip = "A pea or soy protein gives you the same protein without the whey."
        case .refinedCarbs?: tip = "A whole-grain version keeps the craving and cuts the spike."
        case .fried?: tip = "Baked or air-fried versions keep most of the taste with less grease."
        case .chocolate?: tip = "Dark chocolate (70% or more) has less sugar and milk."
        case .alcohol?: tip = "Alternate with water and keep it to one or two."
        default: tip = s.risk < 34 ? "A good pick for your skin." : "Keep portions small and log it so check-ins can tell if it matters for you."
        }
        var swaps: [String] = []
        switch top.first?.kind {
        case .sugar?: swaps = s.components.isDrink ? ["Sparkling water with lime", "Unsweetened iced tea", "Zero-sugar version"] : ["Fruit with nuts", "Dark chocolate square"]
        case .dairy?: swaps = ["Oat milk version", "Almond milk version"]
        case .whey?: swaps = ["Pea protein", "Soy protein"]
        case .refinedCarbs?: swaps = ["Whole-grain version", "Brown rice or quinoa"]
        case .fried?: swaps = ["Baked version", "Air-fried at home"]
        case .chocolate?: swaps = ["85% dark chocolate"]
        case .alcohol?: swaps = ["Sparkling water with lime"]
        default: swaps = []
        }
        return AINote(summary: summary, tip: tip, swaps: swaps, fromAI: false)
    }
}

enum ImageTools {
    /// Shrinks a photo to fit maxSide and re-encodes it, which also strips location data.
    static func prepare(_ data: Data, maxSide: CGFloat, quality: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func load(_ file: String?) -> UIImage? {
        guard let file else { return nil }
        return UIImage(contentsOfFile: AppStore.photoFolder.appendingPathComponent(file).path)
    }
}
