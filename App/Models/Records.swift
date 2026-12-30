import Foundation

/// The AI's words about a food (or ClearBite's own, when the AI can't be reached).
struct AINote: Codable, Equatable {
    var summary: String
    var tip: String
    var swaps: [String]
    var fromAI: Bool
}

/// One scanned or photographed food.
struct ScanRecord: Codable, Identifiable, Equatable {
    enum Source: String, Codable { case barcode, photo }

    var id = UUID()
    var date = Date()
    var source: Source
    var title: String
    var brand: String?
    var barcode: String?
    var imageURL: String?
    var photoFile: String?
    var ingredients: String?
    var serving: String?
    var components: Components
    var assessment: Assessment
    var ai: AINote?
    var items: [String] = []
    var confidence: String?
    var eatenAt: Date?
    /// Which scoring made `assessment`. Nil on scans from the first version; old ones are scored again on launch.
    var engineVersion: Int? = AcneEngine.version

    var risk: Int { assessment.risk }
}

/// A "how's your skin?" question a few days (and two weeks) after eating something risky.
struct CheckIn: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case short, long }
    enum Outcome: String, Codable, CaseIterable {
        case worse, same, better

        var title: String {
            switch self {
            case .worse: "More breakouts"
            case .same: "About the same"
            case .better: "Clearer"
            }
        }

        var symbol: String {
            switch self {
            case .worse: "arrow.up.circle.fill"
            case .same: "equal.circle.fill"
            case .better: "sparkles"
            }
        }
    }

    var id = UUID()
    var created: Date
    var due: Date
    var scanIDs: [UUID]
    var foods: [String]
    var triggers: [String]
    var kind: Kind
    var outcome: Outcome?
    var answeredAt: Date?

    var isDue: Bool { outcome == nil && due <= Date() }

    var triggerList: [Trigger] { triggers.compactMap(Trigger.init(rawValue:)) }

    /// "Coca-Cola and a whey shake" or "Coca-Cola, pizza and 2 more".
    var foodsText: String {
        let unique = foods.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        switch unique.count {
        case 0: return "something risky"
        case 1: return unique[0]
        case 2: return "\(unique[0]) and \(unique[1])"
        case 3: return "\(unique[0]), \(unique[1]) and \(unique[2])"
        default: return "\(unique[0]), \(unique[1]) and \(unique.count - 2) more"
        }
    }
}

/// What check-ins have shown about one trigger.
struct TriggerStat: Identifiable {
    let trigger: Trigger
    var worse = 0
    var same = 0
    var better = 0

    var id: String { trigger.rawValue }
    var total: Int { worse + same + better }
    /// Nudges the quiz's number up or down a little per answer.
    var factor: Double { min(1.45, max(0.75, 1 + 0.12 * Double(worse - better))) }
}

struct Settings: Codable, Equatable {
    var remindersOn = true
    var delayDays = 3
    var followUp = true
    /// Foods at or above this risk get a check-in. 60 is "high", 34 is "medium and high".
    var threshold = 60
    var hour = 18
}

enum AppTab: Hashable { case scan, history, checkIns, profile }
