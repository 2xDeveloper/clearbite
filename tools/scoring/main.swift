// Runs the app's real scoring code (AcneEngine, ProductAnalyzer, ProfileBuilder) on the command line and prints the
// scores for several kinds of people. The foods are real Open Food Facts products (fetch_products.py), saved answers
// from the photo AI (ask_ai.py) and typical meals, each with the range its score should land in.
// Build and run on a Mac: bash tools/scoring/run.sh
import Foundation

// MARK: People

func person(_ picks: [String: [String]], _ numbers: [String: Double] = [:]) -> Personal {
    var a = SurveyAnswers()
    a.picks = picks
    a.numbers = numbers
    let p = ProfileBuilder.build(a)
    var sens: [Trigger: Double] = [:]
    for t in Trigger.allCases { sens[t] = p.quizSensitivity(t) }
    return Personal(sensitivity: sens, tendency: p.tendency)
}

// The app's test profile: oily, moderate, hormonal, suspects dairy and sugar.
let typical = person([
    "age": ["16_19"], "sex": ["female"], "cycle": ["sometimes"], "skinType": ["oily"], "severity": ["moderate"],
    "types": ["whiteheads", "red", "marks"], "zones": ["chin", "jawline", "forehead"], "family": ["yes"],
    "dairy": ["2_3"], "milkType": ["low"], "whey": ["sometimes"], "sugaryDrinks": ["2_3"], "sweets": ["daily"],
    "fastFood": ["2_3"], "suspects": ["dairy", "sugar"],
], ["sleep": 6.5, "stress": 4])
// Every box ticked: severe cystic acne, suspects everything.
let most = person([
    "sex": ["female"], "cycle": ["yes"], "skinType": ["oily"], "severity": ["severe"], "types": ["red", "pus", "cysts"],
    "zones": ["chin", "jawline"], "family": ["yes"], "dairy": ["4p"], "milkType": ["skim"], "whey": ["daily"],
    "sugaryDrinks": ["4p"], "sweets": ["multi"], "refined": ["most"], "fastFood": ["daily"], "chocolate": ["daily"],
    "alcohol": ["often"], "suspects": ["dairy", "whey", "sugar", "fried", "chocolate", "alcohol"],
], ["sleep": 5, "stress": 5])
let clear = person(["severity": ["clear"], "skinType": ["normal"], "suspects": ["none"]])

// MARK: Foods

struct Food {
    var name: String
    var c: Components
    var target: ClosedRange<Int>?
}

func meal(_ name: String, _ target: ClosedRange<Int>? = nil, drink: Bool = false, _ fill: (inout Amounts) -> Void) -> Food {
    var a = Amounts()
    fill(&a)
    var c = Components()
    c.isDrink = drink
    c.amounts = a
    return Food(name: name, c: c, target: target)
}

