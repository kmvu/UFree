//
//  QRScannerView.swift
//  UFree
//
//  Created by Cline on 27/04/26.
//

import SwiftUI
import AVFoundation

struct QRScannerView: UIViewControllerRepresentable {
    @Binding var scannedCode: String?
    @Environment(\.dismiss) var dismiss

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, ScannerDelegate {
        var parent: QRScannerView

        init(_ parent: QRScannerView) {
            self.parent = parent
        }

        func didFindCode(_ code: String) {
            parent.scannedCode = code
            parent.dismiss()
        }

        func didFailWithError(_ error: Error) {
            #if DEBUG
            UFreeLog.debug("Scanner error: \(error.localizedDescription)")
            #endif
        }
    }
}

protocol ScannerDelegate: AnyObject {
    func didFindCode(_ code: String)
    func didFailWithError(_ error: Error)
}

class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var captureSession: AVCaptureSession!
    var previewLayer: AVCaptureVideoPreviewLayer!
    weak var delegate: ScannerDelegate?

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black
        captureSession = AVCaptureSession()

        guard let videoCaptureDevice = AVCaptureDevice.default(for: .video) else { return }
        let videoInput: AVCaptureDeviceInput

        do {
            videoInput = try AVCaptureDeviceInput(device: videoCaptureDevice)
        } catch {
            delegate?.didFailWithError(error)
            return
        }

        if captureSession.canAddInput(videoInput) {
            captureSession.addInput(videoInput)
        } else {
            return
        }

        let metadataOutput = AVCaptureMetadataOutput()

        if captureSession.canAddOutput(metadataOutput) {
            captureSession.addOutput(metadataOutput)

            metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            metadataOutput.metadataObjectTypes = [.qr]
        } else {
            return
        }

        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.frame = view.layer.bounds
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)

        // Corner reticle. A scan line moves unless Reduce Motion is on.
        let overlay = QRReticleView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        
        let standardPadding: CGFloat = 12
        let qrImageSize: CGFloat = 160
        let boxSize = qrImageSize + (standardPadding * 2) // 184pt
        
        NSLayoutConstraint.activate([
            overlay.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            overlay.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            overlay.widthAnchor.constraint(equalToConstant: boxSize),
            overlay.heightAnchor.constraint(equalToConstant: boxSize)
        ])

        DispatchQueue.global(qos: .background).async { [weak self] in
            self?.captureSession.startRunning()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        captureSession.stopRunning()

        if let metadataObject = metadataObjects.first {
            guard let readableObject = metadataObject as? AVMetadataMachineReadableCodeObject else { return }
            guard let stringValue = readableObject.stringValue else { return }
            AudioServicesPlaySystemSound(SystemSoundID(kSystemSoundID_Vibrate))
            showConfirmation(stringValue)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
    }

    override var prefersStatusBarHidden: Bool {
        return true
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        // Compact phones keep a portrait capture UX; regular-width (iPad / landscape) can rotate.
        if traitCollection.horizontalSizeClass == .compact {
            return .portrait
        }
        return .allButUpsideDown
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.layer.bounds
    }

    private func showConfirmation(_ code: String) {
        let card = UILabel()
        card.text = "Code found"
        card.textAlignment = .center
        card.textColor = .white
        card.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        card.layer.cornerRadius = 16
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 180),
            card.heightAnchor.constraint(equalToConstant: 56)
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.delegate?.didFindCode(code)
        }
    }
}

/// Four corner marks and an optional scanning line.
final class QRReticleView: UIView {
    private let line = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        line.backgroundColor = .systemGreen
        addSubview(line)
        if !UIAccessibility.isReduceMotionEnabled {
            animateLine()
        }
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(UIColor.systemGreen.cgColor)
        context.setLineWidth(4)
        let length: CGFloat = 28
        let corners = [
            (rect.minX, rect.minY, 1 as CGFloat, 1 as CGFloat),
            (rect.maxX, rect.minY, -1, 1),
            (rect.minX, rect.maxY, 1, -1),
            (rect.maxX, rect.maxY, -1, -1)
        ]
        for (x, y, dx, dy) in corners {
            context.move(to: CGPoint(x: x, y: y + dy * length))
            context.addLine(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + dx * length, y: y))
        }
        context.strokePath()
    }

    private func animateLine() {
        line.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 2)
        UIView.animate(withDuration: 1.4, delay: 0, options: [.repeat, .autoreverse]) {
            self.line.frame.origin.y = max(8, self.bounds.height - 10)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if line.frame.width == 0 {
            line.frame = CGRect(x: 8, y: 8, width: bounds.width - 16, height: 2)
        }
        setNeedsDisplay()
    }
}
