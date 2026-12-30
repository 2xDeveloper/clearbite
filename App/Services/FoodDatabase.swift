import Foundation

/// A product from Open Food Facts, the free public food database, cut down to what ClearBite reads.
struct FoodProduct: Equatable {
    var code: String
    var name: String
    var brand: String?
    var ingredients: String?
    var nutriments: [String: Double]
    var nova: Int?
    var categories: [String]
    var allergens: [String]
    var servingQuantity: Double?
    var servingSize: String?
    var productQuantity: Double?
    var quantityUnit: String?
    var imageURL: String?
    var fruitVegPercent: Double?
}

enum FoodLookupError: LocalizedError {
    case offline
    case server

    var errorDescription: String? {
        switch self {
        case .offline: "You're offline. Check your connection and try again."
        case .server: "The food database didn't answer. Try again in a moment."
        }
    }
}

enum FoodDatabase {
    static let fields = [
        "code", "product_name", "product_name_en", "generic_name", "brands", "ingredients_text", "ingredients_text_en",
        "nutriments", "nova_group", "categories_tags", "allergens_tags", "serving_quantity", "serving_size",
        "product_quantity", "product_quantity_unit", "quantity", "image_front_small_url", "image_front_url", "image_url",
        "fruits-vegetables-nuts_estimate_from_ingredients_100g",
    ].joined(separator: ",")

    /// Looks a barcode up. nil means the database doesn't have it.
    static func lookup(_ code: String) async throws -> FoodProduct? {
        #if DEBUG
        if TestHooks.mockFood { return try await MockFood.lookup(code) }
        #endif
        for candidate in Barcode.candidates(code) {
            if let product = try await fetch(candidate) { return product }
        }
        return nil
    }

