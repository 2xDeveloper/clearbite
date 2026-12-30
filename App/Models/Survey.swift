import Foundation

/// The five parts of the first-run quiz.
enum SurveySection: String, CaseIterable, Codable {
    case you, skin, diet, life, routine

    var title: String {
        switch self {
        case .you: "About you"
        case .skin: "Your skin"
        case .diet: "Your diet"
        case .life: "Your lifestyle"
        case .routine: "Your routine"
        }
    }

    var symbol: String {
        switch self {
        case .you: "person.fill"
        case .skin: "face.smiling"
        case .diet: "fork.knife"
        case .life: "moon.stars.fill"
        case .routine: "drop.fill"
        }
    }

    var intro: String {
        switch self {
        case .you: "A few basics. Age and hormones change how skin reacts to food."
        case .skin: "Your breakouts tell us a lot: what kind, where, and how long."
        case .diet: "This is the part ClearBite scores, so it matters most. Go with a normal week."
        case .life: "Sleep, stress and sweat can make the same food hit harder."
        case .routine: "Last part. What you already do for your skin."
        }
    }
}

struct SurveyOption: Identifiable, Hashable {
    let id: String
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
}

struct SliderSpec {
    let min: Double
    let max: Double
    let step: Double
    let initial: Double
    let lowLabel: String
    let highLabel: String
    let format: (Double) -> String
}

enum QuestionKind {
    case single
    case multi
    case slider(SliderSpec)
    case faceMap
}

struct SurveyQuestion: Identifiable {
    let id: String
    let section: SurveySection
    let title: String
    var subtitle: String? = nil
    let kind: QuestionKind
    var options: [SurveyOption] = []
    var showIf: ((SurveyAnswers) -> Bool)? = nil

    func isAnswered(_ answers: SurveyAnswers) -> Bool {
        switch kind {
        case .single, .multi, .faceMap: !(answers.picks[id] ?? []).isEmpty
        case .slider: answers.numbers[id] != nil
        }
    }

    /// The answer in words, for the AI and the profile screen.
    func describe(_ answers: SurveyAnswers) -> String? {
        switch kind {
        case .single, .multi:
            let picked = answers.picks(id)
            guard !picked.isEmpty else { return nil }
            return picked.compactMap { p in options.first { $0.id == p }?.title }.joined(separator: ", ")
        case .faceMap:
            let picked = answers.picks(id)
            guard !picked.isEmpty else { return nil }
            return picked.map { FaceZone.title(for: $0) }.joined(separator: ", ")
        case .slider(let spec):
            return answers.number(id).map(spec.format)
        }
    }
}

/// Everything the person picked. Saved as they go, so quitting halfway doesn't lose it.
struct SurveyAnswers: Codable, Equatable {
    var picks: [String: [String]] = [:]
    var numbers: [String: Double] = [:]

    func pick(_ id: String) -> String? { picks[id]?.first }
    func picks(_ id: String) -> [String] { picks[id] ?? [] }
    func number(_ id: String) -> Double? { numbers[id] }
    func has(_ id: String, _ option: String) -> Bool { picks(id).contains(option) }
    func isAny(_ id: String, _ options: String...) -> Bool { options.contains(pick(id) ?? "") }
}

enum FaceZone {
    static let face: [(id: String, title: String)] = [
        ("forehead", "Forehead"), ("nose", "Nose / T-zone"), ("cheeks", "Cheeks"), ("jawline", "Jawline"), ("chin", "Chin"),
    ]
    static let body: [(id: String, title: String)] = [("neck", "Neck"), ("chest", "Chest"), ("back", "Back"), ("shoulders", "Shoulders")]

    static func title(for id: String) -> String {
        (face + body).first { $0.id == id }?.title ?? id
    }
}

