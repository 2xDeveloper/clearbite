import AVFoundation
import SwiftUI
import UIKit

/// The camera session for barcodes and QR codes. Lives off the main thread; reports codes on the main thread.
final class CameraEngine: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "clearbite.camera")
    private var device: AVCaptureDevice?
    private var configured = false
    private var lastCode = ""
    private var lastTime = Date.distantPast
    var onCode: ((String) -> Void)?

    static var hasCamera: Bool { AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil }

    func start() {
        queue.async { [self] in
            if !configured { configure() }
            if configured, !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func torch(_ on: Bool) {
        queue.async { [self] in
            guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }
    }

    private func configure() {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }
        device = camera
        session.beginConfiguration()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            let wanted: [AVMetadataObject.ObjectType] = [.ean13, .ean8, .upce, .code128, .code39, .itf14, .qr, .dataMatrix]
            output.metadataObjectTypes = wanted.filter { output.availableMetadataObjectTypes.contains($0) }
        }
        session.commitConfiguration()
        if (try? camera.lockForConfiguration()) != nil {
            if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .near }
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            camera.unlockForConfiguration()
        }
        configured = true
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let code = metadataObjects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first else { return }
        // The same code keeps arriving every frame. Pass it on once.
        if code == lastCode, Date().timeIntervalSince(lastTime) < 3 { return }
        lastCode = code
        lastTime = Date()
        onCode?(code)
    }
}

/// The live camera picture.
struct CameraPreview: UIViewRepresentable {
    let engine: CameraEngine

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = engine.session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

/// The dark frame with a clear window, gradient corners and a moving scan line.
struct Viewfinder: View {
    var width: CGFloat = 290
    var height: CGFloat = 190
    @State private var sweep = false

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(x: (geo.size.width - width) / 2, y: geo.size.height * 0.36 - height / 2, width: width, height: height)
            ZStack {
                Color.black.opacity(0.55)
                    .mask(
                        ZStack {
                            Rectangle()
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    )
                Corners()
                    .stroke(CB.brandDiagonal, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                Capsule()
                    .fill(LinearGradient(colors: [CB.pink.opacity(0), CB.pink, CB.pink.opacity(0)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: rect.width - 40, height: 2.5)
                    .shadow(color: CB.pink.opacity(0.8), radius: 6)
                    .position(x: rect.midX, y: sweep ? rect.maxY - 22 : rect.minY + 22)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { sweep = true }
        }
    }

    struct Corners: Shape {
        func path(in r: CGRect) -> Path {
            let l: CGFloat = 34, c: CGFloat = 26
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY + l))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
            p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
            p.move(to: CGPoint(x: r.maxX - l, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
            p.move(to: CGPoint(x: r.maxX, y: r.maxY - l))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
            p.addQuadCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
            p.move(to: CGPoint(x: r.minX + l, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
            return p
        }
    }
}

enum CameraAccess {
    static func check() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}
