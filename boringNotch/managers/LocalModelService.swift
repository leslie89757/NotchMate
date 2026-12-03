import AppKit
import Foundation
import LLM
import SwiftUI

/// Runs MiniCPM5-1B for clipboard actions. The model is not committed to the
/// repository; `scripts/fetch-model.sh` places it in Application Support.
@MainActor
final class LocalModelService: ObservableObject {
    static let shared = LocalModelService()

    enum Action: String, CaseIterable, Identifiable {
        case summarize
        case translateToChinese
        case translateToEnglish
        case polish
        case explain

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .summarize: return "Summarize"
            case .translateToChinese: return "Translate to Chinese"
            case .translateToEnglish: return "Translate to English"
            case .polish: return "Polish"
            case .explain: return "Explain"
            }
        }

        func prompt(for text: String) -> String {
            switch self {
            case .summarize:
                return "用一句中文总结下面的内容，不超过 50 字，只输出总结：\n\(text)"
            case .translateToChinese:
                return "把下面的内容翻译成中文，只输出译文：\n\(text)"
            case .translateToEnglish:
                return "Translate the following into English. Output only the translation:\n\(text)"
            case .polish:
                return "把下面这段内容改写成正式、简洁的书面表达，只输出改写结果：\n\(text)"
            case .explain:
                return "用不超过 80 字解释下面的报错，格式为「含义：… 原因：… 建议：…」：\n\(text)"
            }
        }
    }

    @Published private(set) var isShowing = false
    @Published private(set) var title: LocalizedStringKey = ""
    @Published private(set) var output = ""
    @Published private(set) var isLoading = false
    @Published private(set) var isRunning = false
    @Published private(set) var errorMessage: String?

    private var bot: LLM?
    private let maxInputCharacters = 4000

    private init() {}

    func run(_ action: Action, text: String) {
        guard !isRunning else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        title = action.title
        output = ""
        errorMessage = nil
        isShowing = true
        isRunning = true
        isLoading = bot == nil

        let input = String(trimmed.prefix(maxInputCharacters))

        Task { [weak self] in
            guard let self else { return }
            guard let bot = await self.loadModel() else {
                self.errorMessage = String(localized: "Local model failed to load")
                self.isLoading = false
                self.isRunning = false
                return
            }
            guard self.isShowing else { return }
            self.isLoading = false
            bot.reset()
            bot.update = { [weak self] delta in
                guard let delta else { return }
                Task { @MainActor [weak self] in
                    self?.output += delta
                }
            }
            await bot.respond(to: action.prompt(for: input), thinking: .none)
            self.output = bot.output
            self.isRunning = false
        }
    }

    func close() {
        bot?.stop()
        isShowing = false
        isRunning = false
        isLoading = false
        output = ""
        errorMessage = nil
    }

    func copyResult() {
        guard !output.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(output, forType: .string)
    }

    private func loadModel() async -> LLM? {
        if let bot { return bot }
        let bundled = Bundle.main.url(forResource: "MiniCPM5-1B-Q4_K_M", withExtension: "gguf")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchMate/Models/MiniCPM5-1B-Q4_K_M.gguf")
        guard let url = bundled ?? (FileManager.default.fileExists(atPath: support.path) ? support : nil) else {
            NSLog("[LocalModel] model file missing; run scripts/fetch-model.sh")
            return nil
        }
        let loaded: LLM? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: LLM(from: url, maxTokenCount: 8192))
            }
        }
        loaded?.systemPrompt = "你是一个简洁的助手，用中文回答，不要输出思考过程。"
        bot = loaded
        if loaded == nil {
            NSLog("[LocalModel] failed to load model at \(url.path)")
        }
        return loaded
    }
}
