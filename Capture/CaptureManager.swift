import AppKit
import AudioToolbox
import AVFoundation
import Combine
import Defaults
import Foundation
import UniformTypeIdentifiers
import Vision

extension Defaults.Keys {
    static let captureDisplayTarget = Key<String>("captureDisplayTarget", default: "auto")
}

@MainActor
final class CaptureManager: NSObject, ObservableObject {
    static let shared = CaptureManager()

    @Published private(set) var items: [CaptureItem] = []
    @Published private(set) var isRecording = false
    @Published private(set) var recordingElapsed: TimeInterval = 0
    @Published private(set) var isAudioRecording = false
    @Published private(set) var audioElapsed: TimeInterval = 0
    @Published private(set) var hasScreenPermission = CGPreflightScreenCaptureAccess()
    @Published private(set) var isCapturing = false
    @Published var lastError: String?

    private let fileManager = FileManager.default
    private var regionWindow: RegionSelectionWindow?
    private var recordingSession: (any CaptureRecordingSession)?
    private var recordingStart: Date?
    private var recordingTimer: Timer?
    private var recordingPixelSize = CGSize.zero
    private var recordingOutputURL: URL?
    private var audioRecorder: AVAudioRecorder?
    private var audioTimer: Timer?
    private var audioStart: Date?
    private var audioOutputURL: URL?
    private var activationObserver: NSObjectProtocol?

