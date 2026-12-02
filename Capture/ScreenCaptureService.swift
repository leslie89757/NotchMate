import AppKit
import AVFoundation
import CoreGraphics
import CoreMedia
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case noDisplay
    case noWindow
    case permissionDenied
    case captureFailed(String)
    case recordingUnavailable

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return "没有找到可录制的显示器"
        case .noWindow:
            return "没有找到可截图的窗口"
        case .permissionDenied:
            return "需要屏幕录制权限"
        case .captureFailed(let message):
            return "屏幕捕获失败：\(message)"
        case .recordingUnavailable:
            return "录屏需要 macOS 15 或更高版本"
        }
    }
}

protocol CaptureRecordingSession: AnyObject {
    func stop() async
}

struct CapturedFrame {
    let image: CGImage
    let screen: NSScreen
    let scale: CGFloat
}

extension NSScreen {
    var directDisplayID: CGDirectDisplayID {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return 0
        }
        return CGDirectDisplayID(number.uint32Value)
    }
}

@available(macOS 14.0, *)
enum ScreenCaptureService {

    static func captureDisplay(_ screen: NSScreen) async throws -> CapturedFrame {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == screen.directDisplayID }) else {
            throw ScreenCaptureError.noDisplay
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter {
            $0.owningApplication?.processID == ownPID
        }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        config.width = max(1, Int(screen.frame.width * scale))
        config.height = max(1, Int(screen.frame.height * scale))
        config.showsCursor = false
        config.capturesAudio = false

        let image = try await captureImage(filter: filter, configuration: config)
        return CapturedFrame(image: image, screen: screen, scale: scale)
    }

    static func captureFrontmostWindow() async throws -> CGImage {
        guard let windowID = frontmostWindowID() else {
            throw ScreenCaptureError.noWindow
        }

        let content = try await SCShareableContent.current
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else {
            throw ScreenCaptureError.noWindow
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let screen = NSScreen.screens.first {
            $0.frame.contains(NSPoint(x: window.frame.midX, y: window.frame.midY))
        }
        let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2

        let config = SCStreamConfiguration()
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = false
        config.capturesAudio = false
        return try await captureImage(filter: filter, configuration: config)
    }

    private static func captureImage(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration
    ) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            ) { image, error in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(
                        throwing: error ?? ScreenCaptureError.captureFailed("未知错误")
                    )
                }
            }
        }
    }

    private static func frontmostWindowID() -> CGWindowID? {
        let ourPID = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        for info in list {
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0
            guard layer == 0, owner != ourPID, alpha > 0.05 else { continue }

            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 120, rect.height >= 80 else {
                continue
            }

            guard let number = info[kCGWindowNumber as String] as? NSNumber else { continue }
            return CGWindowID(number.uint32Value)
        }
        return nil
    }

    @available(macOS 15.0, *)
    static func startRecording(
        screen: NSScreen,
        region: CGRect?,
        outputURL: URL,
        onFinish: @escaping (URL) -> Void,
        onError: @escaping (Error) -> Void
    ) async throws -> any CaptureRecordingSession {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == screen.directDisplayID }) else {
            throw ScreenCaptureError.noDisplay
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter {
            $0.owningApplication?.processID == ownPID
        }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let scale = screen.backingScaleFactor
        let rect = region ?? CGRect(origin: .zero, size: screen.frame.size)

        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = max(2, Int(rect.width * scale))
        config.height = max(2, Int(rect.height * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = true
        config.capturesAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.excludesCurrentProcessAudio = true

        let recordingConfiguration = SCRecordingOutputConfiguration()
        recordingConfiguration.outputURL = outputURL
        recordingConfiguration.outputFileType = .mp4
        recordingConfiguration.videoCodecType = .h264

        let delegate = RecordingOutputDelegate(
            outputURL: outputURL,
            onFinish: onFinish,
            onError: onError
        )
        let output = SCRecordingOutput(configuration: recordingConfiguration, delegate: delegate)
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        let session = RecordingSession(
            stream: stream,
            output: output,
            delegate: delegate,
            outputURL: outputURL
        )

        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        return session
    }
}

@available(macOS 15.0, *)
private final class RecordingOutputDelegate: NSObject, SCRecordingOutputDelegate {
    private let outputURL: URL
    private let onFinish: (URL) -> Void
    private let onError: (Error) -> Void
    private let lock = NSLock()
    private var finished = false

    init(outputURL: URL, onFinish: @escaping (URL) -> Void, onError: @escaping (Error) -> Void) {
        self.outputURL = outputURL
        self.onFinish = onFinish
        self.onError = onError
        super.init()
    }

    private func claimFinish() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        finished = true
        return true
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        guard claimFinish() else { return }
        onFinish(outputURL)
    }

    nonisolated func recordingOutput(
        _ recordingOutput: SCRecordingOutput,
        didFailWithError error: Error
    ) {
        guard claimFinish() else { return }
        onError(error)
    }
}

@available(macOS 15.0, *)
private final class RecordingSession: NSObject, CaptureRecordingSession {
    private let stream: SCStream
    private let output: SCRecordingOutput
    private let delegate: RecordingOutputDelegate
    private let outputURL: URL

    init(
        stream: SCStream,
        output: SCRecordingOutput,
        delegate: RecordingOutputDelegate,
        outputURL: URL
    ) {
        self.stream = stream
        self.output = output
        self.delegate = delegate
        self.outputURL = outputURL
        super.init()
    }

    func stop() async {
        try? await stream.stopCapture()
    }
}