/// Photo-style estimates: what a careful nutrition estimate of each meal looks like. Targets are where the
/// average person's score should land, judged from the research (glycemic load, milk, whey, sugary drinks).
let meals: [Food] = [
    meal("Water", 1...4, drink: true) { _ in },
    meal("Diet Coke 12 oz", 2...10, drink: true) { $0.ultraProcessed = true },
    meal("Coke 12 oz", 55...68, drink: true) { $0.carbs = 39; $0.gi = 63; $0.sugar = 39; $0.addedSugar = 39; $0.ultraProcessed = true },
    meal("Coke 20 oz", 65...80, drink: true) { $0.carbs = 65; $0.gi = 63; $0.sugar = 65; $0.addedSugar = 65; $0.ultraProcessed = true },
    meal("Sweet tea 20 oz", 60...75, drink: true) { $0.carbs = 50; $0.gi = 63; $0.sugar = 50; $0.addedSugar = 50 },
    meal("Orange juice 8 oz", 30...45, drink: true) { $0.carbs = 26; $0.gi = 50; $0.sugar = 21; $0.addedSugar = 21 },
    meal("Gatorade 20 oz", 50...65, drink: true) { $0.carbs = 34; $0.gi = 78; $0.sugar = 34; $0.addedSugar = 34; $0.ultraProcessed = true },
    meal("Red Bull 8.4 oz", 42...58, drink: true) { $0.carbs = 27; $0.gi = 63; $0.sugar = 27; $0.addedSugar = 27; $0.ultraProcessed = true },
    meal("Whole milk 8 oz", 25...38, drink: true) { $0.carbs = 12; $0.gi = 35; $0.sugar = 12; $0.milk = 244; $0.satFat = 4.6 },
    meal("Skim milk 8 oz", 32...45, drink: true) { $0.carbs = 12; $0.gi = 35; $0.sugar = 12; $0.milk = 244; $0.skimMilk = true },
    meal("Chocolate milk 16 oz", 65...82, drink: true) { $0.carbs = 50; $0.gi = 45; $0.sugar = 48; $0.addedSugar = 24; $0.milk = 400; $0.skimMilk = true; $0.satFat = 5; $0.chocolate = 4 },
    meal("Iced caramel latte 16 oz", 62...80, drink: true) { $0.carbs = 40; $0.gi = 55; $0.sugar = 38; $0.addedSugar = 24; $0.milk = 300; $0.skimMilk = true; $0.satFat = 4 },
    meal("Frappuccino grande", 68...82, drink: true) { $0.carbs = 54; $0.gi = 60; $0.sugar = 54; $0.addedSugar = 44; $0.milk = 200; $0.otherDairy = 20; $0.satFat = 9; $0.ultraProcessed = true },
    meal("Milkshake 16 oz", 75...90, drink: true) { $0.carbs = 85; $0.gi = 50; $0.sugar = 75; $0.addedSugar = 55; $0.milk = 150; $0.iceCream = 200; $0.satFat = 18; $0.ultraProcessed = true },
    meal("Whey shake, water", 38...52, drink: true) { $0.carbs = 3; $0.gi = 30; $0.sugar = 1; $0.whey = 24; $0.ultraProcessed = true },
    meal("Whey shake, milk", 60...78, drink: true) { $0.carbs = 17; $0.gi = 35; $0.sugar = 15; $0.whey = 24; $0.milk = 300; $0.satFat = 5 },
    meal("Protein bar (whey)", 30...45) { $0.carbs = 4; $0.gi = 35; $0.sugar = 1; $0.fiber = 14; $0.satFat = 3; $0.whey = 15; $0.ultraProcessed = true },
    meal("Bacon, 3 slices", 3...15) { $0.satFat = 4; $0.ultraProcessed = true },
    meal("Bacon, eggs, toast", 20...35) { $0.carbs = 24; $0.gi = 72; $0.sugar = 3; $0.addedSugar = 2; $0.fiber = 2; $0.satFat = 11; $0.otherDairy = 8; $0.ultraProcessed = true },
    meal("2 scrambled eggs", 2...10) { $0.satFat = 3.5; $0.otherDairy = 5 },
    meal("Chicken, rice, broccoli", 15...30) { $0.carbs = 45; $0.gi = 70; $0.fiber = 4; $0.satFat = 1.5; $0.produce = 100 },
    meal("Steak + baked potato", 25...40) { $0.carbs = 50; $0.gi = 80; $0.fiber = 4; $0.satFat = 14; $0.otherDairy = 15 },
    meal("Salmon + veggies", 1...6) { $0.carbs = 10; $0.gi = 40; $0.fiber = 5; $0.satFat = 3; $0.oilyFish = 150; $0.produce = 200 },
    meal("Grilled chicken salad", 1...8) { $0.carbs = 8; $0.gi = 40; $0.sugar = 5; $0.addedSugar = 2; $0.fiber = 4; $0.satFat = 3; $0.produce = 200 },
    meal("Apple", 1...10) { $0.carbs = 21; $0.gi = 36; $0.sugar = 19; $0.fiber = 4.4; $0.produce = 180 },
    meal("Banana", 4...14) { $0.carbs = 24; $0.gi = 51; $0.sugar = 14; $0.fiber = 3; $0.produce = 118 },
    meal("Almonds 1 oz", 1...6) { $0.carbs = 3; $0.gi = 15; $0.sugar = 1; $0.fiber = 3.5; $0.satFat = 1.1 },
    meal("Plain oatmeal 1 cup", 8...18) { $0.carbs = 23; $0.gi = 55; $0.sugar = 1; $0.fiber = 4 },
    meal("White rice 1 cup", 20...34) { $0.carbs = 45; $0.gi = 73 },
    meal("Pasta + tomato sauce", 25...40) { $0.carbs = 85; $0.gi = 50; $0.sugar = 10; $0.addedSugar = 4; $0.fiber = 6; $0.satFat = 2; $0.produce = 120 },
    meal("White bread 2 slices", 18...30) { $0.carbs = 26; $0.gi = 75; $0.sugar = 4; $0.addedSugar = 3; $0.fiber = 1.5; $0.ultraProcessed = true },
    meal("Cheddar 1 oz", 5...14) { $0.satFat = 6; $0.cheese = 28 },
    meal("Greek yogurt, plain", 6...16) { $0.carbs = 6; $0.gi = 35; $0.sugar = 6; $0.yogurt = 170; $0.satFat = 0.5 },
    meal("Strawberry yogurt", 18...32) { $0.carbs = 19; $0.gi = 40; $0.sugar = 18; $0.addedSugar = 11; $0.yogurt = 150; $0.produce = 10; $0.satFat = 1 },
    meal("Ice cream 1 cup", 40...58) { $0.carbs = 32; $0.gi = 55; $0.sugar = 28; $0.addedSugar = 22; $0.iceCream = 132; $0.satFat = 9; $0.ultraProcessed = true },
    meal("Pepperoni pizza, 2 slices", 40...55) { $0.carbs = 68; $0.gi = 60; $0.sugar = 8; $0.addedSugar = 4; $0.fiber = 4; $0.satFat = 14; $0.cheese = 70; $0.produce = 20; $0.ultraProcessed = true },
    meal("Cheeseburger", 25...40) { $0.carbs = 30; $0.gi = 70; $0.sugar = 7; $0.addedSugar = 5; $0.fiber = 1.5; $0.satFat = 6; $0.cheese = 15; $0.ultraProcessed = true },
    meal("Big Mac", 35...48) { $0.carbs = 45; $0.gi = 70; $0.sugar = 9; $0.addedSugar = 7; $0.fiber = 3; $0.satFat = 11; $0.cheese = 20; $0.produce = 30; $0.ultraProcessed = true },
    meal("Medium fries", 25...40) { $0.carbs = 40; $0.gi = 63; $0.fiber = 4; $0.satFat = 2.5; $0.deepFried = true; $0.ultraProcessed = true },
    meal("Big Mac meal + Coke", 68...85) { $0.carbs = 140; $0.gi = 66; $0.sugar = 64; $0.addedSugar = 62; $0.fiber = 7; $0.satFat = 14; $0.cheese = 20; $0.deepFried = true; $0.produce = 30; $0.ultraProcessed = true },
    meal("Fried chicken, 2 pieces", 15...30) { $0.carbs = 16; $0.gi = 70; $0.satFat = 10; $0.deepFried = true; $0.ultraProcessed = true },
    meal("Doritos 1 oz", 15...28) { $0.carbs = 17; $0.gi = 63; $0.sugar = 0.5; $0.fiber = 1; $0.satFat = 1; $0.deepFried = true; $0.otherDairy = 2; $0.ultraProcessed = true },
    meal("Glazed donut", 38...55) { $0.carbs = 33; $0.gi = 76; $0.sugar = 12; $0.addedSugar = 12; $0.fiber = 1; $0.satFat = 6; $0.deepFried = true; $0.ultraProcessed = true },
    meal("Snickers", 38...52) { $0.carbs = 33; $0.gi = 51; $0.sugar = 27; $0.addedSugar = 25; $0.fiber = 1.3; $0.satFat = 4.5; $0.chocolate = 20; $0.otherDairy = 4; $0.ultraProcessed = true },
    meal("Hershey's bar", 38...52) { $0.carbs = 25; $0.gi = 43; $0.sugar = 24; $0.addedSugar = 21; $0.fiber = 1; $0.satFat = 8; $0.chocolate = 43; $0.otherDairy = 8; $0.ultraProcessed = true },
    meal("Dark chocolate 85%, 30 g", 8...20) { $0.carbs = 6; $0.gi = 23; $0.sugar = 4; $0.addedSugar = 4; $0.fiber = 4; $0.satFat = 7; $0.chocolate = 30 },
    meal("Skittles", 50...65) { $0.carbs = 56; $0.gi = 70; $0.sugar = 47; $0.addedSugar = 47; $0.ultraProcessed = true },
    meal("Oreos, 3", 25...38) { $0.carbs = 24; $0.gi = 62; $0.sugar = 14; $0.addedSugar = 14; $0.fiber = 1; $0.satFat = 2; $0.ultraProcessed = true },
    meal("Frosted Flakes + milk", 45...60) { $0.carbs = 39; $0.gi = 75; $0.sugar = 18; $0.addedSugar = 12; $0.milk = 120; $0.skimMilk = true; $0.satFat = 1.5; $0.ultraProcessed = true },
    meal("Cheerios + milk", 30...45) { $0.carbs = 26; $0.gi = 74; $0.sugar = 7; $0.addedSugar = 1; $0.fiber = 3; $0.milk = 120; $0.skimMilk = true; $0.satFat = 1.5; $0.ultraProcessed = true },
    meal("Pancakes + syrup", 60...75) { $0.carbs = 90; $0.gi = 67; $0.sugar = 45; $0.addedSugar = 42; $0.fiber = 2; $0.satFat = 8; $0.otherDairy = 10; $0.milk = 60; $0.ultraProcessed = true },
    meal("Mac and cheese", 30...45) { $0.carbs = 47; $0.gi = 64; $0.sugar = 6; $0.fiber = 2; $0.satFat = 5; $0.cheese = 15; $0.otherDairy = 10; $0.milk = 30; $0.ultraProcessed = true },
    meal("Instant ramen", 25...38) { $0.carbs = 50; $0.gi = 50; $0.sugar = 2; $0.fiber = 2; $0.satFat = 7; $0.deepFried = true; $0.ultraProcessed = true },
    meal("California roll", 18...32) { $0.carbs = 55; $0.gi = 55; $0.sugar = 9; $0.addedSugar = 5; $0.fiber = 2; $0.satFat = 1; $0.produce = 30 },
    meal("Chipotle burrito", 30...45) { $0.carbs = 105; $0.gi = 55; $0.sugar = 6; $0.addedSugar = 1; $0.fiber = 15; $0.satFat = 15; $0.cheese = 30; $0.otherDairy = 30; $0.produce = 200 },
    meal("Beer 12 oz", 12...25, drink: true) { $0.carbs = 13; $0.gi = 66; $0.alcohol = 1 },
    meal("Margarita", 45...60, drink: true) { $0.carbs = 30; $0.gi = 60; $0.sugar = 25; $0.addedSugar = 25; $0.alcohol = 1.7 },
    meal("Glass of wine", 6...15, drink: true) { $0.carbs = 4; $0.gi = 30; $0.alcohol = 1 },
    meal("PB on wheat toast", 10...22) { $0.carbs = 18; $0.gi = 65; $0.sugar = 5; $0.addedSugar = 3; $0.fiber = 5; $0.satFat = 3.5; $0.ultraProcessed = true },
    meal("Hot dog", 18...30) { $0.carbs = 22; $0.gi = 70; $0.sugar = 4; $0.addedSugar = 3; $0.satFat = 6; $0.ultraProcessed = true },
    meal("Avocado toast", 8...20) { $0.carbs = 25; $0.gi = 54; $0.sugar = 2; $0.fiber = 8; $0.satFat = 3; $0.produce = 100 },
    meal("Fruit smoothie w/ yogurt", 30...45, drink: true) { $0.carbs = 55; $0.gi = 45; $0.sugar = 45; $0.addedSugar = 10; $0.fiber = 5; $0.yogurt = 100; $0.produce = 200 },
    meal("Granola bar", 20...32) { $0.carbs = 27; $0.gi = 60; $0.sugar = 11; $0.addedSugar = 11; $0.fiber = 2; $0.satFat = 1; $0.ultraProcessed = true },
]