    private static func fetch(_ code: String) async throws -> FoodProduct? {
        var url = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json")!
        url.queryItems = [URLQueryItem(name: "fields", value: fields)]
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.setValue("ClearBite/1.0 (iOS app)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw FoodLookupError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw FoodLookupError.server }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FoodLookupError.server }
        guard (json["status"] as? Int) == 1 || (json["status"] as? String) == "success",
              let p = json["product"] as? [String: Any] else { return nil }
        return parse(p, code: code)
    }

    static func parse(_ p: [String: Any], code: String) -> FoodProduct {
        func str(_ key: String) -> String? {
            guard let s = p[key] as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        func dbl(_ value: Any?) -> Double? {
            if let d = value as? Double { return d }
            if let i = value as? Int { return Double(i) }
            if let s = value as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
            return nil
        }
        var nutriments: [String: Double] = [:]
        for (key, value) in (p["nutriments"] as? [String: Any]) ?? [:] {
            if let d = dbl(value) { nutriments[key] = d }
        }
        let brand = str("brands")?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        let name = str("product_name_en") ?? str("product_name") ?? str("generic_name") ?? "Unnamed product"
        return FoodProduct(
            code: code,
            name: name,
            brand: brand,
            ingredients: str("ingredients_text_en") ?? str("ingredients_text"),
            nutriments: nutriments,
            nova: (p["nova_group"] as? Int) ?? dbl(p["nova_group"]).map { Int($0) },
            categories: (p["categories_tags"] as? [String]) ?? [],
            allergens: (p["allergens_tags"] as? [String]) ?? [],
            servingQuantity: dbl(p["serving_quantity"]),
            servingSize: str("serving_size"),
            productQuantity: dbl(p["product_quantity"]),
            quantityUnit: str("product_quantity_unit"),
            imageURL: str("image_front_url") ?? str("image_url") ?? str("image_front_small_url"),
            fruitVegPercent: dbl(p["fruits-vegetables-nuts_estimate_from_ingredients_100g"])
        )
    }
}

/// Barcodes and the QR codes on packaging.
enum Barcode {
    /// Pulls a product number out of what the camera read. QR codes only count when they carry one
    /// (GS1 Digital Link like https://id.gs1.org/01/00012345678905, or a GS1 element string).
    static func productNumber(from raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = text.filter(\.isNumber)
        if digits.count == text.count, [8, 12, 13, 14].contains(digits.count) { return digits }
        if let range = text.range(of: #"/01/(\d{14})"#, options: .regularExpression) {
            return String(text[range].dropFirst(4))
        }
        if let range = text.range(of: #"^\(?01\)?(\d{14})"#, options: .regularExpression) {
            return String(text[range].filter(\.isNumber).dropFirst(2).prefix(14))
        }
        return nil
    }

    /// The forms Open Food Facts might file a code under.
    static func candidates(_ code: String) -> [String] {
        var out: [String] = []
        func add(_ c: String) { if !c.isEmpty, !out.contains(c) { out.append(c) } }
        var c = code.filter(\.isNumber)
        if c.count == 14, c.hasPrefix("0") { c.removeFirst() }
        add(c)
        if c.count == 12 { add("0" + c) }
        if c.count == 13, c.hasPrefix("0") { add(String(c.dropFirst())) }
        if c.count == 8, let upcA = expandUPCE(c) {
            add(upcA)
            add("0" + upcA)
        }
        return out
    }

    /// UPC-E to UPC-A, the standard way.
    static func expandUPCE(_ code: String) -> String? {
        let d = code.compactMap { $0.wholeNumberValue }
        guard d.count == 8, d[0] == 0 || d[0] == 1 else { return nil }
        let m = Array(d[1...6])
        let body: [Int]
        switch m[5] {
        case 0, 1, 2: body = [m[0], m[1], m[5], 0, 0, 0, 0, m[2], m[3], m[4]]
        case 3: body = [m[0], m[1], m[2], 0, 0, 0, 0, 0, m[3], m[4]]
        case 4: body = [m[0], m[1], m[2], m[3], 0, 0, 0, 0, 0, m[4]]
        default: body = [m[0], m[1], m[2], m[3], m[4], 0, 0, 0, 0, m[5]]
        }
        return ([d[0]] + body + [d[7]]).map(String.init).joined()
    }
}

/// Reads a product's ingredients and nutrition facts into Components: real amounts per serving for scoring,
/// plus the 0 to 3 levels, which fill in whatever the label leaves out.
enum ProductAnalyzer {
    static func components(_ p: FoodProduct) -> Components {
        var c = Components()
        let cats = Set(p.categories)
        func cat(_ names: String...) -> Bool { names.contains { cats.contains("en:" + $0) } }
        let name = p.name.lowercased()

        // Drink and serving.
        let unit = (p.quantityUnit ?? "").lowercased()
        let servingText = (p.servingSize ?? "").lowercased()
        c.isDrink = cat("beverages", "drinks", "sodas", "waters", "juices", "milks", "alcoholic-beverages", "energy-drinks", "plant-based-milks")
            || unit == "ml" || unit == "l" || unit == "cl" || servingText.contains("ml") || servingText.contains("fl oz")
        let serving: Double
        if let s = p.servingQuantity, s > 0, s <= (c.isDrink ? 750 : 600) {
            serving = s
        } else if c.isDrink {
            serving = (p.productQuantity.map { (100...600).contains($0) } ?? false) ? p.productQuantity! : 250
        } else {
            serving = (p.productQuantity.map { (10...120).contains($0) } ?? false) ? p.productQuantity! : 50
        }
        let servingWords: String
        if let s = p.servingSize?.trimmingCharacters(in: .whitespaces), !s.isEmpty, s.count <= 24, s.first?.isNumber == true {
            servingWords = s.lowercased()
        } else {
            servingWords = c.isDrink ? "\(Int(serving)) ml" : "\(Int(serving)) g"
        }
        func perServing(_ key: String) -> Double? {
            if let v = p.nutriments["\(key)_serving"], p.servingQuantity == serving { return max(0, v) }
            return p.nutriments["\(key)_100g"].map { max(0, $0) * serving / 100 }
        }

        let items = Ingredients.split(p.ingredients ?? "")
        let ingredientText = items.map(\.text).joined(separator: ", ")
        let hasIngredients = !items.isEmpty

        // Dairy. Fermented dairy (cheese, yogurt, butter) shows a weaker link than milk, so it tops out at 2.
        let milkLevel = Ingredients.level(items, matching: Ingredients.milk)
        let fermentedLevel = min(2, Ingredients.level(items, matching: Ingredients.fermentedDairy))
        var dairy = max(milkLevel, fermentedLevel)
        let plantMilk = cat("plant-based-milks", "plant-based-beverages", "almond-milks", "soy-milks", "oat-milks", "rice-milks", "coconut-milks", "milk-substitutes")
        if !plantMilk, cat("milks", "dairy-drinks", "milk-drinks", "flavoured-milks", "ice-creams", "milkshakes") { dairy = 3 }
        else if cat("cheeses", "yogurts", "dairies", "dairy-desserts", "cream-cheeses") { dairy = max(dairy, 2) }
        if dairy == 0, !hasIngredients, p.allergens.contains("en:milk") { dairy = 1 }
        c.dairy = dairy
        let skimText = name + " " + ingredientText
        c.skimMilk = dairy >= 2 && (cat("skimmed-milks", "semi-skimmed-milks") || skimText.range(of: Ingredients.skim, options: .regularExpression) != nil)
        if c.skimMilk { c.notes["dairy"] = "Lower-fat milk, the kind most linked to breakouts." }
        else if dairy >= 1, let what = Ingredients.firstMatch(items, Ingredients.milk) ?? Ingredients.firstMatch(items, Ingredients.fermentedDairy) {
            c.notes["dairy"] = "Contains \(what)."
        }

        // Whey. Protein powders without whey (pea, soy) don't count.
        var whey = Ingredients.level(items, matching: Ingredients.whey)
        let milkProtein = Ingredients.level(items, matching: Ingredients.milkProtein)
        if milkProtein > 0 { whey = max(whey, max(1, milkProtein - 1)) }
        if cat("protein-powders", "whey-proteins", "bodybuilding-supplements", "protein-shakes", "protein-bars"), whey > 0 || !hasIngredients { whey = 3 }
        c.whey = whey
        if whey > 0, let what = Ingredients.firstMatch(items, Ingredients.whey) ?? Ingredients.firstMatch(items, Ingredients.milkProtein) {
            c.notes["whey"] = "Contains \(what)."
        }
        if whey > 0 { c.dairy = max(c.dairy, 1) }

        // Sugar level, for when there are no numbers.
        let sugarIngredient = Ingredients.level(items, matching: Ingredients.sugar)
        c.addedSugar = hasIngredients ? sugarIngredient > 0 : (p.nutriments["sugars_100g"] ?? 0) > 5 && c.dairy < 2
        if let grams = perServing("sugars") {
            c.sugarGrams = grams
            c.sugar = Components.sugarLevel(grams: grams, drink: c.isDrink, added: c.addedSugar, dairy: c.dairy)
        } else {
            c.sugar = sugarIngredient
        }

        // Refined carbs level.
        var refined = Ingredients.level(items, matching: Ingredients.refined, unless: Ingredients.wholeGrain)
        let wholeFirst = items.first.map { $0.text.range(of: Ingredients.wholeGrain, options: .regularExpression) != nil } ?? false
        if wholeFirst {
            refined = max(0, refined - 1)
        } else if cat("white-breads", "breads", "crackers", "breakfast-cereals", "pastas", "white-rices", "biscuits-and-cakes", "cakes", "pastries", "pizzas", "chips-and-fries", "crisps", "potato-crisps", "bagels", "donuts", "doughnuts", "cookies", "biscuits") {
            refined = max(refined, 2)
        }
        c.refinedCarbs = refined
        let refinedWhat = refined > 0 ? Ingredients.firstMatch(items, Ingredients.refined, unless: Ingredients.wholeGrain) : nil

        // Fried. Baked and air-fried versions aren't.
        var fried = 0
        if cat("chips-and-fries", "crisps", "potato-crisps", "tortilla-chips", "corn-chips", "french-fries", "fried-foods", "doughnuts", "donuts", "fried-chicken", "instant-noodles", "onion-rings") { fried = 3 }
        if ingredientText.range(of: #"\bfried\b|\bfrying\b"#, options: .regularExpression) != nil { fried = max(fried, 2) }
        if ingredientText.range(of: #"hydrogenated|shortening"#, options: .regularExpression) != nil { fried = max(fried, 1) }
        if name.range(of: #"\bbaked\b|air[- ]?fried|air[- ]?popped"#, options: .regularExpression) != nil { fried = min(fried, 1) }
        c.fried = fried
        if let sat = perServing("saturated-fat") {
            c.saturatedFat = sat < 1.5 ? 0 : sat < 4 ? 1 : sat < 8 ? 2 : 3
        } else if ingredientText.range(of: #"palm oil|palm kernel|lard|tallow"#, options: .regularExpression) != nil {
            c.saturatedFat = 1
        }

        // Chocolate.
        var choc = Ingredients.level(items, matching: Ingredients.chocolate)
        if cat("chocolates", "chocolate-candies", "dark-chocolates", "milk-chocolates", "cocoa-and-its-products", "chocolate-bars") { choc = 3 }
        c.chocolate = choc

        // Alcohol.
        let abv = p.nutriments["alcohol"] ?? p.nutriments["alcohol_100g"] ?? p.nutriments["alcohol_value"] ?? 0
        let alcoholFree = cat("alcohol-free-beers", "non-alcoholic-beverages", "alcohol-free-beverages")
            || name.range(of: #"non[- ]?alcoholic|alcohol[- ]free"#, options: .regularExpression) != nil
        if abv > 0.5 {
            c.alcohol = abv >= 8 ? 3 : 2
        } else if !alcoholFree, cat("alcoholic-beverages", "beers", "wines", "spirits", "ciders") {
            c.alcohol = 2
        }

        // What helps.
        c.omega3 = Ingredients.level(items, matching: Ingredients.omega3)
        if let fiber = perServing("fiber") {
            c.fiber = fiber < 1.5 ? 0 : fiber < 3 ? 1 : fiber < 6 ? 2 : 3
        }
        if wholeFirst { c.fiber = min(3, c.fiber + 1) }
        let fruitVeg = p.nutriments["fruits-vegetables-nuts-estimate-from-ingredients_100g"] ?? p.fruitVegPercent
            ?? p.nutriments["fruits-vegetables-legumes-estimate-from-ingredients_100g"]
        if let fv = fruitVeg {
            c.vegetables = fv < 20 ? 0 : fv < 40 ? 1 : fv < 70 ? 2 : 3
        } else if cat("vegetables", "fresh-vegetables", "fruits", "fresh-fruits", "salads") {
            c.vegetables = 3
        }

        // Ultra-processed.
        if let nova = p.nova {
            c.ultraProcessed = nova >= 4 ? 2 : nova == 3 ? 1 : 0
            if nova >= 4 { c.notes["processed"] = "Ultra-processed (NOVA group 4)." }
        }

        // The real amounts, and notes that say what they are per serving.
        let a = amounts(p, c, items: items, serving: serving, fruitVeg: fruitVeg, alcoholFree: alcoholFree, abv: abv, per: perServing)
        c.amounts = a
        let gl = a.glycemicLoad
        c.notes["refinedCarbs"] = "Glycemic load \(Int(gl.rounded())) (\(gl < 10 ? "low" : gl < 20 ? "medium" : "high")) per \(servingWords)."
            + (refinedWhat.map { " Made with \($0)." } ?? "")
        c.notes["sugar"] = String(format: "%.0f g added sugar per %@%@.", a.addedSugar, servingWords, c.isDrink ? ", in a drink, which hits fastest" : "")
        c.notes["fried"] = a.deepFried
            ? (a.satFat >= 1 ? String(format: "Fried, with %.1f g saturated fat per %@.", a.satFat, servingWords) : "Fried.")
            : String(format: "%.1f g saturated fat per %@.", a.satFat, servingWords)
        c.notes["fiber"] = String(format: "%.1f g fiber per %@.", a.fiber, servingWords)
        if a.milk > 0, !a.skimMilk { c.notes["dairy"] = String(format: "About %.0f ml of milk per %@.", a.milk, servingWords) }
        if a.alcohol > 0, abv > 0.5 { c.notes["alcohol"] = String(format: "About %.1f standard drinks (%.1f%% alcohol).", a.alcohol, abv) }
        return c
    }

    /// Real amounts per serving. Anything the label doesn't say comes from the levels.
    static func amounts(_ p: FoodProduct, _ c: Components, items: [Ingredients.Item], serving: Double, fruitVeg: Double?,
                        alcoholFree: Bool, abv: Double, per: (String) -> Double?) -> Amounts {
        var a = Amounts(levels: c)
        let cats = Set(p.categories)
        func cat(_ names: String...) -> Bool { names.contains { cats.contains("en:" + $0) } }
        let name = p.name.lowercased()
        let hasIngredients = !items.isEmpty
        func share(_ item: Ingredients.Item) -> Double { Ingredients.share(item, drink: c.isDrink) }

        // Dairy, by kind: milk counts most, then cheese, ice cream and yogurt.
        let plantMilk = cat("plant-based-milks", "plant-based-beverages", "almond-milks", "soy-milks", "oat-milks", "rice-milks", "coconut-milks", "milk-substitutes")
        let milkDrink = c.isDrink && !plantMilk && cat("milks", "cow-milks", "whole-milks", "skimmed-milks", "semi-skimmed-milks", "lactose-free-milks", "dairy-drinks", "milk-drinks", "flavoured-milks", "chocolate-milks", "milkshakes")
        let iceCream = cat("ice-creams", "ice-cream-tubs", "ice-cream-bars", "frozen-desserts") && c.dairy > 0
        let yogurt = cat("yogurts", "greek-style-yogurts", "fermented-milk-products", "skyrs", "kefirs")
        let creamy = cat("cream-cheeses", "butters", "creams", "sour-creams", "dairy-spreads", "whipped-creams")
        let cheese = cat("cheeses")
        if milkDrink || iceCream || yogurt || creamy || cheese || hasIngredients {
            a.milk = 0; a.cheese = 0; a.yogurt = 0; a.iceCream = 0; a.otherDairy = 0
            if milkDrink {
                a.milk = serving * (cat("flavoured-milks", "chocolate-milks", "milkshakes") ? 0.85 : 1)
            } else if iceCream {
                a.iceCream = serving
            } else if yogurt {
                a.yogurt = serving
            } else if creamy {
                a.otherDairy = serving
            } else if cheese {
                a.cheese = serving
            } else if !plantMilk, let item = Ingredients.firstItem(items, [Ingredients.milk, Ingredients.fermentedDairy]) {
                let grams = serving * share(item)
                let text = item.text
                func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
                if has(#"\b(cheese|cheddar|mozzarella|parmesan)\b"#) { a.cheese = grams }
                else if has(#"\b(yogh?urt|kefir)\b"#) { a.yogurt = grams }
                else if has(#"\bice cream\b"#) { a.iceCream = grams }
                else if c.isDrink, has(#"\bmilk\b"#), !has(#"powder|solids|dry|dried|condensed|evaporated|chocolate"#) { a.milk = grams }
                else { a.otherDairy = grams }
            }
        }
        a.skimMilk = a.milk > 0 && c.skimMilk

        // Whey: protein products made with whey or milk protein. A pinch of whey powder in a snack barely counts.
        let protein = per("proteins") ?? 0
        let proteinProduct = cat("protein-powders", "whey-proteins", "bodybuilding-supplements", "protein-shakes", "protein-bars", "protein-drinks")
            || name.contains("protein")
        let wheyItem = Ingredients.firstItem(items, [Ingredients.whey, Ingredients.milkProtein])
        if proteinProduct {
            if let item = wheyItem, !item.minor, item.index < 4 {
                a.whey = protein * (item.index == 0 ? 0.85 : 0.65)
            } else if hasIngredients {
                a.whey = 0
            } else if cat("protein-powders", "whey-proteins") {
                a.whey = protein * 0.8
            }
        } else if let item = wheyItem {
            let concentrate = item.text.range(of: #"protein|isolate|concentrate|wpc|wpi"#, options: .regularExpression) != nil
            a.whey = min(concentrate ? 15 : 2, serving * share(item) * (concentrate ? 0.8 : 0.12))
        } else if hasIngredients {
            a.whey = 0
        }

        // Carbs, sugar, fiber and fat from the nutrition facts.
        if let carbs = per("carbohydrates") {
            let sugars = per("sugars") ?? 0
            a.sugar = sugars
            // US labels count fiber and sugar alcohols in carbs; neither raises blood sugar much.
            a.carbs = max(sugars, carbs - (per("fiber") ?? 0) - (per("polyols") ?? 0), 0)
        } else if let sugars = per("sugars") {
            a.sugar = sugars
            a.carbs = max(a.carbs, sugars)
        }
        if let fiber = per("fiber") { a.fiber = fiber }
        if let sat = per("saturated-fat") { a.satFat = sat }
        a.deepFried = c.fried >= 2

        // Fruit, veggies and beans. Juice, chips and fries don't count.
        let starchy = cat("chips-and-fries", "crisps", "potato-crisps", "french-fries", "tortilla-chips", "corn-chips")
        if c.isDrink || starchy {
            a.produce = 0
        } else if let fv = fruitVeg {
            a.produce = serving * max(0, min(100, fv)) / 100
        } else if cat("vegetables", "fresh-vegetables", "fruits", "fresh-fruits", "salads", "legumes", "bananas", "apples") {
            a.produce = serving
        } else if hasIngredients {
            a.produce = 0
        }

        // Added sugar. Juice and soda sugar all counts (it's "free sugar"); the natural sugar in milk and fruit doesn't.
        let juice = cat("fruit-juices", "juices", "orange-juices", "apple-juices", "nectars", "smoothies", "fruit-based-beverages")
        let sodaLike = cat("sodas", "soft-drinks", "carbonated-drinks", "energy-drinks", "iced-teas", "sports-drinks", "lemonades", "sweetened-beverages")
        let sugarFirst = Ingredients.level(items, matching: Ingredients.sugar) == 3
        let estimated: Double = {
            guard hasIngredients else { return c.addedSugar ? a.sugar : 0 }
            guard Ingredients.level(items, matching: Ingredients.sugar) > 0 else { return 0 }
            let natural = a.milk * 0.048 + a.yogurt * 0.04 + a.iceCream * 0.06 + a.produce * 0.08
            return max(0, a.sugar - natural)
        }()
        if juice || (sodaLike && !milkDrink) {
            a.addedSugar = a.sugar
        } else if let added = per("added-sugars"), !(sugarFirst && added < a.sugar * 0.5) {
            // The US label's own number, unless it says almost none while sugar leads the ingredients (bad data).
            a.addedSugar = min(max(0, added), max(a.sugar, added))
        } else if hasIngredients || !c.addedSugar {
            a.addedSugar = estimated
        }

        // Chocolate.
        if cat("chocolates", "milk-chocolates", "dark-chocolates", "white-chocolates", "chocolate-bars") {
            a.chocolate = serving
        } else if cat("chocolate-candies", "filled-chocolates", "bonbons", "candy-bars") {
            a.chocolate = serving * 0.45
        } else if let item = Ingredients.firstItem(items, [Ingredients.chocolate]) {
            a.chocolate = c.isDrink ? min(8, serving * 0.02) : serving * share(item)
        } else if hasIngredients {
            a.chocolate = 0
        }

        // Alcohol in standard drinks (14 g of alcohol each).
        if alcoholFree {
            a.alcohol = 0
        } else if abv > 0.5 {
            a.alcohol = c.isDrink ? serving * abv / 100 * 0.789 / 14 : 0
        } else if c.alcohol == 0 {
            a.alcohol = 0
        }

        // Oily fish.
        if cat("salmons", "smoked-salmons", "sardines", "mackerels", "herrings", "anchovies", "trouts", "fatty-fishes", "canned-salmons", "canned-sardines") {
            a.oilyFish = serving
        } else if cat("tunas", "canned-tunas") {
            a.oilyFish = serving * 0.5
        } else if let item = Ingredients.firstItem(items, [Ingredients.oilyFish]) {
            a.oilyFish = serving * share(item)
        } else if hasIngredients {
            a.oilyFish = 0
        }

        if let nova = p.nova { a.ultraProcessed = nova >= 4 }
        a.gi = a.carbs > 0 ? glycemicIndex(p, a, items: items, drink: c.isDrink, milkDrink: milkDrink, plantMilk: plantMilk, refined: c.refinedCarbs) : 0
        return a
    }

    /// A typical glycemic index for a product's carbs, from what kind of food it is (published GI tables by food
    /// type). Good to about plus or minus 10, which is enough to rank foods.
    static func glycemicIndex(_ p: FoodProduct, _ a: Amounts, items: [Ingredients.Item], drink: Bool, milkDrink: Bool, plantMilk: Bool, refined: Int) -> Double {
        let cats = Set(p.categories)
        func cat(_ names: String...) -> Bool { names.contains { cats.contains("en:" + $0) } }
        let name = p.name.lowercased()
        func named(_ pattern: String) -> Bool { name.range(of: pattern, options: .regularExpression) != nil }
        let sugarShare = a.carbs > 0 ? min(1, a.sugar / a.carbs) : 0
        let wholeFirst = items.first.map { $0.text.range(of: Ingredients.wholeGrain, options: .regularExpression) != nil } ?? false

        if drink {
            if milkDrink { return a.addedSugar > 5 ? 45 : 35 }
            if plantMilk { return named(#"\boat"#) ? 65 : named(#"\brice"#) ? 80 : named(#"\bsoy"#) ? 35 : 40 }
            if cat("sports-drinks") { return 78 }
            if cat("beers") { return 66 }
            if cat("fruit-juices", "juices", "orange-juices", "apple-juices", "nectars", "smoothies") { return 50 }
            if cat("coffee-drinks", "iced-coffees") { return 50 }
            return 63
        }
        if cat("candies", "confectioneries", "gummies", "jelly-beans", "lollipops", "marshmallows", "fruit-snacks", "hard-candies"),
           !cat("chocolate-candies", "chocolates") { return 75 }
        if cat("dark-chocolates") { return 25 }
        if cat("chocolates", "milk-chocolates", "chocolate-bars", "chocolate-candies", "white-chocolates") { return 43 }
        if cat("protein-bars") { return 35 }
        if cat("doughnuts", "donuts") { return 76 }
        if cat("pretzels") { return 83 }
        if cat("crackers", "rice-cakes") { return 72 }
        if cat("cookies", "biscuits") { return 62 }
        if cat("cakes", "muffins", "pastries", "biscuits-and-cakes", "waffles", "pancakes") { return 67 }
        if cat("breakfast-cereals") {
            if wholeFirst, named(#"\boat|granola|muesli"#) { return 57 }
            return sugarShare > 0.3 ? 70 : 78
        }
        if cat("rolled-oats", "oat-flakes", "porridges", "oatmeals") { return named("instant") ? 70 : 55 }
        if cat("granola-bars", "cereal-bars") { return 60 }
        if cat("tortillas", "wraps", "flatbreads") { return 45 }
        if cat("breads", "white-breads", "sandwich-breads", "bagels", "buns", "rolls", "hamburger-buns", "hot-dog-buns") {
            if named("sourdough") { return 54 }
            if named(#"\brye|pumpernickel"#) { return 50 }
            return wholeFirst ? 70 : 75
        }
        if cat("instant-noodles", "pastas", "noodles", "spaghetti", "macaroni") { return 50 }
        if cat("rices", "white-rices", "long-grain-rices", "basmati-rices", "brown-rices", "jasmine-rices") {
            if named("instant|minute|microwav") { return 80 }
            if named("basmati") { return 58 }
            if named("brown|wild") || cat("brown-rices") { return 65 }
            return 72
        }
        if cat("popcorn", "popcorns") { return 65 }
        if cat("potato-crisps", "crisps") { return 56 }
        if cat("tortilla-chips", "corn-chips") { return 63 }
        if cat("french-fries") { return 63 }
        if cat("mashed-potatoes", "potatoes") { return 82 }
        if cat("pizzas") { return 60 }
        if cat("legumes", "beans", "lentils", "chickpeas", "hummus", "hummus-dips") { return 30 }
        if cat("dried-fruits") { return 60 }
        if cat("bananas") { return 51 }
        if cat("apples") { return 36 }
        if cat("fruits", "fresh-fruits", "fruit-compotes") { return 45 }
        if cat("yogurts", "greek-style-yogurts", "fermented-milk-products", "skyrs") { return 35 }
        if cat("ice-creams", "frozen-desserts") { return 55 }
        if cat("nuts", "nut-butters", "peanut-butters", "seeds", "almonds") { return 20 }
        if cat("honeys", "syrups", "jams", "sweet-spreads", "sugars") { return 60 }
        if sugarShare > 0.6 { return 65 }
        if refined >= 2 { return 70 }
        if wholeFirst { return 60 }
        return 55
    }
}

/// Ingredient-list reading: split at top-level commas, then match by position (earlier means more of it).
enum Ingredients {
    struct Item {
        let text: String
        let index: Int
        let minor: Bool
    }

    static func split(_ raw: String) -> [Item] {
        var text = raw.lowercased()
        if let colon = text.range(of: "ingredients:") { text = String(text[colon.upperBound...]) }
        var parts: [String] = []
        var current = ""
        var depth = 0
        for ch in text {
            if ch == "(" || ch == "[" { depth += 1 }
            if ch == ")" || ch == "]" { depth = max(0, depth - 1) }
            if (ch == "," || ch == ";") && depth == 0 {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        var items: [Item] = []
        var minor = false
        for part in parts {
            var t = part.trimmingCharacters(in: CharacterSet(charactersIn: " .*_\n\t"))
            if t.isEmpty { continue }
            // "Contains 2% or less of: salt, ..." means everything from here on is a small amount.
            if t.range(of: #"(less than|or less of|contains less)"#, options: .regularExpression) != nil {
                minor = true
                if let colon = t.range(of: ":") { t = String(t[colon.upperBound...]).trimmingCharacters(in: .whitespaces) }
            }
            items.append(Item(text: t, index: items.count, minor: minor))
        }
        return items
    }

    static let milk = #"\b(milk|cream|ice cream|buttermilk|milk powder|milk solids|milkfat|milk fat|lactose|whole milk|condensed milk|lait|leche|crème|creme|nata)\b"#
    static let fermentedDairy = #"\b(cheese|cheddar|mozzarella|parmesan|yogh?urt|kefir|butter|ghee|curds?|fromage|queso|beurre)\b"#
    static let whey = #"\b(whey|wpc|wpi|lactoserum|lactosérum)\b"#
    static let milkProtein = #"\b(casein|caseinate|milk protein)\b"#
    static let skim = #"(skim|skimmed|non-?fat|fat[- ]free|low[- ]?fat|reduced[- ]fat|1%|2%)\s*(dry\s+)?milk"#
    static let sugar = #"\b(sugar|sugars|cane juice|syrup|dextrose|fructose|glucose|sucrose|maltose|maltodextrin|honey|molasses|nectar|invert|treacle|caramel|juice concentrate|sucre|azúcar|azucar|sirop|jarabe|miel)\b"#
    static let refined = #"\b(enriched|bleached|white flour|wheat flour|flour|white rice|rice flour|cornstarch|corn starch|modified (food )?starch|potato starch|tapioca starch|potato flakes|dehydrated potato(es)?|potatoes|maltodextrin|semolina|corn flour|cornmeal|degermed|crisped rice|puffed rice)\b"#
    static let wholeGrain = #"\b(whole|wholegrain|wholemeal|oats?|oatmeal|bran|almond flour|coconut flour|chickpea flour|lentil|bean)\b"#
    static let chocolate = #"\b(cocoa|cacao|chocolate|chocolat)\b"#
    static let oilyFish = #"\b(salmon|sardines?|mackerel|herring|anchov(y|ies)|trout)\b"#
    static let omega3 = #"\b(salmon|sardines?|mackerel|herring|anchov(y|ies)|trout|flax ?seeds?|flax|linseeds?|chia|walnuts?|hemp seeds?|algal oil|fish oil|omega[- ]?3)\b"#
    /// Plant milks, nut butters and the like that the dairy pattern would otherwise catch.
    static let notDairy = #"(coconut|almond|oat|soy|soya|rice|cashew|hemp|pea|peanut|cocoa|cacao|shea|nut|seed|sunflower|apple)\s+(milk|butter|cream|beverage|drink)|cream of tartar|non-?dairy|dairy[- ]free|creamer|milk thistle"#
    static let excluded = #"no added sugar|sugar[- ]free|unsweetened|sugar alcohol"#

    private static func clean(_ text: String, for pattern: String) -> String {
        var t = text
        if pattern == milk || pattern == fermentedDairy {
            t = t.replacingOccurrences(of: notDairy, with: " ", options: .regularExpression)
        }
        if pattern == sugar {
            t = t.replacingOccurrences(of: excluded, with: " ", options: .regularExpression)
        }
        return t
    }

    /// 3 if it's one of the first two ingredients, 2 if in the first five, 1 if anywhere else, 0 if absent.
    static func level(_ items: [Item], matching pattern: String, unless: String? = nil) -> Int {
        var best = 0
        for item in items {
            let text = clean(item.text, for: pattern)
            guard text.range(of: pattern, options: .regularExpression) != nil else { continue }
            if let unless, text.range(of: unless, options: .regularExpression) != nil { continue }
            let level = item.minor ? 1 : item.index < 2 ? 3 : item.index < 5 ? 2 : 1
            best = max(best, level)
        }
        return best
    }

    /// Roughly how much of the product one ingredient is, from where it sits in the list (ingredients are listed by weight).
    static func share(_ item: Item, drink: Bool) -> Double {
        if item.minor { return 0.015 }
        switch item.index {
        case 0: return drink ? 0.6 : 0.5
        case 1: return drink ? 0.35 : 0.25
        case 2: return 0.12
        case 3, 4: return 0.08
        default: return 0.04
        }
    }

    /// The earliest ingredient that matches any of the patterns.
    static func firstItem(_ items: [Item], _ patterns: [String]) -> Item? {
        items.first { item in patterns.contains { clean(item.text, for: $0).range(of: $0, options: .regularExpression) != nil } }
    }

    /// The first ingredient that matched, cleaned up for display.
    static func firstMatch(_ items: [Item], _ pattern: String, unless: String? = nil) -> String? {
        for item in items {
            let text = clean(item.text, for: pattern)
            guard text.range(of: pattern, options: .regularExpression) != nil else { continue }
            if let unless, text.range(of: unless, options: .regularExpression) != nil { continue }
            // "protein blend (whey protein isolate, ...)" should show the part that matched, not "protein blend".
            let pieces = item.text.split(whereSeparator: { "(),[]:".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
            var shown = pieces.first { clean($0, for: pattern).range(of: pattern, options: .regularExpression) != nil } ?? pieces.first ?? item.text
            shown = shown.trimmingCharacters(in: .whitespaces)
            return shown.count > 40 ? String(shown.prefix(40)) + "…" : shown
        }
        return nil
    }
}
