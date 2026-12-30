import SwiftUI
import UIKit

/// Full-screen barcode scanning: camera (or typing), lookup, then the result.
struct ScanFlow: View {
    enum Mode { case camera, typing }
    let mode: Mode

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable {
        case scanning, typing, looking(String), result(UUID), notFound(String), notProduct, failed(String), noCamera(denied: Bool)
    }

    @State private var phase: Phase = .scanning
    @State private var engine = CameraEngine()
    @State private var torch = false
    @State private var typed = ""
    @State private var photo = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        ZStack {
            CB.bg.ignoresSafeArea()
            switch phase {
            case .scanning, .looking:
                cameraLayer
            case .typing:
                typingLayer
            case .result(let id):
                ResultView(scanID: id, onClose: { dismiss() }, onScanAgain: { restart() })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .notFound(let code):
                message(symbol: "questionmark.circle.fill", title: "Not in the food database yet",
                        text: "Nobody's added barcode \(code) to Open Food Facts. Snap a photo of the food or its label instead and the AI will read it.",
                        primary: ("Snap a photo instead", "camera.fill", { photo = true }))
            case .notProduct:
                message(symbol: "qrcode", title: "That code isn't a product",
                        text: "This QR code links somewhere else and has no product number in it. Scan the barcode on the pack instead.",
                        primary: ("Scan again", "barcode.viewfinder", { restart() }))
            case .failed(let why):
                message(symbol: "wifi.exclamationmark", title: "Couldn't look that up", text: why,
                        primary: ("Try again", "arrow.clockwise", { restart() }))
            case .noCamera(let denied):
                message(symbol: "camera.fill", title: denied ? "Camera is off for ClearBite" : "No camera here",
                        text: denied ? "Turn on camera access in Settings to scan barcodes, or type the number under the barcode." : "Type the number under the barcode instead.",
                        primary: ("Type the barcode", "keyboard", { go(.typing) }),
                        settings: denied)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: phase)
        .fullScreenCover(isPresented: $photo) {
            PhotoFlow(start: .camera, onFinished: { dismiss() })
        }
        .onAppear {
            engine.onCode = { code in found(code) }
            if mode == .typing { phase = .typing } else { Task { await startCamera() } }
        }
        .onDisappear { engine.stop() }
    }

    // MARK: Camera

    private var cameraLayer: some View {
        ZStack {
            CameraPreview(engine: engine).ignoresSafeArea()
            Viewfinder()
            VStack {
                HStack {
                    roundButton("xmark", id: "closeScanner") { dismiss() }
                    Spacer()
                    roundButton(torch ? "flashlight.on.fill" : "flashlight.off.fill", id: "torch") {
                        torch.toggle()
                        engine.torch(torch)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                Spacer()
                VStack(spacing: 14) {
                    if case .looking = phase {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Looking it up…").font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 48)
                        .background(Capsule().fill(.ultraThinMaterial))
                    } else {
                        Text("Point at a barcode or QR code")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    Button { go(.typing) } label: {
                        Label("Type the number instead", systemImage: "keyboard")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 44)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                }
                .padding(.bottom, 40)
            }
        }
    }

    private func roundButton(_ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Circle().fill(.ultraThinMaterial))
        }
        .accessibilityIdentifier(id)
    }

    private func startCamera() async {
        guard CameraEngine.hasCamera else {
            phase = .noCamera(denied: false)
            return
        }
        if await CameraAccess.check() {
            engine.start()
        } else {
            phase = .noCamera(denied: true)
        }
    }

    // MARK: Typing

    private var typingLayer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("closeTyping")
                Spacer()
            }
            .padding(.horizontal, 8)
            VStack(alignment: .leading, spacing: 10) {
                Text("Type the barcode").font(CB.title(30)).foregroundStyle(CB.text)
                Text("The numbers under the bars, usually 12 or 13 digits.").font(.system(size: 16)).foregroundStyle(CB.sub)
                TextField("", text: $typed, prompt: Text("0 49000 02891 1").foregroundStyle(CB.faint))
                    .keyboardType(.numberPad)
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CB.text)
                    .focused($fieldFocused)
                    .padding(.horizontal, 18)
                    .frame(height: 72)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(CB.surface))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(fieldFocused ? AnyShapeStyle(CB.brand) : AnyShapeStyle(CB.stroke), lineWidth: fieldFocused ? 2 : 1))
                    .padding(.top, 18)
                    .accessibilityIdentifier("barcodeField")
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            Spacer()
            PrimaryButton(title: "Look it up", symbol: "magnifyingglass", enabled: typed.filter(\.isNumber).count >= 8) {
                fieldFocused = false
                found(typed.filter(\.isNumber))
            }
            .accessibilityIdentifier("lookUp")
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { fieldFocused = true } }
    }

    // MARK: Lookup

    private func found(_ raw: String) {
        if case .looking = phase { return }
        if case .result = phase { return }
        Haptics.success()
        engine.stop()
        phase = .looking(raw)
        Task {
            let outcome = await store.lookup(raw)
            switch outcome {
            case .found(let id): phase = .result(id)
            case .notFound(let code): phase = .notFound(code)
            case .notProduct: phase = .notProduct
            case .failed(let why): phase = .failed(why)
            }
            if case .result = phase {} else { Haptics.warning() }
        }
    }

    private func restart() {
        typed = ""
        torch = false
        if mode == .typing || !CameraEngine.hasCamera {
            go(.typing)
        } else {
            go(.scanning)
            engine.start()
        }
    }

    private func go(_ p: Phase) {
        withAnimation { phase = p }
    }

    private func message(symbol: String, title: String, text: String, primary: (String, String, () -> Void), settings: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 44, height: 44)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            Spacer()
            IconTile(symbol: symbol, size: 72)
            Text(title).font(CB.title(26)).foregroundStyle(CB.text).multilineTextAlignment(.center).padding(.top, 24)
            Text(text).font(.system(size: 16)).foregroundStyle(CB.sub).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            Spacer()
            VStack(spacing: 10) {
                PrimaryButton(title: primary.0, symbol: primary.1, action: primary.2)
                if settings {
                    SecondaryButton(title: "Open Settings", symbol: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else if phase != .typing, primary.1 != "keyboard" {
                    SecondaryButton(title: "Type the barcode", symbol: "keyboard") { go(.typing) }
                }
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
    }
}
