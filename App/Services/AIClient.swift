import CryptoKit
import Foundation
import Security

/// Talks to ClearBite's AI server (server/ in this repo), which holds the OpenAI key.
enum AIClient {
    struct PhotoResult: Decodable, Equatable {
        struct Item: Decodable, Equatable {
            var name: String
            var portion: String
        }

        /// The AI's estimate of what's in the photo, in real amounts. Scoring works from these.
        struct Estimate: Decodable, Equatable {
            var isDrink: Bool
            var netCarbsGrams: Double
            var glycemicIndex: Double
            var sugarGrams: Double
            var addedSugarGrams: Double
            var fiberGrams: Double
            var saturatedFatGrams: Double
            var deepFried: Bool
            var milkMl: Double
            var skimMilk: Bool
            var cheeseGrams: Double
            var yogurtGrams: Double
            var iceCreamGrams: Double
            var otherDairyGrams: Double
            var wheyGrams: Double
            var chocolateGrams: Double
            var alcoholDrinks: Double
            var oilyFishGrams: Double
            var produceGrams: Double
            var ultraProcessed: Bool
        }

        /// The 0 to 3 levels the first version of the app read. The server still sends them; they only fill in if amounts are missing.
        struct Parts: Decodable, Equatable {
            var isDrink: Bool
            var dairy: Int
            var skimMilk: Bool
            var whey: Int
            var sugarGrams: Double
            var addedSugar: Bool
            var refinedCarbs: Int
            var fried: Int
            var saturatedFat: Int
            var chocolate: Int
            var alcohol: Int
            var omega3: Int
            var fiber: Int
            var vegetables: Int
            var ultraProcessed: Int
        }

        var isFood: Bool
        var title: String
        var items: [Item]
        var confidence: String
        var amounts: Estimate?
        var components: Parts?
        var summary: String
        var tip: String
        var swaps: [String]

        /// The AI's estimates in the engine's terms.
        var engineComponents: Components {
            func lvl(_ v: Int) -> Int { max(0, min(3, v)) }
            var c = Components()
            if let p = components {
                c.isDrink = p.isDrink
                c.dairy = lvl(p.dairy)
                c.skimMilk = p.skimMilk
                c.whey = lvl(p.whey)
                c.sugarGrams = max(0, min(300, p.sugarGrams))
                c.addedSugar = p.addedSugar
                c.sugar = Components.sugarLevel(grams: c.sugarGrams ?? 0, drink: p.isDrink, added: p.addedSugar, dairy: c.dairy)
                c.refinedCarbs = lvl(p.refinedCarbs)
                c.fried = lvl(p.fried)
                c.saturatedFat = lvl(p.saturatedFat)
                c.chocolate = lvl(p.chocolate)
                c.alcohol = lvl(p.alcohol)
                c.omega3 = lvl(p.omega3)
                c.fiber = lvl(p.fiber)
                c.vegetables = lvl(p.vegetables)
                c.ultraProcessed = lvl(p.ultraProcessed)
            }
            if let e = amounts {
                // Clamp to sane numbers for one sitting, in case the AI misreads a family-size label.
                func amount(_ v: Double, _ top: Double) -> Double { v.isFinite ? max(0, min(top, v)) : 0 }
                var a = Amounts()
                a.carbs = amount(e.netCarbsGrams, 400)
                a.gi = a.carbs > 0 ? amount(e.glycemicIndex, 100) : 0
                a.sugar = amount(e.sugarGrams, 300)
                a.addedSugar = min(amount(e.addedSugarGrams, 300), max(a.sugar, a.carbs))
                a.fiber = amount(e.fiberGrams, 80)
                a.satFat = amount(e.saturatedFatGrams, 120)
                a.deepFried = e.deepFried
                a.milk = amount(e.milkMl, 2000)
                a.skimMilk = e.skimMilk && a.milk > 0
                a.cheese = amount(e.cheeseGrams, 500)
                a.yogurt = amount(e.yogurtGrams, 1000)
                a.iceCream = amount(e.iceCreamGrams, 1000)
                a.otherDairy = amount(e.otherDairyGrams, 500)
                a.whey = amount(e.wheyGrams, 120)
                a.chocolate = amount(e.chocolateGrams, 500)
                a.alcohol = amount(e.alcoholDrinks, 15)
                a.oilyFish = amount(e.oilyFishGrams, 1000)
                a.produce = amount(e.produceGrams, 2000)
                a.ultraProcessed = e.ultraProcessed
                c.isDrink = e.isDrink
                c.amounts = a
                c.sugarGrams = a.sugar
                c.addedSugar = a.addedSugar >= 3
                c.skimMilk = a.skimMilk
            }
            return c
        }
    }

