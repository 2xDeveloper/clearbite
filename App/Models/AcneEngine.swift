import Foundation

/// The real amounts in one portion that matter for acne, for the whole portion as eaten. Barcodes fill these from
/// the nutrition facts and ingredients; photos fill them from the AI's estimates. Scoring works from these numbers.
struct Amounts: Codable, Equatable {
    /// Grams of digestible carbs (total carbs minus fiber).
    var carbs: Double = 0
    /// Glycemic index of those carbs, 0 to 100.
    var gi: Double = 0
    /// Grams of all sugars.
    var sugar: Double = 0
    /// Grams of added or free sugar: sugar, syrups, honey, and the sugar in juice and soda.
    var addedSugar: Double = 0
    var fiber: Double = 0
    var satFat: Double = 0
    var deepFried = false
    /// Millilitres of liquid cow's milk, including the milk in lattes, shakes and cereal.
    var milk: Double = 0
    var skimMilk = false
    var cheese: Double = 0
    var yogurt: Double = 0
    var iceCream: Double = 0
    /// Grams of butter, cream, sour cream, cream cheese and milk solids.
    var otherDairy: Double = 0
    /// Grams of whey or milk protein from protein powders, shakes and bars.
    var whey: Double = 0
    var chocolate: Double = 0
    /// Standard drinks (a 12 oz beer, a 5 oz glass of wine or a 1.5 oz shot is one).
    var alcohol: Double = 0
    var oilyFish: Double = 0
    /// Grams of vegetables, fruit, beans and lentils.
    var produce: Double = 0
    var ultraProcessed = false

    var glycemicLoad: Double { max(0, carbs) * max(0, min(100, gi)) / 100 }

    /// All the dairy as millilitres of milk, weighted by how strongly each kind is tied to breakouts in studies:
    /// lower-fat milk most, then milk, cheese (it takes a lot of milk to make), ice cream, then yogurt.
    var milkEquivalent: Double {
        max(0, milk) * (skimMilk ? 1.4 : 1) + max(0, cheese) * 1.5 + max(0, yogurt) * 0.4 + max(0, iceCream) * 0.6 + max(0, otherDairy)
    }
}

extension Amounts {
    /// Missing keys read as zero, so scans saved by one version open in the next.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func num(_ key: CodingKeys) -> Double { (try? c.decodeIfPresent(Double.self, forKey: key)) ?? 0 }
        func flag(_ key: CodingKeys) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: key)) ?? false }
        self.init()
        carbs = num(.carbs); gi = num(.gi); sugar = num(.sugar); addedSugar = num(.addedSugar); fiber = num(.fiber)
        satFat = num(.satFat); deepFried = flag(.deepFried); milk = num(.milk); skimMilk = flag(.skimMilk)
        cheese = num(.cheese); yogurt = num(.yogurt); iceCream = num(.iceCream); otherDairy = num(.otherDairy)
        whey = num(.whey); chocolate = num(.chocolate); alcohol = num(.alcohol); oilyFish = num(.oilyFish)
        produce = num(.produce); ultraProcessed = flag(.ultraProcessed)
    }

    /// Rough amounts from the 0 to 3 levels that the first version saved, so old scans can be scored the new way.
    init(levels c: Components) {
        self.init()
        func pick(_ table: [Double], _ level: Int) -> Double { table[max(0, min(3, level))] }
        let sugarGrams = c.sugarGrams ?? pick([0, 6, 15, 30], c.sugar)
        let naturalOnly = !c.addedSugar && !(c.isDrink && c.dairy == 0 && sugarGrams >= 15)
        sugar = sugarGrams
        addedSugar = naturalOnly ? 0 : sugarGrams
        let starch = pick([0, 15, 35, 60], c.refinedCarbs)
        carbs = sugarGrams + starch
        if carbs > 0 { gi = (sugarGrams * (naturalOnly ? 40 : 63) + starch * 72) / carbs }
        fiber = pick([0, 2, 4.5, 8], c.fiber)
        satFat = pick([0, 2.5, 6, 12], c.saturatedFat)
        deepFried = c.fried >= 2
        let dairy = pick([0, 60, 150, 280], c.dairy)
        if c.isDrink {
            milk = dairy
            skimMilk = c.skimMilk
        } else {
            otherDairy = dairy
        }
        whey = pick([0, 4, 12, 25], c.whey)
        chocolate = pick([0, 10, 25, 45], c.chocolate)
        alcohol = pick([0, 0.5, 1, 2], c.alcohol)
        oilyFish = pick([0, 30, 70, 120], c.omega3)
        produce = pick([0, 60, 150, 250], c.vegetables)
        ultraProcessed = c.ultraProcessed >= 2
    }
}

