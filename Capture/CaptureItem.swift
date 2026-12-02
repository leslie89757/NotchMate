import Foundation

enum CaptureKind: String, Codable, Sendable {
    case screenshot
    case recording
    case audio
}

struct CaptureItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let kind: CaptureKind
    let createdAt: Date
    let pixelWidth: Int
    let pixelHeight: Int
    var duration: TimeInterval?
    var ocrText: String?
    var thumbnailURL: URL? = nil

    var title: String {
        url.deletingPathExtension().lastPathComponent
    }
}
