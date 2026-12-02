import AppKit
import Defaults
import SwiftUI

struct CaptureView: View {
    @ObservedObject var manager = CaptureManager.shared
    @State private var searchText = ""

    private var filteredItems: [CaptureItem] {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else {
            return manager.items
        }
        let query = searchText.lowercased()
        return manager.items.filter {
            $0.title.lowercased().contains(query) ||
            ($0.ocrText ?? "").lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                CaptureActionButton(icon: "camera", title: "截图") {
                    manager.captureFullScreen()
                }
                CaptureActionButton(icon: "viewfinder", title: "区域") {
                    manager.captureRegion()
                }
                CaptureActionButton(icon: "macwindow", title: "窗口") {
                    manager.captureFrontmostWindow()
                }

                if manager.isRecording {
                    CaptureActionButton(icon: "stop.fill", title: manager.formattedElapsed, tint: .green) {
                        manager.stopRecording()
                    }
                } else {
                    CaptureRecordMenu(manager: manager)
                }

                if manager.isAudioRecording {
                    CaptureActionButton(icon: "stop.fill", title: manager.formattedAudioElapsed, tint: .green) {
                        manager.stopAudioRecording()
                    }
                } else {
                    CaptureActionButton(icon: "mic.fill", title: "录音") {
                        manager.startAudioRecording()
                    }
                }

                Spacer(minLength: 2)
            }

            HStack(spacing: 5) {
                CaptureDisplayMenu()
                Spacer(minLength: 2)
                if !manager.items.isEmpty {
                    searchField
                }
            }

            if !manager.hasScreenPermission {
                permissionBanner
            }

            if manager.isRecording {
                recordingBar
            }

            if manager.isAudioRecording {
                audioBar
            }

            if let error = manager.lastError {
                Text(error)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            content
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var searchField: some View {
        HStack(spacing: 3) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 9))
                .foregroundStyle(.gray)
            TextField("搜文字", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 10))
                .frame(width: 76)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(.white.opacity(0.07)))
    }

    private var content: some View {
        Group {
            if filteredItems.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 18))
                        .foregroundStyle(.gray)
                    Text(searchText.isEmpty ? "截图和录屏会出现在这里" : "没有匹配的文字")
                        .font(.system(size: 10))
                        .foregroundStyle(.gray)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(filteredItems.prefix(14)) { item in
                            CaptureCard(item: item, manager: manager)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var permissionBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9))
                .foregroundStyle(.orange)
            Text("需要屏幕录制权限")
                .font(.system(size: 9))
                .foregroundStyle(.gray)
            Spacer()
            Button("去开启") {
                manager.requestPermission()
            }
            .buttonStyle(.plain)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.orange)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(.orange.opacity(0.10)))
    }

    private var recordingBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.green)
                .frame(width: 6, height: 6)
            Text("录屏中")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.green)
            Text(manager.formattedElapsed)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.white)
            Spacer()
            Button("停止") {
                manager.stopRecording()
            }
            .buttonStyle(.plain)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.green)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(.green.opacity(0.10)))
    }

    private var audioBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(.green)
                .frame(width: 6, height: 6)
            Text("录音中")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.green)
            Text(manager.formattedAudioElapsed)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.white)
            Spacer()
            Button("停止") {
                manager.stopAudioRecording()
            }
            .buttonStyle(.plain)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.green)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6).fill(.green.opacity(0.10)))
    }
}

private struct CaptureActionButton: View {
    let icon: String
    let title: String
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}

private struct CaptureDisplayMenu: View {
    @Default(.captureDisplayTarget) private var target: String

    private var label: String {
        if target == "auto" { return "前台窗口" }
        if target == "mouse" { return "跟随鼠标" }
        if let screen = NSScreen.screens.first(where: { $0.displayUUID == target }) {
            return screen.localizedName
        }
        return "屏幕"
    }

    var body: some View {
        Menu {
            Button("前台窗口") { target = "auto" }
            Button("跟随鼠标") { target = "mouse" }
            Divider()
            ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { _, screen in
                Button(screen.localizedName) {
                    if let uuid = screen.displayUUID {
                        target = uuid
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "display")
                    .font(.system(size: 9))
                Text(label)
                    .font(.system(size: 9))
                    .lineLimit(1)
            }
            .foregroundStyle(.gray)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(.white.opacity(0.06)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

private struct CaptureRecordMenu: View {
    @ObservedObject var manager: CaptureManager

    var body: some View {
        Menu {
            Button("全屏录制") {
                manager.startRecording()
            }
            if #available(macOS 15.0, *) {
                Button("区域录制") {
                    manager.startRegionRecording()
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "record.circle")
                    .font(.system(size: 10))
                Text("录屏")
                    .font(.system(size: 9.5, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.08)))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

private struct CaptureCard: View {
    let item: CaptureItem
    @ObservedObject var manager: CaptureManager

    var body: some View {
        Button {
            manager.open(item)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(.white.opacity(0.06))

                    if item.kind == .screenshot,
                       let image = NSImage(contentsOf: item.url) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else if item.kind == .recording,
                              let thumbnailURL = item.thumbnailURL,
                              let image = NSImage(contentsOf: thumbnailURL) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: item.kind == .audio ? "waveform" : "film")
                            .font(.system(size: 17))
                            .foregroundStyle(.gray)
                    }

                    if item.kind == .recording || item.kind == .audio {
                        Text(durationText)
                            .font(.system(size: 8, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(.black.opacity(0.6)))
                            .padding(3)
                    }
                }
                .frame(width: 112, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 7))

                HStack(spacing: 3) {
                    Image(systemName: item.kind == .screenshot ? "photo" : (item.kind == .audio ? "waveform" : "video"))
                        .font(.system(size: 8))
                    Text(timeText)
                        .font(.system(size: 8.5))
                        .lineLimit(1)
                    if let text = item.ocrText, !text.isEmpty {
                        Text("文字")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 0.5)
                            .background(Capsule().fill(.orange.opacity(0.14)))
                    }
                }
                .foregroundStyle(.gray)
            }
            .frame(width: 112)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("打开") { manager.open(item) }
            if item.kind == .screenshot {
                Button("复制图片") { manager.copy(item) }
            } else {
                Button("复制文件") { manager.copy(item) }
            }
            if let text = item.ocrText, !text.isEmpty {
                Button("复制文字") { manager.copyText(item) }
            }
            Button("在 Finder 中显示") { manager.reveal(item) }
            Divider()
            Button("删除", role: .destructive) { manager.delete(item) }
        }
    }

    private var timeText: String {
        item.createdAt.formatted(date: .omitted, time: .shortened)
    }

    private var durationText: String {
        guard let duration = item.duration else { return "00:00" }
        let total = Int(duration)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct RecordingPrivacyDot: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.black.opacity(0.45))
                .frame(width: 10, height: 10)
            Circle()
                .fill(.green)
                .frame(width: 6, height: 6)
                .shadow(color: .green.opacity(0.9), radius: 3)
        }
    }
}

struct RecordingLiveActivity: View {
    let label: String
    let elapsed: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(.green)
                .frame(width: 6, height: 6)
            Text("REC")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.green)
            Text(elapsed)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.white)
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.gray)
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
    }
}
