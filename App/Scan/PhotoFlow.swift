import PhotosUI
import SwiftUI
import UIKit

/// Full-screen food photo: camera (or a picked photo), the AI read, then the result.
struct PhotoFlow: View {
    enum Start { case camera, photo(Data) }
    let start: Start
    var onFinished: (() -> Void)? = nil

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable { case camera, noCamera, analyzing(Data), result(UUID), failed(String, Data) }
    @State private var phase: Phase
    @State private var libraryItem: PhotosPickerItem?
    @State private var started = false

    init(start: Start, onFinished: (() -> Void)? = nil) {
        self.start = start
        self.onFinished = onFinished
        // Decided up front: building the camera picker on a phone without a camera crashes.
        switch start {
        case .camera:
            var camera = UIImagePickerController.isSourceTypeAvailable(.camera)
            #if DEBUG
            if TestHooks.args.contains("-noCamera") { camera = false }
            #endif
            _phase = State(initialValue: camera ? .camera : .noCamera)
        case .photo(let data): _phase = State(initialValue: .analyzing(data))
        }
    }

    var body: some View {
        ZStack {
            CB.bg.ignoresSafeArea()
            switch phase {
            case .camera:
                CameraPicker { data in
                    if let data { analyze(data) } else { close() }
                }
                .ignoresSafeArea()
            case .noCamera:
                noCamera
            case .analyzing(let data):
                PhotoAnalyzing(data: data, onCancel: close)
            case .result(let id):
                ResultView(scanID: id, onClose: close, onScanAgain: nil)
                    .transition(.opacity)
            case .failed(let why, let data):
                failed(why, data)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: phase)
        .onAppear {
            guard !started else { return }
            started = true
            if case .photo(let data) = start { analyze(data) }
        }
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { analyze(data) }
                libraryItem = nil
            }
        }
    }

    private func close() {
        dismiss()
        onFinished?()
    }

    private func analyze(_ data: Data) {
        phase = .analyzing(data)
        Task {
            do {
                let id = try await store.analyzePhoto(data)
                Haptics.success()
                phase = .result(id)
            } catch {
                Haptics.warning()
                phase = .failed(error.localizedDescription, data)
            }
        }
    }

    private var noCamera: some View {
        VStack(spacing: 0) {
            closeBar
            Spacer()
            IconTile(symbol: "camera.fill", size: 72)
            Text("No camera here").font(CB.title(26)).foregroundStyle(CB.text).padding(.top, 24)
            Text("Pick a photo of your food or its label instead.").font(.system(size: 16)).foregroundStyle(CB.sub)
                .multilineTextAlignment(.center).padding(.top, 10)
            Spacer()
            VStack(spacing: 10) {
                PhotosPicker(selection: $libraryItem, matching: .images) {
                    Label("Choose a photo", systemImage: "photo.on.rectangle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(CB.brand))
                }
                .accessibilityIdentifier("choosePhoto")
                #if DEBUG
                SecondaryButton(title: "Use a sample photo", symbol: "testtube.2") { analyze(TestHooks.samplePhoto()) }
                    .accessibilityIdentifier("samplePhoto")
                #endif
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
    }

    private func failed(_ why: String, _ data: Data) -> some View {
        VStack(spacing: 0) {
            closeBar
            Spacer()
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 140, height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .opacity(0.8)
            }
            Text("Couldn't read that one").font(CB.title(26)).foregroundStyle(CB.text).padding(.top, 24)
            Text(why).font(.system(size: 16)).foregroundStyle(CB.sub).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            Spacer()
            VStack(spacing: 10) {
                PrimaryButton(title: "Try again", symbol: "arrow.clockwise") { analyze(data) }
                SecondaryButton(title: UIImagePickerController.isSourceTypeAvailable(.camera) ? "Take another photo" : "Close", symbol: nil) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { phase = .camera } else { close() }
                }
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
    }

    private var closeBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 44, height: 44)
            }
            .accessibilityIdentifier("closePhoto")
            Spacer()
        }
        .padding(.horizontal, -16)
    }
}

/// The photo with a light sweeping over it while the AI reads it.
struct PhotoAnalyzing: View {
    let data: Data
    let onCancel: () -> Void
    @State private var sweep = false
    @State private var line = 0
    private let lines = ["Spotting what's on the plate", "Estimating sugar and carbs", "Checking for dairy and grease", "Scoring it for your skin"]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onCancel) {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(CB.sub).frame(width: 44, height: 44)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            Spacer()
            ZStack {
                if let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    CB.surface
                }
                GeometryReader { geo in
                    LinearGradient(colors: [CB.violet.opacity(0), CB.pink.opacity(0.55), CB.violet.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 90)
                        .offset(y: sweep ? geo.size.height - 30 : -60)
                        .blendMode(.screen)
                }
            }
            .frame(width: 300, height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(CB.brandDiagonal, lineWidth: 2))

            Text(lines[line])
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(CB.text)
                .id(line)
                .transition(.opacity)
                .padding(.top, 34)
            Text("The AI is reading your photo")
                .font(.system(size: 14))
                .foregroundStyle(CB.faint)
                .padding(.top, 6)
            Spacer()
            Spacer()
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { sweep = true }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                withAnimation { line = (line + 1) % lines.count }
            }
        }
    }
}

/// The system camera, returning a JPEG.
struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (Data?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (Data?) -> Void
        init(onDone: @escaping (Data?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            onDone(image?.jpegData(compressionQuality: 0.9))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onDone(nil)
        }
    }
}