/// Scans saved by the first version only have levels. Two examples, to check that they still get a sensible score.
func old(_ name: String, _ fill: (inout Components) -> Void) -> Food {
    var c = Components()
    fill(&c)
    return Food(name: "old: " + name, c: c, target: nil)
}
let oldScans: [Food] = [
    old("bacon") { $0.fried = 3; $0.saturatedFat = 3; $0.ultraProcessed = 3 },
    old("burger") { $0.dairy = 2; $0.refinedCarbs = 2; $0.fried = 2; $0.saturatedFat = 3; $0.ultraProcessed = 2; $0.sugarGrams = 8; $0.addedSugar = true },
]

// MARK: Real products

func products() -> [Food] {
    let file = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "tools/scoring/data/products.json")
    guard let data = try? Data(contentsOf: file),
          let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
    return list.map { raw in
        let p = FoodDatabase.parse(raw, code: raw["code"] as? String ?? "?")
        let cat = raw["_category"] as? String ?? "?"
        let label = "\(cat): \(p.brand.map { $0 + " " } ?? "")\(p.name)"
        return Food(name: String(label.prefix(58)), c: ProductAnalyzer.components(p), target: nil)
    }
}

// MARK: Report

func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }
func lpad(_ s: String, _ n: Int) -> String { s.count >= n ? s : String(repeating: " ", count: n - s.count) + s }

