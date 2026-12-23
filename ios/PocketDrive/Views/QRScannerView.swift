import AVFoundation
import SwiftUI

struct QRScannerView: View {
    let onScanned: (_ host: String, _ port: String, _ pin: String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                QRCameraRepresentable { raw in
                    parseAndReturn(raw)
                }
                .ignoresSafeArea()

                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.85), lineWidth: 3)
                    .frame(width: 240, height: 240)

                VStack {
                    Spacer()
                    Text("Point camera at the QR code on your Android Server screen")
                        .font(.footnote.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.65))
                        .clipShape(Capsule())
                        .padding(.bottom, 36)
                }
            }
            .navigationTitle("Scan Server QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func parseAndReturn(_ raw: String) {
        guard let comps = URLComponents(string: raw) else { return }
        if (comps.scheme == "beamvault" || comps.scheme == "pocketdrive"),
           let host = comps.queryItems?.first(where: { $0.name == "host" })?.value {
            let port = comps.queryItems?.first(where: { $0.name == "port" })?.value ?? "8080"
            let pin = comps.queryItems?.first(where: { $0.name == "pin" })?.value ?? ""
            onScanned(host, port, pin)
            dismiss()
        } else if let host = comps.host {
            let port = comps.port.map(String.init) ?? "8080"
            onScanned(host, port, "")
            dismiss()
        }
    }
}

private struct QRCameraRepresentable: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        let session = AVCaptureSession()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return vc
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = UIScreen.main.bounds
        preview.videoGravity = .resizeAspectFill
        vc.view.layer.addSublayer(preview)
        context.coordinator.session = session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let onFound: (String) -> Void
        var session: AVCaptureSession?
        private var didEmit = false

        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !didEmit,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let val = obj.stringValue else { return }
            didEmit = true
            session?.stopRunning()
            onFound(val)
        }
    }
}
