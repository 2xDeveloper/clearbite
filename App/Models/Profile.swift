import Foundation

/// The food triggers ClearBite tracks per person.
enum Trigger: String, Codable, CaseIterable, Identifiable {
    case dairy, whey, sugar, fried, chocolate, alcohol

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dairy: "Dairy"
        case .whey: "Whey protein"
        case .sugar: "Sugar & refined carbs"
        case .fried: "Greasy & fried"
        case .chocolate: "Chocolate"
        case .alcohol: "Alcohol"
        }
    }

    var short: String {
        switch self {
        case .dairy: "dairy"
        case .whey: "whey protein"
        case .sugar: "sugar"
        case .fried: "greasy food"
        case .chocolate: "chocolate"
        case .alcohol: "alcohol"
        }
    }

    var symbol: String {
        switch self {
        case .dairy: "cup.and.saucer.fill"
        case .whey: "dumbbell.fill"
        case .sugar: "cube.fill"
        case .fried: "frying.pan.fill"
        case .chocolate: "square.grid.3x2.fill"
        case .alcohol: "wineglass.fill"
        }
    }

    /// Why it's on anyone's list, in one line.
    var why: String {
        switch self {
        case .dairy: "Milk raises IGF-1, a hormone tied to oil and clogged pores. Skim milk shows the strongest link."
        case .whey: "Whey spikes insulin hard and is one of the most consistent links to breakouts."
        case .sugar: "Sugar and white carbs spike insulin, which drives oil and inflammation."
        case .fried: "Greasy, fried food is linked to more inflammation."
        case .chocolate: "A weak link on its own, mostly from its sugar and milk."
        case .alcohol: "Alcohol can raise inflammation and wreck sleep and hormones."
        }
    }
}

struct PlanStep: Codable, Equatable, Hashable {
    var title: String
    var detail: String
}

/// What the quiz turned into. The numbers drive every score; the words come from the AI when it's reachable.
struct SkinProfile: Codable, Equatable {
    var answers: SurveyAnswers
    /// How strongly each trigger counts for this person, from the quiz. 1 is average.
    var sensitivity: [String: Double]
    /// How breakout-prone their skin is overall. 1 is average.
    var tendency: Double
    var headline: String
    var acneType: String
    var summary: String
    var insights: [String]
    var plan: [PlanStep]
    var watch: [String: String]
    var fromAI: Bool
    var created: Date
    /// Which version of ProfileBuilder's rules made the numbers. Nil on profiles from the first version.
    var numbersVersion: Int? = nil

    func quizSensitivity(_ t: Trigger) -> Double { sensitivity[t.rawValue] ?? 1 }
}

/// How sensitive someone is, all sources combined: the quiz and what their check-ins showed.
struct Personal {
    var sensitivity: [Trigger: Double]
    var tendency: Double

    static let average = Personal(sensitivity: [:], tendency: 1)

    func factor(_ t: Trigger) -> Double { sensitivity[t] ?? 1 }
}

enum SensitivityWord {
    static func of(_ value: Double) -> String {
        switch value {
        case ..<0.9: "Low"
        case ..<1.1: "Normal"
        case ..<1.3: "High"
        default: "Very high"
        }
    }
}

/// Turns quiz answers into numbers, a summary for the AI, and words to use when the AI can't be reached.
enum ProfileBuilder {
    /// Bump when the rules below change. Saved profiles with an older version get their numbers worked out again.
    static let version = 2

    static func build(_ a: SurveyAnswers) -> SkinProfile {
        let sens = sensitivities(a)
        let tend = tendency(a)
        var profile = SkinProfile(
            answers: a,
            sensitivity: Dictionary(uniqueKeysWithValues: sens.map { ($0.key.rawValue, $0.value) }),
            tendency: tend,
            headline: "", acneType: "", summary: "", insights: [], plan: [], watch: [:],
            fromAI: false, created: Date(), numbersVersion: version
        )
        applyLocalWords(&profile)
        return profile
    }

    static func severityStep(_ a: SurveyAnswers) -> Int {
        switch a.pick("severity") {
        case "clear": 0
        case "mild": 1
        case "moderate": 2
        case "severe": 3
        default: 1
        }
    }

    static func isHormonal(_ a: SurveyAnswers) -> Bool {
        a.isAny("cycle", "yes", "sometimes") || a.has("zones", "jawline") || a.has("zones", "chin")
    }

    static func isInflamed(_ a: SurveyAnswers) -> Bool {
        a.has("types", "red") || a.has("types", "pus") || a.has("types", "cysts")
    }