func report(_ title: String, _ foods: [Food]) -> (misses: Int, counts: [RiskLevel: Int]) {
    print("\n## \(title)")
    print(pad("food", 58) + lpad("avg", 5) + lpad("you", 5) + lpad("most", 5) + lpad("clear", 6) + "  biggest factors (average person)")
    var misses = 0
    var counts: [RiskLevel: Int] = [:]
    for f in foods {
        let avg = AcneEngine.assess(f.c, personal: .average)
        let you = AcneEngine.assess(f.c, personal: typical).risk
        let worst = AcneEngine.assess(f.c, personal: most).risk
        let best = AcneEngine.assess(f.c, personal: clear).risk
        counts[RiskLevel(risk: avg.risk), default: 0] += 1
        let top = avg.factors.prefix(3).map { "\($0.kind.rawValue) \($0.points > 0 ? "+" : "")\($0.points)" }.joined(separator: ", ")
        var flag = ""
        if let t = f.target, !t.contains(avg.risk) {
            flag = "  <-- want \(t.lowerBound)-\(t.upperBound)"
            misses += 1
        }
        print(pad(f.name, 58) + lpad("\(avg.risk)", 5) + lpad("\(you)", 5) + lpad("\(worst)", 5) + lpad("\(best)", 6) + "  " + top + flag)
    }
    return (misses, counts)
}