    struct TipResult: Decodable, Equatable {
        var summary: String
        var tip: String
        var swaps: [String]
    }

    struct ProfileResult: Decodable, Equatable {
        struct Step: Decodable, Equatable {
            var title: String
            var detail: String
        }

        struct Watch: Decodable, Equatable {
            var trigger: String
            var note: String
        }

        var headline: String
        var acneType: String
        var summary: String
        var insights: [String]
        var plan: [Step]
        var watchList: [Watch]
    }

    enum Failure: LocalizedError, Equatable {
        case off, limit, paused, busy, refused, offline, bad

        var errorDescription: String? {
            switch self {
            case .off: "The AI isn't switched on yet. Barcode scans still work."
            case .limit: "You've hit today's limit for AI photos. Barcode scans still work, and photos come back tomorrow."
            case .paused: "The AI is taking a break for today. Barcode scans still work."
            case .busy: "The AI is busy right now. Try again in a moment."
            case .refused: "The AI couldn't analyze that photo. Try another angle."
            case .offline: "You're offline. Check your connection and try again."
            case .bad: "Something went wrong. Try again."
            }
        }
    }

    static func photo(jpeg: Data, profile: String, hint: String? = nil) async throws -> PhotoResult {
        #if DEBUG
        if TestHooks.mockAI { return try await MockAI.photo() }
        #endif
        var body: [String: Any] = ["image": jpeg.base64EncodedString(), "profile": profile]
        if let hint, !hint.isEmpty { body["hint"] = hint }
        return try await post("/v1/photo", body: body, timeout: 70)
    }

    static func tip(name: String, brand: String?, ingredients: String?, serving: String?, risk: Int, average: Int, factors: [String], profile: String) async throws -> TipResult {
        #if DEBUG
        if TestHooks.mockAI { return try await MockAI.tip(risk: risk) }
        #endif
        var product: [String: Any] = ["name": name]
        if let brand { product["brand"] = brand }
        if let ingredients { product["ingredients"] = String(ingredients.prefix(2400)) }
        if let serving { product["serving"] = serving }
        return try await post("/v1/tip", body: ["product": product, "risk": risk, "average": average, "factors": factors, "profile": profile], timeout: 40)
    }

    static func profile(survey: String, facts: String) async throws -> ProfileResult {
        #if DEBUG
        if TestHooks.mockAI { return try await MockAI.profile() }
        #endif
        return try await post("/v1/profile", body: ["survey": survey, "facts": facts], timeout: 60)
    }

    private struct Envelope<T: Decodable>: Decodable { let result: T }

    private static func post<T: Decodable>(_ path: String, body: [String: Any], timeout: TimeInterval) async throws -> T {
        var request = URLRequest(url: ServerConfig.baseURL.appendingPathComponent(path), timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(DeviceIdentity.header, forHTTPHeaderField: "x-clearbite-device")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw Failure.busy
        } catch {
            throw Failure.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200 {
            do {
                return try JSONDecoder().decode(Envelope<T>.self, from: data).result
            } catch {
                throw Failure.bad
            }
        }
        let code = (((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String) ?? ""
        switch (status, code) {
        case (429, _): throw Failure.limit
        case (422, _): throw Failure.refused
        case (_, "ai_off"), (_, "ai_down"): throw Failure.off
        case (_, "paused"): throw Failure.paused
        case (503, _): throw Failure.busy
        default: throw Failure.bad
        }
    }
}

// MARK: - Device identity

enum Keychain {
    private static func query(_ service: String, _ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func read(service: String, account: String) -> String? {
        var q = query(service, account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String, service: String, account: String) -> Bool {
        SecItemDelete(query(service, account) as CFDictionary)
        var q = query(service, account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// A random ID kept in the Keychain, so reinstalling doesn't reset the daily AI limits.
/// It goes out as "<id>.<HMAC of the id>", which the server checks before it does anything else.
enum DeviceIdentity {
    private static let service = "com.example.clearbite.device"
    private static let account = "id"

    static let header: String = {
        let id: String
        if let saved = Keychain.read(service: service, account: account) {
            id = saved
        } else if let saved = UserDefaults.standard.string(forKey: "deviceID") {
            id = saved
        } else {
            let new = UUID().uuidString.lowercased()
            if !Keychain.write(new, service: service, account: account) {
                UserDefaults.standard.set(new, forKey: "deviceID")
            }
            id = new
        }
        let code = HMAC<SHA256>.authenticationCode(for: Data(id.utf8), using: SymmetricKey(data: Data(ServerConfig.appSecret.utf8)))
        return id + "." + code.map { String(format: "%02x", $0) }.joined()
    }()
}
