#if DEBUG
import Foundation
import UIKit

/// Launch arguments for the UI tests and screenshots. None of this is in release builds.
///   -resetAll       start from nothing
///   -mockAI         canned AI answers, no network
///   -mockFood       canned food database, no network
///   -seedProfile    skip the quiz with a filled-in profile
///   -seedHistory    add scans and check-ins (one due now)
///   -tab <n>        open on a tab (0 scan, 1 history, 2 check-ins, 3 profile)
///   -openScan <i>   open the result for seeded scan i
enum TestHooks {
    static let args = ProcessInfo.processInfo.arguments
    static var mockAI: Bool { args.contains("-mockAI") }
    static var mockFood: Bool { args.contains("-mockFood") }

    static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// A made-up plate of food for photo tests: a warm disc on a dark table.
    static func samplePhoto() -> Data {
        let size = CGSize(width: 900, height: 900)
        let image = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(red: 0.12, green: 0.1, blue: 0.09, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.95, green: 0.93, blue: 0.9, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 120, y: 120, width: 660, height: 660))
            UIColor(red: 0.86, green: 0.55, blue: 0.22, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 200, y: 200, width: 500, height: 500))
            UIColor(red: 0.75, green: 0.18, blue: 0.14, alpha: 1).setFill()
            for (x, y) in [(300, 300), (520, 280), (400, 470), (560, 520), (280, 520)] {
                ctx.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: 80, height: 80))
            }
        }
        return image.jpegData(compressionQuality: 0.8) ?? Data()
    }

    static let seedAnswers: SurveyAnswers = {
        var a = SurveyAnswers()
        a.picks = [
            "age": ["16_19"], "sex": ["female"], "cycle": ["sometimes"], "skinType": ["oily"], "severity": ["moderate"],
            "types": ["whiteheads", "red", "marks"], "zones": ["chin", "jawline", "forehead"], "duration": ["1_3"], "family": ["yes"],
            "dairy": ["2_3"], "milkType": ["low"], "whey": ["sometimes"], "sugaryDrinks": ["2_3"], "sweets": ["daily"],
            "refined": ["some"], "fastFood": ["2_3"], "chocolate": ["weekly"], "veggies": ["2_3"], "fish": ["rarely"],
            "alcohol": ["never"], "suspects": ["dairy", "sugar"], "exercise": ["1_2"], "shower": ["sometimes"], "pillow": ["biweekly"],
            "touch": ["often"], "routine": ["cleanser", "moisturizer"], "treatment": ["no"], "makeup": ["sometimes"], "goal": ["triggers"],
        ]
        a.numbers = ["sleep": 6.5, "stress": 4, "water": 5]
        return a
    }()
}

enum MockAI {
    static func photo() async throws -> AIClient.PhotoResult {
        try await Task.sleep(nanoseconds: 1_200_000_000)
        return AIClient.PhotoResult(
            isFood: true,
            title: "Pepperoni pizza slice",
            items: [.init(name: "Pepperoni pizza", portion: "1 large slice")],
            confidence: "high",
            amounts: .init(isDrink: false, netCarbsGrams: 34, glycemicIndex: 60, sugarGrams: 4, addedSugarGrams: 2, fiberGrams: 2,
                           saturatedFatGrams: 7, deepFried: false, milkMl: 0, skimMilk: false, cheeseGrams: 35, yogurtGrams: 0,
                           iceCreamGrams: 0, otherDairyGrams: 0, wheyGrams: 0, chocolateGrams: 0, alcoholDrinks: 0, oilyFishGrams: 0,
                           produceGrams: 10, ultraProcessed: true),
            components: nil,
            summary: "Melted cheese and a white-flour crust are what matter for your skin here. The pepperoni adds grease.",
            tip: "Dairy is on your watch list, so ask for light cheese or pair it with a side salad.",
            swaps: ["Thin-crust veggie pizza", "Grilled chicken wrap", "Margherita with light cheese"]
        )
    }

    static func tip(risk: Int) async throws -> AIClient.TipResult {
        try await Task.sleep(nanoseconds: 700_000_000)
        if risk < 34 {
            return .init(summary: "Nothing in this pushes your skin much. It's a solid pick.", tip: "Keep it in the rotation.", swaps: [])
        }
        return .init(
            summary: "Almost all of this score comes from liquid sugar, which spikes insulin fast.",
            tip: "Sugar is on your watch list. If you have one, have it with a meal instead of on its own.",
            swaps: ["Sparkling water with lime", "Unsweetened iced tea", "Zero-sugar soda"]
        )
    }

