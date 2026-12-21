import AVFoundation
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct BarcodeScannerSheet: View {
    let dayKey: DayKey
    let defaultMeal: MealType
    let deviceID: String

    @Environment(\.dismiss) private var dismiss

    @State private var barcodeText = ""
    @State private var isLookingUp = false
    @State private var foundProduct: OFFProduct?
    @State private var lookupError: String?
    @State private var showCamera = false
    @State private var cameraMessage: String?
    @State private var cameraDenied = false
    @State private var loggingTarget: FoodLogTarget?
    @State private var showCustomEditor = false
    @State private var pendingCustomFood: CustomFood?
    @State private var shouldDismissAfterLog = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Camera Scanner") {
                    if showCamera {
                        #if targetEnvironment(simulator)
                        simulatorCameraNotice
                        #else
                        BarcodeCameraPreview { scannedCode in
                            showCamera = false
                            barcodeText = scannedCode
                            Task { await lookupBarcode() }
                        }
                        .frame(height: 220)
                        .clipShape(.rect(cornerRadius: HabitoRadius.md))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        #endif
                    }

                    Button {
                        requestCameraAndScan()
                    } label: {
                        Label(showCamera ? "Stop Camera" : "Scan Barcode with Camera", systemImage: showCamera ? "stop.circle" : "camera.viewfinder")
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                    }
                    .accessibilityIdentifier("diet.barcode.scanButton")

                    if let cameraMessage {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            Text(cameraMessage)
                                .font(.caption)
                                .foregroundStyle(Color(.habitoTextSecondary))
                                .accessibilityIdentifier("diet.barcode.cameraMessage")
                            #if canImport(UIKit)
                            if cameraDenied, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                Link("Open Settings", destination: settingsURL)
                                    .font(.subheadline.weight(.medium))
                                    .frame(minHeight: HabitoMetrics.minTapTarget)
                                    .accessibilityIdentifier("diet.barcode.openSettings")
                            }
                            #endif
                        }
                    }
                }

                Section {
                    HStack(spacing: HabitoSpacing.sm) {
                        TextField("Enter 8–14 digit barcode", text: $barcodeText)
                            .keyboardType(.numberPad)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("diet.barcode.input")
                        Button("Lookup") {
                            Task { await lookupBarcode() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isLookingUp || barcodeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .accessibilityIdentifier("diet.barcode.lookupButton")
                    }

                    if isLookingUp {
                        HStack(spacing: HabitoSpacing.sm) {
                            ProgressView()
                            Text("Looking up product…")
                                .font(.subheadline)
                                .foregroundStyle(Color(.habitoTextSecondary))
                        }
                    }
                } header: {
                    Text("Manual Barcode Entry")
                } footer: {
                    Text("Powered by Open Food Facts (ODbL). Cached locally for 30 days.")
                }

                if let product = foundProduct {
                    Section("Product Found") {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(product.name)
                                    .font(.headline)
                                    .foregroundStyle(Color(.habitoTextPrimary))
                                Spacer()
                                HabitoBadge(text: "OFF", tint: HabitColor.indigo.color)
                            }
                            if let brand = product.brand, !brand.isEmpty {
                                Text(brand)
                                    .font(.subheadline)
                                    .foregroundStyle(Color(.habitoTextSecondary))
                            }
                            Text("\(DietFormatting.formatKcal(product.kcalPer100g)) kcal / 100g • P \(DietFormatting.formatMacro(product.proteinPer100g))g • C \(DietFormatting.formatMacro(product.carbsPer100g))g • F \(DietFormatting.formatMacro(product.fatPer100g))g")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color(.habitoTextSecondary))
                            Text(product.attribution)
                                .font(.caption2)
                                .foregroundStyle(Color(.habitoTextSecondary))

                            Button {
                                loggingTarget = .off(product)
                            } label: {
                                Text("Log Food")
                                    .frame(maxWidth: .infinity, minHeight: HabitoMetrics.minTapTarget)
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, HabitoSpacing.xs)
                            .accessibilityIdentifier("diet.barcode.logProduct")
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                    }
                }

                if let lookupError {
                    Section {
                        VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                            Text(lookupError)
                                .font(.subheadline)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("diet.barcode.error")

                            Button("Add Custom Food") {
                                showCustomEditor = true
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: HabitoMetrics.minTapTarget)
                            .accessibilityIdentifier("diet.barcode.addCustomFallback")
                        }
                        .padding(.vertical, HabitoSpacing.xs)
                    }
                }
            }
            .navigationTitle("Barcode Lookup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.barcode.close")
                }
            }
            .sheet(
                item: $loggingTarget,
                onDismiss: {
                    if shouldDismissAfterLog {
                        shouldDismissAfterLog = false
                        dismiss()
                    }
                }
            ) { target in
                FoodLogSheet(
                    target: target,
                    dayKey: dayKey,
                    defaultMeal: defaultMeal,
                    deviceID: deviceID,
                    onSaved: {
                        shouldDismissAfterLog = true
                    }
                )
            }
            .sheet(
                isPresented: $showCustomEditor,
                onDismiss: {
                    if let saved = pendingCustomFood {
                        pendingCustomFood = nil
                        loggingTarget = .custom(saved)
                    }
                }
            ) {
                CustomFoodEditorSheet(
                    deviceID: deviceID,
                    existingFood: nil,
                    onSaved: { saved in
                        pendingCustomFood = saved
                    }
                )
            }
        }
        .accessibilityIdentifier("diet.barcode.sheet")
    }

    private var simulatorCameraNotice: some View {
        Text("Camera scanning is unavailable on the iOS Simulator. Enter a barcode manually below.")
            .font(.subheadline)
            .foregroundStyle(Color(.habitoTextSecondary))
            .padding(.vertical, HabitoSpacing.sm)
    }

    private func requestCameraAndScan() {
        if showCamera {
            showCamera = false
            return
        }

        #if targetEnvironment(simulator)
        cameraDenied = false
        cameraMessage = "Camera scanning is unavailable on the iOS Simulator. Enter a barcode manually below."
        showCamera = false
        #else
        cameraMessage = nil
        cameraDenied = false

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCamera = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if granted {
                        showCamera = true
                        cameraMessage = nil
                        cameraDenied = false
                    } else {
                        cameraDenied = true
                        cameraMessage = "Camera access is denied. Enable it in Settings to scan barcodes, or enter the barcode manually below."
                    }
                }
            }
        case .denied, .restricted:
            cameraDenied = true
            cameraMessage = "Camera access is turned off. Enable it in Settings → Privacy → Camera to scan barcodes, or enter the barcode manually below."
        @unknown default:
            cameraDenied = true
            cameraMessage = "Camera access is unavailable. Enter the barcode manually below."
        }
        #endif
    }

    private func lookupBarcode() async {
        let trimmed = barcodeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isLookingUp = true
        foundProduct = nil
        lookupError = nil
        defer { isLookingUp = false }

        do {
            foundProduct = try await DietServices.offClient.lookupBarcode(trimmed)
        } catch let error as LocalizedError {
            lookupError = error.errorDescription ?? OFFError.networkUnavailable.errorDescription
        } catch {
            lookupError = OFFError.networkUnavailable.errorDescription
        }
    }
}