/// One scanned food, as far as acne goes. The first version saved only the 0 to 3 levels; newer scans also carry real amounts.
/// Levels are 0 none, 1 a little, 2 a fair amount, 3 a lot.
struct Components: Codable, Equatable {
    var isDrink = false
    var dairy = 0
    var skimMilk = false
    var whey = 0
    var sugarGrams: Double? = nil
    var addedSugar = false
    var sugar = 0
    var refinedCarbs = 0
    var fried = 0
    var saturatedFat = 0
    var chocolate = 0
    var alcohol = 0
    var omega3 = 0
    var fiber = 0
    var vegetables = 0
    var ultraProcessed = 0
    /// Product-specific detail for each factor, like "39 g added sugar per 355 ml" or "skim milk powder".
    var notes: [String: String] = [:]
    /// The real amounts. Nil on scans saved by the first version.
    var amounts: Amounts? = nil

    /// What the score is worked out from.
    var scoringAmounts: Amounts { amounts ?? Amounts(levels: self) }

    /// Sugar grams to a level. Liquid sugar counts sooner. Natural sugar (plain milk, whole fruit) tops out at 1.
    static func sugarLevel(grams: Double, drink: Bool, added: Bool, dairy: Int) -> Int {
        let juiceLike = drink && dairy == 0 && grams >= 15
        if added || juiceLike {
            if drink { return grams < 2 ? 0 : grams < 8 ? 1 : grams < 18 ? 2 : 3 }
            return grams < 4 ? 0 : grams < 10 ? 1 : grams < 20 ? 2 : 3
        }
        return grams < (drink ? 6 : 10) ? 0 : 1
    }
}

enum FactorKind: String, Codable {
    // refinedCarbs is the glycemic load of everything in the food. The name stays so saved scans still open.
    case dairy, whey, sugar, refinedCarbs, fried, chocolate, alcohol, processed, omega3, fiber, vegetables

    var trigger: Trigger? {
        switch self {
        case .dairy: .dairy
        case .whey: .whey
        case .sugar, .refinedCarbs: .sugar
        case .fried: .fried
        case .chocolate: .chocolate
        case .alcohol: .alcohol
        case .processed, .omega3, .fiber, .vegetables: nil
        }
    }

    var title: String {
        switch self {
        case .dairy: "Dairy"
        case .whey: "Whey protein"
        case .sugar: "Added sugar"
        case .refinedCarbs: "Blood sugar spike"
        case .fried: "Greasy or fried"
        case .chocolate: "Chocolate"
        case .alcohol: "Alcohol"
        case .processed: "Ultra-processed"
        case .omega3: "Omega-3"
        case .fiber: "Fiber"
        case .vegetables: "Fruit & veggies"
        }
    }

    var symbol: String {
        switch self {
        case .dairy: "cup.and.saucer.fill"
        case .whey: "dumbbell.fill"
        case .sugar: "cube.fill"
        case .refinedCarbs: "chart.line.uptrend.xyaxis"
        case .fried: "frying.pan.fill"
        case .chocolate: "square.grid.3x2.fill"
        case .alcohol: "wineglass.fill"
        case .processed: "shippingbox.fill"
        case .omega3: "fish.fill"
        case .fiber: "leaf.fill"
        case .vegetables: "carrot.fill"
        }
    }

    var why: String {
        switch self {
        case .dairy: "Milk raises IGF-1, a hormone tied to oil and clogged pores. Cheese and yogurt matter less."
        case .whey: "Whey spikes insulin hard and shows up again and again in acne studies."
        case .sugar: "Added sugar spikes insulin, which drives oil and inflammation. Sugary drinks hit fastest."
        case .refinedCarbs: "Fast carbs like white bread, rice and sugar spike insulin. Glycemic load measures how much."
        case .fried: "Greasy, fatty food is only weakly linked to breakouts."
        case .chocolate: "A weak link on its own. Mostly its sugar and milk."
        case .alcohol: "Raises inflammation and disrupts sleep and hormones."
        case .processed: "Packaged and fast food tends to be refined and easy to overeat."
        case .omega3: "Omega-3 fats calm inflammation."
        case .fiber: "Fiber slows sugar spikes."
        case .vegetables: "Plants bring fiber and antioxidants."
        }
    }
}