    static func profile() async throws -> AIClient.ProfileResult {
        try await Task.sleep(nanoseconds: 800_000_000)
        return .init(
            headline: "Oily, hormone-led, sugar-sensitive skin",
            acneType: "Inflamed breakouts, hormonal pattern",
            summary: "Your jawline and chin breakouts and cycle flares point to hormones. Your daily sodas and low-fat milk are the two diet habits most likely pushing them further.",
            insights: [
                "You have 2 to 3 sugary drinks a day. Liquid sugar is one of the clearest diet links to breakouts.",
                "Low-fat milk shows the strongest dairy link in studies, and you have it daily.",
                "Six and a half hours of sleep with high stress keeps cortisol up, which feeds oil production.",
            ],
            plan: [
                .init(title: "Swap one soda a day", detail: "Sparkling water or unsweetened tea instead, for three weeks."),
                .init(title: "Test dairy", detail: "Cut milk for three weeks and watch your check-ins. Cheese and yogurt matter less."),
                .init(title: "Add one active", detail: "A benzoyl peroxide wash a few nights a week calms inflamed spots."),
                .init(title: "Change your pillowcase weekly", detail: "Oil and bacteria build up fast on it."),
            ],
            watchList: [
                .init(trigger: "sugar", note: "Your daily sodas are your biggest sugar source."),
                .init(trigger: "dairy", note: "Low-fat milk is the dairy most tied to breakouts."),
            ]
        )
    }
}

/// A few real products' numbers, so barcode tests don't need the network.
enum MockFood {
    static func lookup(_ code: String) async throws -> FoodProduct? {
        try await Task.sleep(nanoseconds: 400_000_000)
        let c = Barcode.candidates(code)
        if c.contains("5449000000996") || c.contains("049000028911") {
            return FoodProduct(code: code, name: "Coca-Cola Original Taste", brand: "Coca-Cola",
                               ingredients: "Carbonated water, sugar, colour (caramel E150d), phosphoric acid, natural flavourings including caffeine",
                               nutriments: ["carbohydrates_100g": 10.6, "sugars_100g": 10.6, "saturated-fat_100g": 0, "fiber_100g": 0, "proteins_100g": 0], nova: 4,
                               categories: ["en:beverages", "en:carbonated-drinks", "en:sodas"], allergens: [],
                               servingQuantity: 330, servingSize: "330 ml", productQuantity: 330, quantityUnit: "ml", imageURL: nil, fruitVegPercent: nil)
        }
        if c.contains("0748927052138") || c.contains("748927052138") {
            return FoodProduct(code: code, name: "Gold Standard 100% Whey, Double Rich Chocolate", brand: "Optimum Nutrition",
                               ingredients: "Protein blend (whey protein isolate, whey protein concentrate, whey peptides), cocoa (processed with alkali), natural and artificial flavors, lecithin, acesulfame potassium, sucralose",
                               nutriments: ["carbohydrates_100g": 9.9, "sugars_100g": 3.3, "saturated-fat_100g": 3.3, "fiber_100g": 3.3, "proteins_100g": 79], nova: 4,
                               categories: ["en:dietary-supplements", "en:bodybuilding-supplements", "en:protein-powders"], allergens: ["en:milk", "en:soybeans"],
                               servingQuantity: 30.4, servingSize: "1 scoop (30.4 g)", productQuantity: 907, quantityUnit: "g", imageURL: nil, fruitVegPercent: nil)
        }
        if c.contains("0030000010402") || c.contains("030000010402") {
            return FoodProduct(code: code, name: "Old Fashioned Oats", brand: "Quaker",
                               ingredients: "100% natural whole grain rolled oats",
                               nutriments: ["carbohydrates_100g": 67.5, "sugars_100g": 2.5, "saturated-fat_100g": 1.3, "fiber_100g": 10, "proteins_100g": 12.5], nova: 1,
                               categories: ["en:breakfast-cereals", "en:rolled-oats"], allergens: ["en:gluten"],
                               servingQuantity: 40, servingSize: "1/2 cup (40 g)", productQuantity: 1190, quantityUnit: "g", imageURL: nil, fruitVegPercent: nil)
        }
        return nil
    }
}
#endif