/// What the photo AI estimated for named foods (ask_ai.py), read the same way the app reads it.
func aiAnswers() -> [Food] {
    let file = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "tools/scoring/data/ai_answers.json")
    guard let data = try? Data(contentsOf: file),
          let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
    return list.compactMap { entry in
        guard let raw = entry["result"], let json = try? JSONSerialization.data(withJSONObject: raw),
              let r = try? JSONDecoder().decode(AIClient.PhotoResult.self, from: json) else { return nil }
        return Food(name: "AI: " + (entry["name"] as? String ?? r.title), c: r.engineComponents, target: nil)
    }
}

let m = report("Meals (photo-style estimates)", meals)
_ = report("The photo AI's own estimates", aiAnswers())
_ = report("Scans in the old format, scored again", oldScans)
let real = products()
let r = report("Real products from Open Food Facts (one serving)", real)
print("\nMeals off target: \(m.misses) of \(meals.count)")
func split(_ c: [RiskLevel: Int]) -> String { "low \(c[.low] ?? 0), medium \(c[.medium] ?? 0), high \(c[.high] ?? 0)" }
print("Meals for an average person: \(split(m.counts))")
print("Products for an average person: \(split(r.counts))")
for (name, who) in [("typical", typical), ("most", most), ("clear", clear)] {
    var c: [RiskLevel: Int] = [:]
    for f in meals + real { c[RiskLevel(risk: AcneEngine.assess(f.c, personal: who).risk), default: 0] += 1 }
    print("Everything for \(name): \(split(c))")
}
