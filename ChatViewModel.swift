import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role: String {
        case user
        case assistant
        case system
    }
    let id = UUID()
    var role: Role
    var text: String
}

private struct APIRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }
    let model: String
    let messages: [Message]
}

private struct APIResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message?
    }
    let choices: [Choice]?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = [
        ChatMessage(role: .assistant, text: "Hey, I\'m Pocket AI. Ask me anything. No login, no paywall.")
    ]
    @Published var input: String = ""
    @Published var isLoading: Bool = false

    func clear() {
        messages = [
            ChatMessage(role: .assistant, text: "New chat. What are we doing?")
        ]
    }

    func send() {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isLoading else { return }
        input = ""
        messages.append(ChatMessage(role: .user, text: prompt))
        isLoading = true

        Task {
            do {
                let reply = try await fetchReply()
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(
                    role: .assistant,
                    text: "That failed. Check your connection and try again.\n\n\(error.localizedDescription)"
                ))
            }
            isLoading = false
        }
    }

    private func fetchReply() async throws -> String {
        // Free OpenAI-compatible endpoint, no API key needed.
        // Change the system prompt here to make it act however you want.
        var apiMessages: [APIRequest.Message] = [
            .init(role: "system", content: "You are Pocket AI, a helpful, direct assistant. Keep answers clear and useful. Use markdown sparingly.")
        ]
        for message in messages where message.role != .system {
            apiMessages.append(.init(role: message.role.rawValue, content: message.text))
        }

        var request = URLRequest(url: URL(string: "https://text.pollinations.ai/openai")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        request.httpBody = try JSONEncoder().encode(
            APIRequest(model: "openai", messages: apiMessages)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "PocketAI", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Server returned \(http.statusCode). It might be rate-limited, wait a few seconds."])
        }
        let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
        let text = decoded.choices?.first?.message?.content?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "I got an empty reply. Try asking again." : text
    }
}