    /// How much each trigger counts for this person, from 0.7 to 1.6 (1 is average). Kept modest on purpose:
    /// the quiz is a guess, and the engine only lets a trigger count up to 30% more. Check-ins can confirm it.
    static func sensitivities(_ a: SurveyAnswers) -> [Trigger: Double] {
        var s: [Trigger: Double] = [.dairy: 1, .whey: 1, .sugar: 1, .fried: 1, .chocolate: 0.95, .alcohol: 0.95]
        let sev = severityStep(a)

        // What they already suspect counts most.
        for suspect in a.picks("suspects") {
            if let t = Trigger(rawValue: suspect) { s[t, default: 1] += 0.25 }
        }
        // Jawline and chin breakouts and cycle flares point to hormones, which dairy, whey and sugar push on.
        if isHormonal(a) {
            s[.dairy, default: 1] += 0.1
            s[.sugar, default: 1] += 0.1
            s[.whey, default: 1] += 0.05
        }
        if isInflamed(a) {
            s[.sugar, default: 1] += 0.05
            s[.dairy, default: 1] += 0.05
        }
        // Eating a lot of something while breaking out a lot makes it a likely contributor.
        if a.isAny("dairy", "2_3", "4p"), sev >= 2 { s[.dairy, default: 1] += 0.05 }
        if a.isAny("milkType", "skim", "low") { s[.dairy, default: 1] += 0.05 }
        if a.isAny("whey", "weekly", "daily"), sev >= 1 { s[.whey, default: 1] += 0.1 }
        if (a.isAny("sugaryDrinks", "2_3", "4p") || a.isAny("sweets", "daily", "multi")), sev >= 2 { s[.sugar, default: 1] += 0.05 }
        if a.isAny("refined", "most") { s[.sugar, default: 1] += 0.03 }
        if a.isAny("fastFood", "4_6", "daily"), sev >= 2 { s[.fried, default: 1] += 0.05 }
        if a.isAny("chocolate", "daily"), sev >= 2 { s[.chocolate, default: 1] += 0.03 }
        if a.isAny("alcohol", "often") { s[.alcohol, default: 1] += 0.05 }

        return s.mapValues { min(1.6, max(0.7, $0)) }
    }

    /// How breakout-prone their skin is overall, from 0.85 to 1.2.
    static func tendency(_ a: SurveyAnswers) -> Double {
        var t: Double
        switch a.pick("severity") {
        case "clear": t = 0.9
        case "moderate": t = 1.05
        case "severe": t = 1.1
        default: t = 1.0
        }
        if a.pick("skinType") == "oily" { t += 0.03 } else if a.pick("skinType") == "combo" { t += 0.02 }
        if a.pick("family") == "yes" { t += 0.03 }
        if (a.number("stress") ?? 3) >= 4 { t += 0.02 }
        if (a.number("sleep") ?? 7) < 6 { t += 0.02 }
        if a.has("types", "cysts") { t += 0.03 }
        return min(1.2, max(0.85, t))
    }

    /// Works the numbers out again from saved answers when the rules change. Keeps the words.
    static func refreshNumbers(_ p: inout SkinProfile) {
        p.sensitivity = Dictionary(uniqueKeysWithValues: sensitivities(p.answers).map { ($0.key.rawValue, $0.value) })
        p.tendency = tendency(p.answers)
        p.numbersVersion = version
    }

    /// The numbers in words, sent to the AI with the quiz.
    static func facts(_ p: SkinProfile) -> String {
        let a = p.answers
        var lines = Trigger.allCases.map { t in
            String(format: "%@: %.2fx (%@)", t.short, p.quizSensitivity(t), SensitivityWord.of(p.quizSensitivity(t)).lowercased())
        }
        lines.insert(String(format: "Overall breakout tendency: %.2fx", p.tendency), at: 0)
        lines.append("Hormonal pattern: \(isHormonal(a) ? "likely" : "not obvious")")
        lines.append("Inflamed breakouts: \(isInflamed(a) ? "yes" : "no")")
        return lines.joined(separator: "\n")
    }

    // MARK: Words without the AI

