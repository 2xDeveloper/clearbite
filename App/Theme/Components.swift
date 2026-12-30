import SwiftUI

/// The main call to action: a full-width gradient capsule.
struct PrimaryButton: View {
    let title: String
    var symbol: String? = nil
    var enabled: Bool = true
    var busy: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            guard enabled, !busy else { return }
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                if busy {
                    ProgressView().tint(.white)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                }
                Text(title).font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(
                Capsule().fill(enabled ? AnyShapeStyle(CB.brand) : AnyShapeStyle(Color.white.opacity(0.1)))
            )
            .opacity(enabled ? 1 : 0.55)
        }
        .buttonStyle(PressStyle())
    }
}

/// A quieter button on a dark fill.
struct SecondaryButton: View {
    let title: String
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)) }
                Text(title).font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(CB.text)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Capsule().fill(CB.surface2))
            .overlay(Capsule().stroke(CB.stroke, lineWidth: 1))
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The standard rounded card.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 18
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(CB.surface))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(CB.stroke, lineWidth: 1))
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View { modifier(CardBackground(padding: padding)) }
}

/// An SF Symbol in a rounded square, gradient when it matters.
struct IconTile: View {
    let symbol: String
    var size: CGFloat = 44
    var lit: Bool = true
    var tint: Color? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(lit || tint != nil ? .white : CB.sub)
            )
    }

    private var fill: AnyShapeStyle {
        if let tint { return AnyShapeStyle(tint.opacity(0.9)) }
        return lit ? AnyShapeStyle(CB.brandDiagonal) : AnyShapeStyle(CB.surface2)
    }
}

/// The big percentage ring.
struct RiskRing: View {
    let risk: Int
    var size: CGFloat = 190
    var lineWidth: CGFloat = 16
    var caption: String = "acne risk"
    @State private var shown: Double = 0

    var body: some View {
        let level = RiskLevel(risk: risk)
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown / 100)
                .stroke(
                    AngularGradient(colors: level.gradient + [level.gradient[0]], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(Int(shown.rounded()))")
                        .font(CB.number(size * 0.3))
                        .contentTransition(.numericText(value: shown))
                    Text("%").font(CB.number(size * 0.13)).foregroundStyle(CB.sub)
                }
                Text(caption).font(.system(size: max(12, size * 0.075), weight: .medium)).foregroundStyle(CB.sub)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(risk) percent \(caption)")
        .accessibilityIdentifier("riskRing")
        .onAppear {
            withAnimation(.easeOut(duration: 1.1)) { shown = Double(risk) }
        }
        .onChange(of: risk) { _, new in
            withAnimation(.easeOut(duration: 0.6)) { shown = Double(new) }
        }
    }
}

/// A small "64%" pill colored by level.
struct RiskPill: View {
    let risk: Int
    var body: some View {
        let level = RiskLevel(risk: risk)
        Text("\(risk)%")
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .foregroundStyle(level.color)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(level.color.opacity(0.14)))
    }
}

struct LevelTag: View {
    let level: RiskLevel
    var body: some View {
        Text(level.title.uppercased())
            .font(.system(size: 12, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(level.color)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(level.color.opacity(0.14)))
    }
}

/// A small gray heading over a group of cards.
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1)
            .foregroundStyle(CB.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A thin progress bar with the brand gradient.
struct GradientBar: View {
    let value: Double // 0...1
    var height: CGFloat = 6
    var colors: [Color]? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(colors.map { AnyShapeStyle(LinearGradient(colors: $0, startPoint: .leading, endPoint: .trailing)) } ?? AnyShapeStyle(CB.brand))
                    .frame(width: max(height, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
    }
}

/// A row of short text chips that wrap onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct Chip: View {
    let text: String
    var selected: Bool = false
    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(selected ? .white : CB.text)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(
                Capsule().fill(selected ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.surface2))
            )
            .overlay(Capsule().stroke(selected ? Color.clear : CB.stroke, lineWidth: 1))
    }
}

/// Fine print under results.
struct Disclaimer: View {
    var body: some View {
        Text("ClearBite gives estimates based on research on diet and acne. It's not medical advice. For severe or painful acne, see a dermatologist.")
            .font(.system(size: 12))
            .foregroundStyle(CB.faint)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
