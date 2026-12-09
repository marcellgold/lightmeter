import AVFoundation
import SwiftUI

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    /// Tapped point in this view's coordinates.
    var onTap: ((CGPoint) -> Void)?
    /// Pinch scale since the gesture began, and the gesture state.
    var onPinch: ((CGFloat, UIGestureRecognizer.State) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        onTap?(gesture.location(in: self))
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        onPinch?(gesture.scale, gesture.state)
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// .resizeAspectFill fills the view; .resizeAspect shows the whole image.
    var gravity: AVLayerVideoGravity = .resizeAspectFill
    /// Fixed rotation for the preview (0 = landscape, home indicator on the right), or nil for
    /// the system default (portrait).
    var rotationAngle: CGFloat? = nil
    var onLayer: (AVCaptureVideoPreviewLayer) -> Void = { _ in }
    var onTap: (CGPoint) -> Void = { _ in }
    var onPinch: ((CGFloat, UIGestureRecognizer.State) -> Void)? = nil

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = gravity
        view.onTap = onTap
        view.onPinch = onPinch
        onLayer(view.previewLayer)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.onTap = onTap
        view.onPinch = onPinch
        view.previewLayer.videoGravity = gravity
        if let angle = rotationAngle, let connection = view.previewLayer.connection,
           connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
    }
}