/// The whole quiz, in order. Questions with showIf are skipped when it says no.
enum Survey {
    static let questions: [SurveyQuestion] = [
        // About you
        SurveyQuestion(id: "age", section: .you, title: "How old are you?", kind: .single, options: [
            .init(id: "u16", title: "Under 16"), .init(id: "16_19", title: "16 to 19"), .init(id: "20_24", title: "20 to 24"),
            .init(id: "25_34", title: "25 to 34"), .init(id: "35p", title: "35 or older"),
        ]),
        SurveyQuestion(id: "sex", section: .you, title: "What's your sex?", subtitle: "Hormones play a big part in breakouts.", kind: .single, options: [
            .init(id: "female", title: "Female"), .init(id: "male", title: "Male"), .init(id: "private", title: "Prefer not to say"),
        ]),
        SurveyQuestion(id: "cycle", section: .you, title: "Do your breakouts follow your period?", kind: .single, options: [
            .init(id: "yes", title: "Yes, almost every month"), .init(id: "sometimes", title: "Sometimes"),
            .init(id: "no", title: "No"), .init(id: "na", title: "Doesn't apply or not sure"),
        ], showIf: { $0.pick("sex") != "male" }),

        // Your skin
        SurveyQuestion(id: "skinType", section: .skin, title: "What's your skin type?", kind: .single, options: [
            .init(id: "oily", title: "Oily", detail: "Shiny by midday", symbol: "drop.fill"),
            .init(id: "combo", title: "Combination", detail: "Oily T-zone, drier cheeks", symbol: "circle.lefthalf.filled"),
            .init(id: "normal", title: "Normal", detail: "Rarely oily or tight", symbol: "circle"),
            .init(id: "dry", title: "Dry", detail: "Feels tight, can flake", symbol: "sun.max.fill"),
            .init(id: "sensitive", title: "Sensitive", detail: "Stings or reddens easily", symbol: "hand.raised.fill"),
        ]),
        SurveyQuestion(id: "severity", section: .skin, title: "How's your acne right now?", kind: .single, options: [
            .init(id: "clear", title: "Almost clear", detail: "A spot here and there", symbol: "sparkles"),
            .init(id: "mild", title: "Mild", detail: "A few pimples most weeks", symbol: "circle.dotted"),
            .init(id: "moderate", title: "Moderate", detail: "Pimples most days, some red and sore", symbol: "circle.grid.2x2.fill"),
            .init(id: "severe", title: "Severe", detail: "Lots of painful or deep breakouts", symbol: "flame.fill"),
        ]),
        SurveyQuestion(id: "types", section: .skin, title: "What kind of breakouts do you get?", subtitle: "Pick all that apply.", kind: .multi, options: [
            .init(id: "blackheads", title: "Blackheads"), .init(id: "whiteheads", title: "Whiteheads"),
            .init(id: "red", title: "Red bumps"), .init(id: "pus", title: "Pus-filled pimples"),
            .init(id: "cysts", title: "Deep, painful cysts"), .init(id: "marks", title: "Dark marks or scars"),
        ]),
        SurveyQuestion(id: "zones", section: .skin, title: "Where do you break out?", subtitle: "Tap every spot that applies.", kind: .faceMap),
        SurveyQuestion(id: "duration", section: .skin, title: "How long have you had acne?", kind: .single, options: [
            .init(id: "new", title: "Less than 6 months"), .init(id: "6_12", title: "6 to 12 months"),
            .init(id: "1_3", title: "1 to 3 years"), .init(id: "3p", title: "More than 3 years"),
        ]),
        SurveyQuestion(id: "family", section: .skin, title: "Did a parent or sibling have bad acne?", subtitle: "Acne runs in families.", kind: .single, options: [
            .init(id: "yes", title: "Yes"), .init(id: "no", title: "No"), .init(id: "unsure", title: "Not sure"),
        ]),

        // Your diet
        SurveyQuestion(id: "dairy", section: .diet, title: "How much dairy do you have a day?", subtitle: "Milk, cheese, yogurt, ice cream, milky coffee.", kind: .single, options: [
            .init(id: "0", title: "None"), .init(id: "1", title: "About 1 serving"),
            .init(id: "2_3", title: "2 to 3 servings"), .init(id: "4p", title: "4 or more"),
        ]),
        SurveyQuestion(id: "milkType", section: .diet, title: "Which milk do you usually drink?", kind: .single, options: [
            .init(id: "skim", title: "Skim or fat-free"), .init(id: "low", title: "Low-fat (1% or 2%)"),
            .init(id: "whole", title: "Whole milk"), .init(id: "plant", title: "Plant milk (oat, almond, soy)"),
            .init(id: "none", title: "I don't drink milk"),
        ], showIf: { $0.pick("dairy") != "0" }),
        SurveyQuestion(id: "whey", section: .diet, title: "Protein shakes or bars?", subtitle: "Most are made with whey.", kind: .single, options: [
            .init(id: "never", title: "Never"), .init(id: "sometimes", title: "Now and then"),
            .init(id: "weekly", title: "A few times a week"), .init(id: "daily", title: "Every day"),
        ]),
        SurveyQuestion(id: "sugaryDrinks", section: .diet, title: "Sugary drinks a day?", subtitle: "Soda, juice, energy drinks, sweet tea, sweet coffee.", kind: .single, options: [
            .init(id: "0", title: "None"), .init(id: "1", title: "1"), .init(id: "2_3", title: "2 to 3"), .init(id: "4p", title: "4 or more"),
        ]),
        SurveyQuestion(id: "sweets", section: .diet, title: "Sweets and desserts?", kind: .single, options: [
            .init(id: "rarely", title: "Rarely"), .init(id: "weekly", title: "A few times a week"),
            .init(id: "daily", title: "Every day"), .init(id: "multi", title: "More than once a day"),
        ]),
        SurveyQuestion(id: "refined", section: .diet, title: "White bread, pasta, rice or chips?", kind: .single, options: [
            .init(id: "rarely", title: "Rarely"), .init(id: "some", title: "At some meals"), .init(id: "most", title: "At most meals"),
        ]),
        SurveyQuestion(id: "fastFood", section: .diet, title: "Fast food or fried food a week?", kind: .single, options: [
            .init(id: "0_1", title: "0 to 1 times"), .init(id: "2_3", title: "2 to 3 times"),
            .init(id: "4_6", title: "4 to 6 times"), .init(id: "daily", title: "Most days"),
        ]),
        SurveyQuestion(id: "chocolate", section: .diet, title: "Chocolate?", kind: .single, options: [
            .init(id: "rarely", title: "Rarely"), .init(id: "weekly", title: "Every week"), .init(id: "daily", title: "Most days"),
        ]),
        SurveyQuestion(id: "veggies", section: .diet, title: "Fruit and veggies a day?", kind: .single, options: [
            .init(id: "0_1", title: "0 to 1 servings"), .init(id: "2_3", title: "2 to 3"),
            .init(id: "4_5", title: "4 to 5"), .init(id: "6p", title: "6 or more"),
        ]),
        SurveyQuestion(id: "fish", section: .diet, title: "Oily fish like salmon or sardines?", kind: .single, options: [
            .init(id: "rarely", title: "Rarely or never"), .init(id: "monthly", title: "A few times a month"), .init(id: "weekly", title: "Every week"),
        ]),
        SurveyQuestion(id: "alcohol", section: .diet, title: "Alcohol?", kind: .single, options: [
            .init(id: "never", title: "Never"), .init(id: "sometimes", title: "Once in a while"),
            .init(id: "weekly", title: "Most weeks"), .init(id: "often", title: "Several times a week"),
        ], showIf: { $0.pick("age") != "u16" }),
        SurveyQuestion(id: "suspects", section: .diet, title: "Any foods you already suspect?", subtitle: "Pick all that apply. ClearBite will watch these closer.", kind: .multi, options: [
            .init(id: "dairy", title: "Dairy"), .init(id: "sugar", title: "Sugar and sweets"), .init(id: "chocolate", title: "Chocolate"),
            .init(id: "fried", title: "Greasy or fast food"), .init(id: "whey", title: "Protein shakes"), .init(id: "alcohol", title: "Alcohol"),
            .init(id: "spicy", title: "Spicy food"), .init(id: "caffeine", title: "Caffeine"), .init(id: "gluten", title: "Gluten"),
            .init(id: "none", title: "Not sure yet"),
        ]),

        // Your lifestyle
        SurveyQuestion(id: "sleep", section: .life, title: "How much do you sleep?", subtitle: "On a normal night.", kind: .slider(SliderSpec(
            min: 4, max: 10, step: 0.5, initial: 7, lowLabel: "4 h", highLabel: "10 h",
            format: { $0 >= 10 ? "10+ hours" : ($0.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int($0)) hours" : String(format: "%.1f hours", $0)) }
        ))),
        SurveyQuestion(id: "stress", section: .life, title: "How stressed are you lately?", kind: .slider(SliderSpec(
            min: 1, max: 5, step: 1, initial: 3, lowLabel: "Chill", highLabel: "Maxed out",
            format: { ["Very low", "Low", "Medium", "High", "Very high"][max(0, min(4, Int($0) - 1))] }
        ))),
        SurveyQuestion(id: "water", section: .life, title: "Glasses of water a day?", kind: .slider(SliderSpec(
            min: 0, max: 12, step: 1, initial: 5, lowLabel: "0", highLabel: "12+",
            format: { $0 >= 12 ? "12+ glasses" : "\(Int($0)) glass\(Int($0) == 1 ? "" : "es")" }
        ))),
        SurveyQuestion(id: "exercise", section: .life, title: "How often do you work out?", kind: .single, options: [
            .init(id: "rarely", title: "Rarely"), .init(id: "1_2", title: "1 to 2 times a week"),
            .init(id: "3_5", title: "3 to 5 times a week"), .init(id: "daily", title: "Every day"),
        ]),
        SurveyQuestion(id: "shower", section: .life, title: "Do you shower soon after sweating?", kind: .single, options: [
            .init(id: "always", title: "Right away"), .init(id: "sometimes", title: "Sometimes"), .init(id: "rarely", title: "Usually not"),
        ]),
        SurveyQuestion(id: "pillow", section: .life, title: "How often do you change your pillowcase?", kind: .single, options: [
            .init(id: "twice", title: "Twice a week or more"), .init(id: "weekly", title: "Every week"),
            .init(id: "biweekly", title: "Every two weeks"), .init(id: "rarely", title: "Less often"),
        ]),
        SurveyQuestion(id: "touch", section: .life, title: "Do you touch your face a lot?", subtitle: "Including resting your phone or hand on it.", kind: .single, options: [
            .init(id: "often", title: "All the time"), .init(id: "sometimes", title: "Sometimes"), .init(id: "rarely", title: "Rarely"),
        ]),

        // Your routine
        SurveyQuestion(id: "routine", section: .routine, title: "What's in your routine?", subtitle: "Pick all that apply.", kind: .multi, options: [
            .init(id: "cleanser", title: "Cleanser"), .init(id: "moisturizer", title: "Moisturizer"), .init(id: "sunscreen", title: "Sunscreen"),
            .init(id: "bha", title: "Salicylic acid"), .init(id: "bpo", title: "Benzoyl peroxide"), .init(id: "retinoid", title: "Retinoid or adapalene"),
            .init(id: "azelaic", title: "Azelaic acid"), .init(id: "niacinamide", title: "Niacinamide"), .init(id: "nothing", title: "Nothing yet"),
        ]),
        SurveyQuestion(id: "treatment", section: .routine, title: "Are you treating acne with a doctor?", kind: .single, options: [
            .init(id: "no", title: "No"), .init(id: "topical", title: "Yes, creams or gels"),
            .init(id: "oral", title: "Yes, pills", detail: "Antibiotics, birth control, isotretinoin and so on"),
            .init(id: "private", title: "Prefer not to say"),
        ]),
        SurveyQuestion(id: "makeup", section: .routine, title: "Makeup or heavy sunscreen?", kind: .single, options: [
            .init(id: "daily", title: "Every day"), .init(id: "sometimes", title: "Sometimes"), .init(id: "never", title: "Never"),
        ]),
        SurveyQuestion(id: "goal", section: .routine, title: "What do you want most?", kind: .single, options: [
            .init(id: "fewer", title: "Fewer breakouts", symbol: "sparkles"),
            .init(id: "triggers", title: "Find my food triggers", symbol: "magnifyingglass"),
            .init(id: "marks", title: "Fade marks and scars", symbol: "circle.lefthalf.striped.horizontal"),
            .init(id: "curious", title: "Just curious", symbol: "questionmark.circle"),
        ]),
    ]

    static func visible(_ answers: SurveyAnswers) -> [SurveyQuestion] {
        questions.filter { $0.showIf?(answers) ?? true }
    }

    /// Every answer as "Question: answer" lines, for the AI.
    static func transcript(_ answers: SurveyAnswers) -> String {
        visible(answers).compactMap { q in q.describe(answers).map { "\(q.title) \($0)" } }.joined(separator: "\n")
    }
}
