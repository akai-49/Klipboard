import Foundation
import FoundationModels

enum AIError: LocalizedError {
    case tooLong, noAnswer, unavailable(String)

    var errorDescription: String? {
        switch self {
        case .tooLong: return "This text is too long for the AI on this Mac. Try a shorter part of it."
        case .noAnswer: return "The AI had no answer for this text."
        case .unavailable(let reason): return reason
        }
    }
}

/// Answers text requests with the model built into macOS; nothing leaves this Mac.
/// The model runs in a system process, so it doesn't add to Klipboard's memory.
struct TextModel: Sendable {
    /// Why the model can't be used right now, or nil when it can.
    var problem: @Sendable () -> String?
    var answer: @Sendable (_ instructions: String, _ prompt: String) async throws -> String

    static let onDevice = TextModel(problem: { currentProblem }, answer: respond)

    var isReady: Bool { problem() == nil }

    private static var currentProblem: String? {
        guard #available(macOS 26.0, *) else { return "Needs macOS 26 or later." }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "This Mac doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in System Settings to use this."
        case .unavailable(.modelNotReady): return "macOS is still preparing Apple Intelligence. Try again later."
        case .unavailable: return "Apple Intelligence isn't available right now."
        }
    }

    @Sendable private static func respond(instructions: String, prompt: String) async throws -> String {
        if let problem = currentProblem { throw AIError.unavailable(problem) }
        guard #available(macOS 26.0, *) else { throw AIError.noAnswer }
        // The default guardrails reject harmless clips such as invoices.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        do {
            let session = LanguageModelSession(model: model, instructions: instructions)
            let answer = try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy)).content
            let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { throw AIError.noAnswer }
            return trimmed
        } catch {
            // macOS 26 and 27 throw different types, and the newer one isn't in the macOS 26 SDK.
            let description = String(describing: error)
            let isTooLong = description.contains("exceededContextWindowSize") || description.contains("context size")
            throw isTooLong ? AIError.tooLong : error
        }
    }
}
