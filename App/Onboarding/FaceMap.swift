import SwiftUI

/// "Where do you break out?": a face with tappable zones, plus body spots below it.
struct FaceMapQuestion: View {
    @Environment(AppStore.self) private var store
    let id: String

    var body: some View {
        let picked = Set(store.draft.picks(id))
        VStack(spacing: 22) {
            FaceMap(selected: picked) { toggle($0) }
                .frame(width: 250, height: 310)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Body")
                FlowLayout(spacing: 8) {
                    ForEach(FaceZone.body, id: \.id) { zone in
                        Button { toggle(zone.id) } label: { Chip(text: zone.title, selected: picked.contains(zone.id)) }
                            .buttonStyle(PressStyle())
                            .accessibilityIdentifier("zone.\(zone.id)")
                    }
                }
            }
        }
    }

    private func toggle(_ zone: String) {
        Haptics.pick()
        var picks = store.draft.picks(id).filter { $0 != "none" }
        if let i = picks.firstIndex(of: zone) { picks.remove(at: i) } else { picks.append(zone) }
        store.draft.picks[id] = picks
    }
}

struct FaceMap: View {
    let selected: Set<String>
    let onTap: (String) -> Void

    private struct Zone {
        let id: String
        let label: String
        let center: CGPoint // 0...1 of the frame
        let size: CGSize
        var rotation: Double = 0
        var round = true
    }

    private let zones: [Zone] = [
        Zone(id: "forehead", label: "Forehead", center: CGPoint(x: 0.5, y: 0.19), size: CGSize(width: 0.56, height: 0.15)),
        Zone(id: "nose", label: "T-zone", center: CGPoint(x: 0.5, y: 0.47), size: CGSize(width: 0.17, height: 0.22), round: false),
        Zone(id: "cheeks", label: "Cheek", center: CGPoint(x: 0.24, y: 0.53), size: CGSize(width: 0.24, height: 0.18)),
        Zone(id: "cheeks", label: "Cheek", center: CGPoint(x: 0.76, y: 0.53), size: CGSize(width: 0.24, height: 0.18)),
        Zone(id: "jawline", label: "Jaw", center: CGPoint(x: 0.21, y: 0.75), size: CGSize(width: 0.26, height: 0.1), rotation: 52),
        Zone(id: "jawline", label: "Jaw", center: CGPoint(x: 0.79, y: 0.75), size: CGSize(width: 0.26, height: 0.1), rotation: -52),
        Zone(id: "chin", label: "Chin", center: CGPoint(x: 0.5, y: 0.89), size: CGSize(width: 0.26, height: 0.1)),
    ]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                // Face outline, eyes and mouth, kept faint so the zones read first.
                Ellipse()
                    .fill(Color.white.opacity(0.03))
                    .overlay(Ellipse().stroke(Color.white.opacity(0.16), lineWidth: 1.5))
                    .frame(width: w * 0.9, height: h * 0.96)
                    .position(x: w / 2, y: h / 2)
                ForEach([0.36, 0.64], id: \.self) { x in
                    Capsule().fill(Color.white.opacity(0.18)).frame(width: w * 0.11, height: h * 0.022).position(x: w * x, y: h * 0.355)
                }
                Path { p in
                    p.move(to: CGPoint(x: w * 0.41, y: h * 0.7))
                    p.addQuadCurve(to: CGPoint(x: w * 0.59, y: h * 0.7), control: CGPoint(x: w * 0.5, y: h * 0.745))
                }
                .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 2, lineCap: .round))

                ForEach(Array(zones.enumerated()), id: \.offset) { item in
                    let zone = item.element
                    let on = selected.contains(zone.id)
                    zoneShape(zone, on: on)
                        .frame(width: zone.size.width * w, height: zone.size.height * h)
                        .overlay(
                            Text(zone.label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(on ? .white : CB.sub)
                                .rotationEffect(.degrees(-zone.rotation))
                                .fixedSize()
                        )
                        .rotationEffect(.degrees(zone.rotation))
                        .position(x: zone.center.x * w, y: zone.center.y * h)
                        .onTapGesture { onTap(zone.id) }
                        .accessibilityElement()
                        .accessibilityLabel(FaceZone.title(for: zone.id))
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("zone.\(zone.id)\(item.offset == 3 || item.offset == 5 ? ".2" : "")")
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: selected)
    }

    @ViewBuilder
    private func zoneShape(_ zone: Zone, on: Bool) -> some View {
        let fill: AnyShapeStyle = on ? AnyShapeStyle(CB.brandDiagonal) : AnyShapeStyle(Color.white.opacity(0.06))
        let stroke: AnyShapeStyle = on ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Color.white.opacity(0.25))
        if zone.round {
            Ellipse().fill(fill).overlay(Ellipse().stroke(stroke, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))).contentShape(Ellipse())
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(stroke, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}