struct Factor: Codable, Equatable, Identifiable {
    var kind: FactorKind
    /// Points this added for this person. Negative points lower the risk.
    var points: Int
    var detail: String
    /// Set when this person's sensitivity made it count more or less.
    var personal: String?

    var id: String { kind.rawValue }
}

struct Assessment: Codable, Equatable {
    var risk: Int
    var averageRisk: Int
    var factors: [Factor]

    var level: RiskLevel { RiskLevel(risk: risk) }
}

/// Low under 34, medium under 60, high from 60. Colors live in Theme.swift.
enum RiskLevel: String, Codable {
    case low, medium, high

    init(risk: Int) {
        switch risk {
        case ..<34: self = .low
        case ..<60: self = .medium
        default: self = .high
        }
    }

    var title: String {
        switch self {
        case .low: "Low risk"
        case .medium: "Medium risk"
        case .high: "High risk"
        }
    }
}

/// The scoring. Same food, same person, same number, every time.
///
/// Points follow how strong the research is. Fast carbs and added sugar (sugary drinks most of all), milk and whey
/// carry real weight. Grease, chocolate, alcohol and processing are weak links and only nudge the score.
/// Each part levels off as amounts grow, so a big portion scores higher without running away.
/// Run tools/scoring (real products and meals, several people) before and after changing a number here.
enum AcneEngine {
    /// Bump when the numbers change. Saved scans with an older version are scored again on launch.
    static let version = 2

    /// Every food starts here. Water scores 2%.
    static let start = 2.0

    /// top × (1 − e^(−x / scale)): rises about linearly at first, then levels off at top.
    static func curve(_ x: Double, scale: Double, top: Double) -> Double {
        x <= 0 ? 0 : top * (1 - exp(-x / scale))
    }

    /// Points per factor for the whole portion, for an average person. Positive raises the risk.
    static func base(_ a: Amounts, drink: Bool) -> [FactorKind: Double] {
        var out: [FactorKind: Double] = [:]
        // Glycemic load 10 (a banana) is about 10 points, 25 (a can of soda's sugar, a cup of rice) about 21.
        // Sugar in a drink lands faster than the same sugar in food.
        out[.refinedCarbs] = curve(a.glycemicLoad, scale: 32, top: 38) * (drink ? 1.3 : 1)
        // Added sugar on top: 39 g in a soda is about 30 points, 14 g in three cookies about 11.
        out[.sugar] = curve(a.addedSugar, scale: 35, top: drink ? 46 : 32)
        // A glass of milk is about 23 points, lower-fat milk 30, a slice of cheese 5, a cup of yogurt 8.
        out[.dairy] = curve(a.milkEquivalent, scale: 400, top: 50)
        // One scoop of whey (about 24 g) is about 40 points.
        out[.whey] = curve(a.whey, scale: 25, top: 65)
        // Weak links: at most about 12 points for very greasy, deep-fried food.
        out[.fried] = curve(a.satFat, scale: 15, top: 8) + (a.deepFried ? 4 : 0)
        out[.chocolate] = curve(a.chocolate, scale: 60, top: 14)
        out[.alcohol] = curve(a.alcohol, scale: 3, top: 22)
        out[.processed] = a.ultraProcessed ? 3 : 0
        // What helps.
        out[.omega3] = -curve(a.oilyFish, scale: 100, top: 8)
        out[.fiber] = -curve(a.fiber, scale: 10, top: 6)
        out[.vegetables] = -curve(a.produce, scale: 150, top: 6)
        return out
    }

    /// How much a factor counts for someone. A trigger they're sensitive to counts up to 30% more, one they
    /// tolerate as little as 25% less, so the same food can't swing from low to high just because of the quiz.
    static func weight(_ kind: FactorKind, _ who: Personal) -> Double {
        let raw: Double
        if let t = kind.trigger {
            raw = who.factor(t) * who.tendency
        } else if kind == .processed {
            raw = who.tendency
        } else {
            return 1
        }
        return min(1.3, max(0.75, 1 + (raw - 1) * 0.4))
    }