    static func applyLocalWords(_ p: inout SkinProfile) {
        let a = p.answers
        let skin = ["oily": "Oily", "combo": "Combination", "normal": "Normal", "dry": "Dry", "sensitive": "Sensitive"][a.pick("skinType") ?? ""] ?? "Your"
        let top = Trigger.allCases
            .map { ($0, p.quizSensitivity($0)) }
            .filter { $0.1 > 1.1 }
            .sorted { $0.1 > $1.1 }
        if let first = top.first {
            p.headline = "\(skin), \(first.0.short)-sensitive skin"
        } else {
            p.headline = "\(skin) skin, no clear food trigger yet"
        }

        var type: String
        if a.has("types", "cysts") {
            type = "Deep, inflamed breakouts"
        } else if isInflamed(a) {
            type = "Inflamed breakouts"
        } else if a.has("types", "blackheads") || a.has("types", "whiteheads") {
            type = "Mostly clogged pores (comedonal)"
        } else {
            type = "Occasional breakouts"
        }
        if isHormonal(a) { type += ", hormonal pattern" }
        p.acneType = type

        let triggerWords = top.prefix(2).map { $0.0.short }
        if triggerWords.isEmpty {
            p.summary = "Nothing in your answers points to one food yet. Scan what you eat and answer your check-ins, and ClearBite will learn what your skin reacts to."
        } else {
            p.summary = "Your answers point to \(triggerWords.joined(separator: " and ")) as your most likely food triggers. ClearBite weighs those higher in every score and checks in after risky meals to confirm it."
        }

        var insights: [String] = []
        if a.isAny("sugaryDrinks", "2_3", "4p") { insights.append("You have \(a.pick("sugaryDrinks") == "4p" ? "4 or more" : "2 to 3") sugary drinks a day. Liquid sugar is one of the clearest diet links to breakouts.") }
        if a.isAny("milkType", "skim", "low") { insights.append("You drink lower-fat milk, the kind most linked to acne in studies.") }
        if a.isAny("whey", "weekly", "daily") { insights.append("Whey protein shows up again and again in acne studies. Your shakes are worth watching.") }
        if isHormonal(a) { insights.append("Jawline, chin or cycle breakouts usually mean hormones are involved, and sugar and dairy can push them further.") }
        if (a.number("sleep") ?? 7) < 6.5 { insights.append("Short sleep raises stress hormones that make breakouts worse.") }
        if a.isAny("veggies", "0_1") { insights.append("Few fruits and veggies means less fiber to slow sugar spikes.") }
        if a.isAny("fastFood", "4_6", "daily") { insights.append("Fast food most days adds up to a lot of greasy, high-sugar meals.") }
        if insights.isEmpty { insights.append("Your diet answers look balanced. Your scans and check-ins will show what matters for you.") }
        p.insights = Array(insights.prefix(5))

        var plan: [PlanStep] = []
        if a.isAny("sugaryDrinks", "1", "2_3", "4p") { plan.append(PlanStep(title: "Swap one sugary drink", detail: "Trade one a day for sparkling water or unsweetened tea.")) }
        if p.quizSensitivity(.dairy) > 1.1 { plan.append(PlanStep(title: "Test dairy", detail: "Cut milk for three weeks and watch your check-ins. Cheese and yogurt matter less.")) }
        if a.isAny("whey", "weekly", "daily") { plan.append(PlanStep(title: "Try a plant protein", detail: "Pea or soy protein instead of whey for a month.")) }
        if !(a.has("routine", "bpo") || a.has("routine", "bha") || a.has("routine", "retinoid")) {
            plan.append(PlanStep(title: "Add one active", detail: "A gentle benzoyl peroxide or salicylic acid cleanser helps most acne types."))
        }
        if (a.number("sleep") ?? 7) < 7 { plan.append(PlanStep(title: "Protect your sleep", detail: "Aim for 7 to 9 hours. It lowers the stress hormones behind breakouts.")) }
        if a.isAny("severity", "severe") || a.has("types", "cysts") || a.has("types", "marks") {
            plan.append(PlanStep(title: "See a dermatologist", detail: "Deep or scarring acne responds best to prescription treatment."))
        }
        plan.append(PlanStep(title: "Scan before you snack", detail: "Check foods you're unsure about and log what you eat, so check-ins can find your triggers."))
        p.plan = Array(plan.prefix(5))

        p.watch = Dictionary(uniqueKeysWithValues: top.map { ($0.0.rawValue, $0.0.why) })
    }

    /// A short description for every AI call after the quiz.
    static func promptSummary(_ p: SkinProfile, personal: Personal) -> String {
        let a = p.answers
        var parts: [String] = []
        if let skin = a.pick("skinType") { parts.append("Skin: \(skin)") }
        if let sev = a.pick("severity") { parts.append("Acne: \(sev); \(p.acneType)") }
        let sens = Trigger.allCases.map { t in String(format: "%@ %.1fx", t.short, personal.factor(t)) }.joined(separator: ", ")
        parts.append("Food sensitivity (1.0 is average): \(sens)")
        let suspects = a.picks("suspects").filter { $0 != "none" }
        if !suspects.isEmpty { parts.append("Suspects: \(suspects.joined(separator: ", "))") }
        if let goal = a.pick("goal") { parts.append("Goal: \(goal)") }
        return parts.joined(separator: ". ")
    }
}
