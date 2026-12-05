import AVFoundation
import SwiftUI
import UIKit

@MainActor
final class CameraController: ObservableObject {
    @Published private(set) var permissionDenied = false
    @Published private(set) var isReady = false
    @Published private(set) var errorMessage: String?
    private let driver = CaptureDriver()
    private var startGeneration = UUID()
    var session: AVCaptureSession { driver.session }

    func start() async {
        let token = UUID()
        startGeneration = token
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
        default: granted = false
        }
        guard startGeneration == token else { return }
        permissionDenied = !granted
        guard granted else { return }
        driver.start { [weak self] error in
            Task { @MainActor in
                guard let self, self.startGeneration == token else { return }
                self.isReady = error == nil
                self.errorMessage = error
            }
        }
    }

    func stop() { startGeneration = UUID(); isReady = false; driver.stop() }

    func capture(onPhoto: @escaping (UIImage) -> Void) {
        guard isReady else { return }
        driver.capture { [weak self] data in
            Task { @MainActor in
                guard let data, let image = UIImage(data: data) else {
                    self?.errorMessage = "Photo could not be read. Reframe and try again."
                    return
                }
                onPhoto(Self.uprightImage(image))
            }
        }
    }

    static func uprightImage(_ image: UIImage) -> UIImage {
        // Redraw bakes EXIF orientation into pixels before identification and overlay.
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// All mutable capture state is confined to queue, including delegate completion.
/// Only the immutable session reference crosses to the preview layer on the main actor.
private final class CaptureDriver: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "pinktax.camera")
    private let output = AVCapturePhotoOutput()
    private var configured = false
    private var completion: (@Sendable (Data?) -> Void)?

    func start(completion: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in
            if !configured {
                session.beginConfiguration()
                session.sessionPreset = .photo
                guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: camera),
                      session.canAddInput(input), session.canAddOutput(output) else {
                    session.commitConfiguration()
                    completion("Camera unavailable. Try the sample shelf.")
                    return
                }
                session.addInput(input); session.addOutput(output)
                if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
                session.commitConfiguration()
                configured = true
            }
            if !session.isRunning { session.startRunning() }
            completion(nil)
        }
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func capture(completion: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard configured, session.isRunning, self.completion == nil else { completion(nil); return }
            self.completion = completion
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in
            let callback = completion
            completion = nil
            callback?(data)
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let connection = preview.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
    }
}
