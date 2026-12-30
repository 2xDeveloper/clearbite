import PhotosUI
import SwiftUI

/// Home: scan a barcode, snap your food, see today and recent scans.
struct ScanTab: View {
    @Environment(AppStore.self) private var store
    @State private var scanning = false
    @State private var typing = false
    @State private var photoSource: PhotoSource?
    @State private var libraryItem: PhotosPickerItem?
    @State private var openScan: UUID?

    enum PhotoSource: Identifiable {
        case camera, data(Data)
        var id: String {
            switch self {
            case .camera: "camera"
            case .data(let d): "data-\(d.count)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    actions
                    if let due = store.dueCheckIns.first { dueCard(due) }
                    today
                    recent
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(CB.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(isPresented: $scanning) {
            ScanFlow(mode: .camera)
        }
        .fullScreenCover(isPresented: $typing) {
            ScanFlow(mode: .typing)
        }
        .fullScreenCover(item: $photoSource) { source in
            switch source {
            case .camera: PhotoFlow(start: .camera)
            case .data(let data): PhotoFlow(start: .photo(data))
            }
        }
        .sheet(item: Binding(get: { openScan.map(IDBox.init) }, set: { openScan = $0?.id })) { box in
            ResultSheet(scanID: box.id)
        }
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { photoSource = .data(data) }
                libraryItem = nil
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.system(size: 15, weight: .medium)).foregroundStyle(CB.sub)
                Text("What are you eating?").font(CB.title(30)).foregroundStyle(CB.text)
            }
            Spacer()
            AppMark(size: 40)
        }
        .padding(.top, 12)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                Haptics.tap()
                scanning = true
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 30, weight: .semibold))
                        .frame(width: 56, height: 56)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.18)))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Scan a barcode").font(.system(size: 20, weight: .bold))
                        Text("Or the QR code on the pack").font(.system(size: 14)).opacity(0.85)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 16, weight: .bold)).opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(CB.brandDiagonal))
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("scanBarcode")

            HStack(spacing: 12) {
                Button {
                    Haptics.tap()
                    photoSource = .camera
                } label: {
                    actionTile(symbol: "camera.fill", title: "Snap your food", detail: "Meals, drinks, labels")
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("snapFood")

                PhotosPicker(selection: $libraryItem, matching: .images) {
                    actionTile(symbol: "photo.on.rectangle", title: "From photos", detail: "Pick a picture")
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("pickPhoto")
            }

            Button {
                typing = true
            } label: {
                Label("Type a barcode instead", systemImage: "keyboard")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(CB.sub)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
            }
            .accessibilityIdentifier("typeBarcode")
        }
    }

    private func actionTile(symbol: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            IconTile(symbol: symbol, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text)
                Text(detail).font(.system(size: 13)).foregroundStyle(CB.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(CB.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(CB.stroke, lineWidth: 1))
    }

    private func dueCard(_ c: CheckIn) -> some View {
        Button {
            store.openCheckIn = c.id
            store.tab = .checkIns
        } label: {
            HStack(spacing: 14) {
                IconTile(symbol: "bell.badge.fill", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Skin check-in waiting").font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text)
                    Text("After \(c.foodsText)").font(.system(size: 14)).foregroundStyle(CB.sub).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(CB.faint)
            }
            .card(padding: 16)
        }
        .buttonStyle(PressStyle())
    }

    @ViewBuilder
    private var today: some View {
        let eaten = store.eatenToday()
        if !eaten.isEmpty {
            let avg = eaten.map(\.risk).reduce(0, +) / eaten.count
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(text: "Today")
                HStack(spacing: 16) {
                    RiskRing(risk: avg, size: 78, lineWidth: 8, caption: "avg")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(eaten.count) thing\(eaten.count == 1 ? "" : "s") logged").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.text)
                        Text(todayLine(eaten)).font(.system(size: 14)).foregroundStyle(CB.sub).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .card(padding: 16)
            }
        }
    }

    private func todayLine(_ eaten: [ScanRecord]) -> String {
        let high = eaten.filter { $0.risk >= 60 }.count
        if high == 0 { return "Nothing high-risk so far. Nice." }
        return "\(high) high-risk. We'll check in on your skin in a few days."
    }

    @ViewBuilder
    private var recent: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Recent scans")
            if store.scans.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.system(size: 26)).foregroundStyle(CB.faint)
                    Text("Your scans show up here.").font(.system(size: 15)).foregroundStyle(CB.sub)
                    Text("Try the drink next to you.").font(.system(size: 13)).foregroundStyle(CB.faint)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .card()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.scans.prefix(5).enumerated()), id: \.element.id) { i, s in
                        Button { openScan = s.id } label: { ScanRow(scan: s) }
                            .buttonStyle(PressStyle())
                        if i < min(5, store.scans.count) - 1 { Divider().overlay(CB.stroke).padding(.leading, 68) }
                    }
                }
                .card(padding: 8)
            }
        }
    }
}

struct IDBox: Identifiable {
    let id: UUID
}

/// One line in a list of scans.
struct ScanRow: View {
    let scan: ScanRecord

    var body: some View {
        HStack(spacing: 12) {
            ScanThumb(scan: scan, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(scan.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(CB.text).lineLimit(1)
                HStack(spacing: 6) {
                    if scan.eatenAt != nil {
                        Label("Ate it", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon)
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(CB.sub)
                        Text("·").foregroundStyle(CB.faint)
                    }
                    Text(scan.brand ?? (scan.source == .photo ? "Photo" : "Barcode"))
                        .font(.system(size: 13)).foregroundStyle(CB.faint).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            RiskPill(risk: scan.risk)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct ScanThumb: View {
    let scan: ScanRecord
    var size: CGFloat = 48

    var body: some View {
        Group {
            if let image = ImageTools.load(scan.photoFile) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let url = scan.imageURL.flatMap(URL.init(string:)) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .background(CB.surface2)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            CB.surface2
            Image(systemName: scan.components.isDrink ? "cup.and.saucer.fill" : scan.source == .photo ? "fork.knife" : "barcode")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(RiskLevel(risk: scan.risk).color.opacity(0.9))
        }
    }
}