    private override init() {
        super.init()
        createDirectories()
        loadHistory()
        Task { await backfillThumbnails() }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermission()
            }
        }
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    // MARK: - Directories

    private var screenshotsDirectory: URL {
        fileManager.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchMate", isDirectory: true)
    }

    private var recordingsDirectory: URL {
        fileManager.urls(for: .moviesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchMate", isDirectory: true)
    }

    private var supportDirectory: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchMate", isDirectory: true)
    }

    private var historyURL: URL {
        supportDirectory.appendingPathComponent("captures.json")
    }

    private var thumbnailsDirectory: URL {
        supportDirectory.appendingPathComponent("Thumbnails", isDirectory: true)
    }

    private func createDirectories() {
        for url in [screenshotsDirectory, recordingsDirectory, supportDirectory, thumbnailsDirectory] {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    // MARK: - Permission

    func refreshPermission() {
        hasScreenPermission = CGPreflightScreenCaptureAccess()
    }

    func requestPermission() {
        if CGPreflightScreenCaptureAccess() {
            hasScreenPermission = true
            return
        }
        hasScreenPermission = CGRequestScreenCaptureAccess()
        if !hasScreenPermission {
            openScreenRecordingSettings()
        }
    }

    func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    @discardableResult
    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            hasScreenPermission = true
            return true
        }
        hasScreenPermission = CGRequestScreenCaptureAccess()
        if !hasScreenPermission {
            lastError = "需要屏幕录制权限，请在系统设置中允许 NotchMate"
        }
        return hasScreenPermission
    }

    // MARK: - Screenshots

    func captureFullScreen() {
        captureFullScreen(on: targetScreen)
    }

    func captureFullScreen(on screen: NSScreen) {
        guard ensurePermission(), !isCapturing else { return }
        isCapturing = true

        Task {
            defer { isCapturing = false }
            do {
                let frame = try await ScreenCaptureService.captureDisplay(screen)
                await finishScreenshot(frame.image, namePrefix: "Screenshot")
            } catch {
                present(error)
            }
        }
    }

    func captureRegion() {
        captureRegion(on: targetScreen)
    }

    func captureRegion(on screen: NSScreen) {
        guard ensurePermission(), !isCapturing else { return }
        isCapturing = true

        Task {
            do {
                let frame = try await ScreenCaptureService.captureDisplay(screen)
                isCapturing = false
                presentRegionSelection(frame: frame)
            } catch {
                isCapturing = false
                present(error)
            }
        }
    }

    func captureFrontmostWindow() {
        guard ensurePermission(), !isCapturing else { return }
        isCapturing = true

        Task {
            defer { isCapturing = false }
            do {
                let image = try await ScreenCaptureService.captureFrontmostWindow()
                await finishScreenshot(image, namePrefix: "Window")
            } catch {
                present(error)
            }
        }
    }

    private func presentRegionSelection(frame: CapturedFrame) {
        let window = RegionSelectionWindow(
            screen: frame.screen,
            image: frame.image
        ) { [weak self] selection in
            guard let self else { return }
            self.closeRegionWindow()
            let scale = frame.scale
            let pixelRect = CGRect(
                x: selection.minX * scale,
                y: selection.minY * scale,
                width: selection.width * scale,
                height: selection.height * scale
            ).integral
            guard let image = frame.image.cropping(to: pixelRect) else {
                self.lastError = "区域裁剪失败"
                return
            }
            Task {
                await self.finishScreenshot(image, namePrefix: "Region")
            }
        } onCancel: { [weak self] in
            self?.closeRegionWindow()
        }

        regionWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeRegionWindow() {
        regionWindow?.orderOut(nil)
        regionWindow?.close()
        regionWindow = nil
    }

    private func finishScreenshot(_ image: CGImage, namePrefix: String) async {
        do {
            let url = uniqueURL(in: screenshotsDirectory, prefix: namePrefix, ext: "png")
            try writePNG(image, to: url)

            let item = CaptureItem(
                id: UUID(),
                url: url,
                kind: .screenshot,
                createdAt: Date(),
                pixelWidth: image.width,
                pixelHeight: image.height,
                duration: nil,
                ocrText: nil
            )
            items.insert(item, at: 0)
            saveHistory()

            let pasteboardImage = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([pasteboardImage])
            NSSound(named: NSSound.Name("Glass"))?.play()
            lastError = nil

            if let text = await CaptureOCR.recognizeText(in: image),
               let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].ocrText = text
                saveHistory()
            }
        } catch {
            present(error)
        }
    }

    // MARK: - Recording

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        startRecording(on: targetScreen)
    }

    func startRecording(on screen: NSScreen) {
        beginRecording(screen: screen, region: nil)
    }

    func startRegionRecording() {
        guard #available(macOS 15.0, *) else {
            lastError = "录屏需要 macOS 15 或更高版本"
            return
        }
        guard ensurePermission(), !isRecording, !isAudioRecording, !isCapturing else {
            if isAudioRecording { lastError = "请先停止录音" }
            return
        }
        isCapturing = true
        let screen = targetScreen
        Task {
            do {
                let frame = try await ScreenCaptureService.captureDisplay(screen)
                isCapturing = false
                presentRegionRecordingSelection(frame: frame)
            } catch {
                isCapturing = false
                present(error)
            }
        }
    }

    private func presentRegionRecordingSelection(frame: CapturedFrame) {
        let window = RegionSelectionWindow(
            screen: frame.screen,
            image: frame.image
        ) { [weak self] selection in
            guard let self else { return }
            self.closeRegionWindow()
            self.beginRecording(screen: frame.screen, region: selection)
        } onCancel: { [weak self] in
            self?.closeRegionWindow()
        }

        regionWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func beginRecording(screen: NSScreen, region: CGRect?) {
        guard #available(macOS 15.0, *) else {
            lastError = "录屏需要 macOS 15 或更高版本"
            return
        }
        guard ensurePermission(), !isRecording, !isAudioRecording, !isCapturing else {
            if isAudioRecording { lastError = "请先停止录音" }
            return
        }

        let scale = screen.backingScaleFactor
        let rect = region ?? CGRect(origin: .zero, size: screen.frame.size)
        recordingPixelSize = CGSize(
            width: rect.width * scale,
            height: rect.height * scale
        )
        let url = uniqueURL(in: recordingsDirectory, prefix: "Recording", ext: "mp4")
        recordingOutputURL = url
        isCapturing = true

        let manager = self
        Task {
            do {
                let session = try await ScreenCaptureService.startRecording(
                    screen: screen,
                    region: region,
                    outputURL: url,
                    onFinish: { url in
                        Task { @MainActor in
                            manager.finishRecording(url: url)
                        }
                    },
                    onError: { error in
                        Task { @MainActor in
                            manager.failRecording(error)
                        }
                    }
                )
                recordingSession = session
                recordingStart = Date()
                recordingElapsed = 0
                isRecording = true
                isCapturing = false
                startRecordingTimer()
                lastError = nil
            } catch {
                isCapturing = false
                present(error)
            }
        }
    }

    func stopRecording() {
        guard let session = recordingSession else { return }
        isRecording = false
        stopRecordingTimer()

        Task {
            await session.stop()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run {
                guard self.recordingSession != nil, let url = self.recordingOutputURL else { return }
                self.finishRecording(url: url)
            }
        }
    }

    private func finishRecording(url: URL) {
        guard recordingSession != nil else { return }
        recordingSession = nil
        isRecording = false
        stopRecordingTimer()

        guard fileManager.fileExists(atPath: url.path),
              let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else {
            lastError = "录屏文件写入失败"
            return
        }

        let item = CaptureItem(
            id: UUID(),
            url: url,
            kind: .recording,
            createdAt: Date(),
            pixelWidth: Int(recordingPixelSize.width),
            pixelHeight: Int(recordingPixelSize.height),
            duration: recordingElapsed,
            ocrText: nil
        )
        items.insert(item, at: 0)
        saveHistory()
        lastError = nil

        let itemID = item.id
        Task {
            guard let thumbnail = await makeVideoThumbnail(url: url, id: itemID) else { return }
            if let index = items.firstIndex(where: { $0.id == itemID }) {
                items[index].thumbnailURL = thumbnail
                saveHistory()
            }
        }
    }

    private func backfillThumbnails() async {
        let pending = items.filter { $0.kind == .recording && $0.thumbnailURL == nil }
        for item in pending {
            guard fileManager.fileExists(atPath: item.url.path) else { continue }
            guard let thumbnail = await makeVideoThumbnail(url: item.url, id: item.id) else { continue }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].thumbnailURL = thumbnail
                saveHistory()
            }
        }
    }

    private func makeVideoThumbnail(url: URL, id: UUID) async -> URL? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 220)

        do {
            let result = try await generator.image(
                at: CMTime(seconds: 0.1, preferredTimescale: 600)
            )
            let destination = thumbnailsDirectory
                .appendingPathComponent("\(id.uuidString).png")
            try writePNG(result.image, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    private func failRecording(_ error: Error) {
        recordingSession = nil
        isRecording = false
        stopRecordingTimer()
        present(error)
    }

    private func startRecordingTimer() {
        stopRecordingTimer()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.recordingStart else { return }
                self.recordingElapsed = Date().timeIntervalSince(start)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        recordingTimer = timer
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    var formattedElapsed: String {
        let total = Int(recordingElapsed)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - Audio recording

    func toggleAudioRecording() {
        if isAudioRecording {
            stopAudioRecording()
        } else {
            startAudioRecording()
        }
    }

    func startAudioRecording() {
        guard !isAudioRecording, !isRecording else {
            if isRecording { lastError = "请先停止录屏" }
            return
        }

        Task {
            guard await ensureMicrophonePermission() else { return }

            let url = uniqueURL(in: recordingsDirectory, prefix: "Audio", ext: "m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]

            do {
                let recorder = try AVAudioRecorder(url: url, settings: settings)
                recorder.prepareToRecord()
                guard recorder.record() else {
                    throw AudioCaptureError.startFailed
                }
                audioRecorder = recorder
                audioOutputURL = url
                audioStart = Date()
                audioElapsed = 0
                isAudioRecording = true
                startAudioTimer()
                lastError = nil
            } catch {
                present(error)
            }
        }
    }

    func stopAudioRecording() {
        guard let recorder = audioRecorder else { return }
        let duration = max(audioElapsed, recorder.currentTime)
        recorder.stop()
        audioRecorder = nil
        isAudioRecording = false
        stopAudioTimer()

        guard let url = audioOutputURL else { return }
        audioOutputURL = nil
        guard fileManager.fileExists(atPath: url.path),
              let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else {
            lastError = "录音文件写入失败"
            return
        }

        let item = CaptureItem(
            id: UUID(),
            url: url,
            kind: .audio,
            createdAt: Date(),
            pixelWidth: 0,
            pixelHeight: 0,
            duration: duration,
            ocrText: nil
        )
        items.insert(item, at: 0)
        saveHistory()
        lastError = nil
    }

    private func ensureMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
            if !granted {
                lastError = "需要麦克风权限"
                openMicrophoneSettings()
            }
            return granted
        default:
            lastError = "需要麦克风权限"
            openMicrophoneSettings()
            return false
        }
    }

    func openMicrophoneSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func startAudioTimer() {
        stopAudioTimer()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.audioStart else { return }
                self.audioElapsed = Date().timeIntervalSince(start)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        audioTimer = timer
    }

    private func stopAudioTimer() {
        audioTimer?.invalidate()
        audioTimer = nil
    }

    var formattedAudioElapsed: String {
        let total = Int(audioElapsed)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - History

    func delete(_ item: CaptureItem) {
        if let thumbnailURL = item.thumbnailURL {
            try? fileManager.removeItem(at: thumbnailURL)
        }
        try? fileManager.removeItem(at: item.url)
        items.removeAll { $0.id == item.id }
        saveHistory()
    }

    func reveal(_ item: CaptureItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func open(_ item: CaptureItem) {
        NSWorkspace.shared.open(item.url)
    }

    func copy(_ item: CaptureItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if item.kind == .screenshot, let image = NSImage(contentsOf: item.url) {
            pasteboard.writeObjects([image])
        } else {
            pasteboard.writeObjects([item.url as NSURL])
        }
    }

    func copyText(_ item: CaptureItem) {
        guard let text = item.ocrText, !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    var recordingCount: Int {
        items.filter { $0.kind == .recording }.count
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([CaptureItem].self, from: data) else {
            return
        }
        items = decoded
            .filter { fileManager.fileExists(atPath: $0.url.path) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func saveHistory() {
        items.sort { $0.createdAt > $1.createdAt }
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    // MARK: - Helpers

    private var screenWithMouse: NSScreen {
        NSScreen.screenWithMouse ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private var targetScreen: NSScreen {
        let target = Defaults[.captureDisplayTarget]
        if target == "mouse" {
            return screenWithMouse
        }
        if target != "auto",
           let screen = NSScreen.screens.first(where: { $0.displayUUID == target }) {
            return screen
        }
        if target == "auto", let screen = screenForFrontmostWindow() {
            return screen
        }
        return screenWithMouse
    }

    private func screenForFrontmostWindow() -> NSScreen? {
        let ourPID = ProcessInfo.processInfo.processIdentifier
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 0

        for info in windows {
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0
            guard layer == 0, owner != ourPID, alpha > 0.05 else { continue }
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 120, rect.height >= 80 else {
                continue
            }

            let center = CGPoint(x: rect.midX, y: rect.midY)
            for screen in NSScreen.screens {
                let cgFrame = CGRect(
                    x: screen.frame.origin.x,
                    y: primaryHeight - screen.frame.maxY,
                    width: screen.frame.width,
                    height: screen.frame.height
                )
                if cgFrame.contains(center) {
                    return screen
                }
            }
        }
        return nil
    }

    private func present(_ error: Error) {
        lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func uniqueURL(in directory: URL, prefix: String, ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = "\(prefix) \(formatter.string(from: Date()))"
        var url = directory.appendingPathComponent("\(base).\(ext)")
        var counter = 2
        while fileManager.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(base) (\(counter)).\(ext)")
            counter += 1
        }
        return url
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ScreenCaptureError.captureFailed("无法创建图片文件")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ScreenCaptureError.captureFailed("图片写入失败")
        }
    }
}

private enum AudioCaptureError: LocalizedError {
    case startFailed

    var errorDescription: String? {
        "无法开始录音"
    }
}

private enum CaptureOCR {
    static func recognizeText(in image: CGImage) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["zh-Hans", "en-US"]

                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap {
                        $0.topCandidates(1).first?.string
                    }
                    let text = lines
                        .joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: text.isEmpty ? nil : text)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
