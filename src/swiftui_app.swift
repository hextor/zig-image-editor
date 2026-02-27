import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ZigImageOps

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = notification
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        _ = sender
        if !flag {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}

final class ImagePickerModel: ObservableObject {
    @Published var selectedImage: NSImage?
    @Published var selectedImageUrl: URL?
    @Published var originalImage: NSImage?
    @Published var originalImageUrl: URL?
    @Published var adjustmentBaseImageUrl: URL?
    @Published var showImporter = false
    @Published var errorMessage: String?

    @Published var redGain: Double = 1.0
    @Published var greenGain: Double = 1.0
    @Published var blueGain: Double = 1.0
    @Published var opacity: Double = 1.0

    private func decodeError(_ bytes: [UInt8]) -> String {
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        return String(decoding: bytes[..<end], as: UTF8.self)
    }

    private func resetAdjustments() {
        redGain = 1.0
        greenGain = 1.0
        blueGain = 1.0
        opacity = 1.0
    }

    private func bwOutputUrl() -> URL {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return tempDir.appendingPathComponent("zig_image_editor_bw.png")
    }

    private func adjustedOutputUrl() -> URL {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return tempDir.appendingPathComponent("zig_image_editor_adjusted.png")
    }

    func handleSelection(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else {
                return
            }

            guard url.pathExtension.lowercased() == "png" else {
                errorMessage = "Please choose a .png file."
                return
            }

            guard let image = NSImage(contentsOf: url) else {
                errorMessage = "Unable to load this PNG file."
                return
            }

            selectedImage = image
            selectedImageUrl = url
            originalImage = image
            originalImageUrl = url
            adjustmentBaseImageUrl = url
            resetAdjustments()
            errorMessage = nil
        } catch {
            errorMessage = "Failed to open file: \(error.localizedDescription)"
        }
    }

    func convertToBlackAndWhiteWithZig() {
        guard let inputUrl = selectedImageUrl else {
            errorMessage = "Upload a PNG first."
            return
        }

        let outputUrl = bwOutputUrl()
        var errBuf = Array<UInt8>(repeating: 0, count: 1024)
        let errBufLen = errBuf.count
        let rc: Int32 = inputUrl.path.withCString { inputCStr in
            outputUrl.path.withCString { outputCStr in
                errBuf.withUnsafeMutableBufferPointer { errPtr in
                    zig_convert_bw(inputCStr, outputCStr, errPtr.baseAddress, errBufLen)
                }
            }
        }

        guard rc == 0 else {
            let details = decodeError(errBuf)
            errorMessage = details.isEmpty ? "Black & white conversion failed." : "Black & white conversion failed: \(details)"
            return
        }

        guard let convertedImage = NSImage(contentsOf: outputUrl) else {
            errorMessage = "Converted PNG could not be loaded."
            return
        }

        selectedImage = convertedImage
        selectedImageUrl = outputUrl
        adjustmentBaseImageUrl = outputUrl
        resetAdjustments()
        errorMessage = nil
    }

    func applyAdjustmentsWithZig() {
        guard let inputUrl = adjustmentBaseImageUrl else { return }

        if redGain == 1.0 && greenGain == 1.0 && blueGain == 1.0 && opacity == 1.0 {
            guard let image = NSImage(contentsOf: inputUrl) else {
                errorMessage = "Unable to load base image."
                return
            }
            selectedImage = image
            selectedImageUrl = inputUrl
            errorMessage = nil
            return
        }

        let outputUrl = adjustedOutputUrl()
        var errBuf = Array<UInt8>(repeating: 0, count: 1024)
        let errBufLen = errBuf.count
        let rc: Int32 = inputUrl.path.withCString { inputCStr in
            outputUrl.path.withCString { outputCStr in
                errBuf.withUnsafeMutableBufferPointer { errPtr in
                    zig_adjust_rgba(
                        inputCStr,
                        outputCStr,
                        Float(redGain),
                        Float(greenGain),
                        Float(blueGain),
                        Float(opacity),
                        errPtr.baseAddress,
                        errBufLen
                    )
                }
            }
        }

        guard rc == 0 else {
            let details = decodeError(errBuf)
            errorMessage = details.isEmpty ? "Adjustments failed." : "Adjustments failed: \(details)"
            return
        }

        guard let adjustedImage = NSImage(contentsOf: outputUrl) else {
            errorMessage = "Adjusted image could not be loaded."
            return
        }

        selectedImage = adjustedImage
        selectedImageUrl = outputUrl
        errorMessage = nil
    }

    func revertToOriginal() {
        guard let originalImage, let originalImageUrl else {
            errorMessage = "No original image to revert to."
            return
        }

        selectedImage = originalImage
        selectedImageUrl = originalImageUrl
        adjustmentBaseImageUrl = originalImageUrl
        resetAdjustments()
        errorMessage = nil
    }

    func saveCurrentImageAs() {
        guard let selectedImage else {
            errorMessage = "No image to save."
            return
        }

        guard let tiff = selectedImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            errorMessage = "Failed to encode image as PNG."
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "image.png"

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        do {
            try pngData.write(to: url, options: .atomic)
            errorMessage = nil
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
    }
}

struct ContentView: View {
    @StateObject private var model = ImagePickerModel()

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Zig PNG Viewer")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Upload PNG") {
                    model.showImporter = true
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(alignment: .top, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
                        )

                    if let image = model.selectedImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(12)
                    } else {
                        Text("Choose a .png file to display it here.")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 520)
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 12) {
                    GroupBox("RGB") {
                        VStack(spacing: 10) {
                            sliderRow("Red", value: $model.redGain, range: 0...2)
                            sliderRow("Green", value: $model.greenGain, range: 0...2)
                            sliderRow("Blue", value: $model.blueGain, range: 0...2)
                        }
                        .padding(.top, 4)
                    }

                    GroupBox("Opacity") {
                        VStack(spacing: 10) {
                            sliderRow("Alpha", value: $model.opacity, range: 0...1)
                        }
                        .padding(.top, 4)
                    }

                    Spacer()
                }
                .frame(width: 280)
            }

            HStack {
                Button("Black & White") {
                    model.convertToBlackAndWhiteWithZig()
                }
                .buttonStyle(.bordered)
                .disabled(model.selectedImage == nil)

                Button("Revert") {
                    model.revertToOriginal()
                }
                .buttonStyle(.bordered)
                .disabled(model.originalImage == nil)

                Button("Save As...") {
                    model.saveCurrentImageAs()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selectedImage == nil)

                Spacer()
            }

            if let error = model.errorMessage {
                Text(error)
                    .foregroundStyle(.red)
            }
        }
        .padding(20)
        .frame(minWidth: 1080, minHeight: 700)
        .fileImporter(
            isPresented: $model.showImporter,
            allowedContentTypes: [.png],
            allowsMultipleSelection: false,
            onCompletion: model.handleSelection
        )
        .onChange(of: model.redGain) { model.applyAdjustmentsWithZig() }
        .onChange(of: model.greenGain) { model.applyAdjustmentsWithZig() }
        .onChange(of: model.blueGain) { model.applyAdjustmentsWithZig() }
        .onChange(of: model.opacity) { model.applyAdjustmentsWithZig() }
    }
}

@main
struct ZigImageEditorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Zig PNG Viewer") {
            ContentView()
                .onAppear {
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .windowResizability(.contentSize)
    }
}