    /// Straight line up to 70, then a gentler slope, so a huge meal reads as "very high" instead of pinning at 97.
    static func shape(_ sum: Double) -> Int {
        let s = sum <= 70 ? sum : 70 + (sum - 70) * 0.4
        return Int(min(97, max(1, s.rounded())))
    }

    static func total(_ raw: [FactorKind: Double], _ who: Personal) -> Int {
        var sum = start
        for (kind, value) in raw {
            sum += value > 0 ? value * weight(kind, who) : value
        }
        return shape(sum)
    }

    static func assess(_ c: Components, personal: Personal) -> Assessment {
        let a = c.scoringAmounts
        let raw = base(a, drink: c.isDrink)
        var factors: [Factor] = []
        for (kind, value) in raw where value != 0 {
            let w = value > 0 ? weight(kind, personal) : 1
            let pts = Int((value * w).rounded())
            guard pts != 0 else { continue }
            var personalNote: String?
            if let t = kind.trigger, value > 0, abs(pts) >= 5 {
                if w >= 1.12 { personalNote = "Counts extra for you: you're more sensitive to \(t.short)." }
                else if w <= 0.9 { personalNote = "Counts less for you." }
            }
            let detail = c.notes[kind.rawValue] ?? describe(kind, a, drink: c.isDrink) ?? kind.why
            factors.append(Factor(kind: kind, points: pts, detail: detail, personal: personalNote))
        }
        factors.sort { abs($0.points) != abs($1.points) ? abs($0.points) > abs($1.points) : $0.kind.rawValue < $1.kind.rawValue }
        return Assessment(risk: total(raw, personal), averageRisk: total(raw, .average), factors: factors)
    }

    /// One line on what's in the food for each factor, from the amounts.
    static func describe(_ kind: FactorKind, _ a: Amounts, drink: Bool) -> String? {
        func g(_ v: Double) -> String { v < 10 ? String(format: "%.0f", max(1, v.rounded())) : String(format: "%.0f", (v / 5).rounded() * 5) }
        switch kind {
        case .refinedCarbs:
            let gl = a.glycemicLoad
            let word = gl < 10 ? "low" : gl < 20 ? "medium" : "high"
            return "Glycemic load \(Int(gl.rounded())), \(word). About \(g(a.carbs)) g of carbs."
        case .sugar:
            return "About \(g(a.addedSugar)) g of added sugar\(drink ? " in a drink, which hits fastest" : "")."
        case .dairy:
            let parts: [(Double, String)] = [
                (a.milk * (a.skimMilk ? 1.4 : 1), "about \(g(a.milk)) ml of \(a.skimMilk ? "lower-fat " : "")milk"),
                (a.cheese * 1.5, "about \(g(a.cheese)) g of cheese"),
                (a.iceCream * 0.6, "about \(g(a.iceCream)) g of ice cream"),
                (a.yogurt * 0.4, "about \(g(a.yogurt)) g of yogurt"),
                (a.otherDairy, "some cream, butter or milk solids"),
            ]
            let shown = parts.filter { $0.0 > 0 }.sorted { $0.0 > $1.0 }.prefix(2).map(\.1)
            guard let first = shown.first else { return nil }
            let text = shown.count > 1 ? "\(first) and \(shown[1])" : first
            return text.prefix(1).uppercased() + text.dropFirst() + "."
        case .whey:
            return "About \(g(a.whey)) g of whey or milk protein."
        case .fried:
            if a.deepFried { return a.satFat >= 1 ? "Deep-fried, with about \(g(a.satFat)) g of saturated fat." : "Deep-fried." }
            return "About \(g(a.satFat)) g of saturated fat."
        case .chocolate:
            return "About \(g(a.chocolate)) g of chocolate."
        case .alcohol:
            return String(format: "About %.1f standard drinks.", a.alcohol)
        case .processed:
            return "Ultra-processed."
        case .omega3:
            return "Omega-3 from about \(g(a.oilyFish)) g of oily fish."
        case .fiber:
            return "\(g(a.fiber)) g of fiber slows the sugar spike."
        case .vegetables:
            return "About \(g(a.produce)) g of fruit, veggies or beans."
        }
    }

    /// The triggers a food really hit, for check-ins. Small amounts don't count.
    static func triggersHit(_ assessment: Assessment) -> [Trigger] {
        var hit: [Trigger] = []
        for f in assessment.factors where f.points >= 6 {
            if let t = f.kind.trigger, !hit.contains(t) { hit.append(t) }
        }
        return hit
    }
}