#if !targetEnvironment(simulator) && canImport(UIKit)
nonisolated private final class BarcodeCaptureController: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.habito.barcode.capture")
    private let session = AVCaptureSession()
    private let onCodeScanned: @MainActor @Sendable (String) -> Void
    private var isConfigured = false
    private var didEmit = false

    init(onCodeScanned: @escaping @MainActor @Sendable (String) -> Void) {
        self.onCodeScanned = onCodeScanned
        super.init()
    }

    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        return previewLayer
    }

    func start() {
        queue.async { [self] in
            if !isConfigured {
                isConfigured = true
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input)
                else {
                    return
                }
                session.addInput(input)

                let output = AVCaptureMetadataOutput()
                if session.canAddOutput(output) {
                    session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: queue)
                    output.metadataObjectTypes = [.ean13, .ean8, .upce, .code128]
                }
            }
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didEmit,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = object.stringValue,
              !code.isEmpty
        else {
            return
        }
        didEmit = true
        session.stopRunning()
        let callback = onCodeScanned
        Task { @MainActor in
            callback(code)
        }
    }
}

private struct BarcodeCameraPreview: UIViewRepresentable {
    let onCodeScanned: @MainActor @Sendable (String) -> Void

    func makeCoordinator() -> BarcodeCaptureController {
        BarcodeCaptureController(onCodeScanned: onCodeScanned)
    }

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        let previewLayer = context.coordinator.makePreviewLayer()
        view.previewLayer = previewLayer
        view.layer.addSublayer(previewLayer)
        context.coordinator.start()
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {}

    static func dismantleUIView(_ uiView: CameraPreviewUIView, coordinator: BarcodeCaptureController) {
        coordinator.stop()
    }

    final class CameraPreviewUIView: UIView {
        var previewLayer: AVCaptureVideoPreviewLayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            previewLayer?.frame = bounds
        }
    }
}
#endif
