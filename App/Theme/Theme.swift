import SwiftUI
import UIKit

/// ClearBite's look: near-black background, color only on the controls (violet to pink), and a
/// green, amber, coral scale for risk.
enum CB {
    static let bg = Color(hex: 0x0A0A0F)
    static let surface = Color(hex: 0x15151D)
    static let surface2 = Color(hex: 0x1E1E2A)
    static let stroke = Color.white.opacity(0.08)
    static let text = Color.white
    static let sub = Color.white.opacity(0.66)
    static let faint = Color.white.opacity(0.42)

    static let violet = Color(hex: 0x8B5CF6)
    static let pink = Color(hex: 0xEC4899)
    static let brand = LinearGradient(colors: [violet, pink], startPoint: .leading, endPoint: .trailing)
    static let brandDiagonal = LinearGradient(colors: [violet, pink], startPoint: .topLeading, endPoint: .bottomTrailing)

    static let low = Color(hex: 0x34D399)
    static let mid = Color(hex: 0xFBBF24)
    static let high = Color(hex: 0xFB7185)

    static func title(_ size: CGFloat = 30) -> Font { .system(size: size, weight: .bold) }
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

/// The colors for low, medium and high. The levels themselves are in AcneEngine.swift.
extension RiskLevel {
    var color: Color {
        switch self {
        case .low: CB.low
        case .medium: CB.mid
        case .high: CB.high
        }
    }

    var gradient: [Color] {
        switch self {
        case .low: [Color(hex: 0x6EE7B7), Color(hex: 0x10B981)]
        case .medium: [Color(hex: 0xFDE68A), Color(hex: 0xF59E0B)]
        case .high: [Color(hex: 0xFDA4AF), Color(hex: 0xF43F5E)]
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func pick() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
