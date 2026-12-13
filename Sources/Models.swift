import SwiftUI
import PhotosUI

struct APIKeyProfile: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var baseURL: String
    var apiKey: String
    var model: String
}

struct UserPersona: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var description: String
    var avatarData: Data?
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: String
    var content: String
    var pinned: Bool? = nil
}

struct CharacterBot: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var persona: String
    var greeting: String
    var memoryNotes: String
    var background: String = ""          // Permanent background (appearance, age, history, etc.)
    var avatarData: Data?
}

struct ChatThread: Identifiable, Codable, Equatable {
    var id = UUID()
    var botId: UUID
    var messages: [ChatMessage]
    var updatedAt: Date = Date()

    var firstFiveWords: String {
        guard let last = messages.last else { return "New conversation started..." }
        let words = last.content.split(whereSeparator: { $0.isWhitespace })
        let preview = words.prefix(5).joined(separator: " ")
        return words.count > 5 ? "\(preview)..." : preview
    }
}

struct AvatarView: View {
    let data: Data?
    let fallback: String
    var size: CGFloat = 46

    var body: some View {
        if let data, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(Color.purple.opacity(0.35))
                .frame(width: size, height: size)
                .overlay(
                    Text(String(fallback.prefix(1)).uppercased())
                        .font(.headline)
                        .foregroundColor(.white)
                )
        }
    }
}

@MainActor
class AppStore: ObservableObject {
    @Published var bots: [CharacterBot] = [] { didSet { save() } }
    @Published var threads: [ChatThread] = [] { didSet { save() } }
    @Published var personas: [UserPersona] = [] { didSet { save() } }
    @Published var activePersonaId: UUID? { didSet { save() } }
    @Published var profiles: [APIKeyProfile] = [] { didSet { save() } }
    @Published var activeProfileIndex: Int = 0
    @Published var statusBanner: String = ""
    @Published var historyLimit: Int = 10 {
        didSet { UserDefaults.standard.set(historyLimit, forKey: "v2_historyLimit") }
    }
    private var isLoading = false

    var activePersona: UserPersona {
        personas.first(where: { $0.id == activePersonaId }) ?? personas.first ?? UserPersona(name: "Traveler", description: "A mysterious traveler.")
    }

    init() {
        load()
        if profiles.isEmpty {
            profiles = [
                APIKeyProfile(name: "OpenRouter Free (Uncensored)", baseURL: "https://openrouter.ai/api/v1", apiKey: "", model: "cognitivecomputations/dolphin-mistral-24b-venice-edition:free"),
                APIKeyProfile(name: "OpenRouter Backup Key", baseURL: "https://openrouter.ai/api/v1", apiKey: "", model: "nousresearch/hermes-3-llama-3.1-405b:free"),
                APIKeyProfile(name: "Mistral Free Tier", baseURL: "https://api.mistral.ai/v1", apiKey: "", model: "mistral-small-latest")
            ]
        }
        if personas.isEmpty {
            let p = UserPersona(name: "Default Me", description: "Adventurous, observant, and quick-witted.")
            personas = [p]
            activePersonaId = p.id
        }
        if bots.isEmpty {
            let starter = CharacterBot(
                name: "Sandbox Narrator",
                persona: "An unfiltered, dynamic roleplay narrator and multi-character worldbuilder.",
                greeting: "*Rain taps against the neon-lit diner window as someone slides a folded note across your booth.* \"Didn't think you'd actually show up.\"",
                memoryNotes: "Setting: Rainy cyberpunk diner at midnight.",
                background: "A mysterious figure who knows more than they let on."
            )
            bots = [starter]
            threads = [ChatThread(botId: starter.id, messages: [])]
        }
    }

    func save() {
        if isLoading { return }
        if let d = try? JSONEncoder().encode(bots) { UserDefaults.standard.set(d, forKey: "v2_bots") }
        if let d = try? JSONEncoder().encode(threads) { UserDefaults.standard.set(d, forKey: "v2_threads") }
        if let d = try? JSONEncoder().encode(personas) { UserDefaults.standard.set(d, forKey: "v2_personas") }
        if let d = try? JSONEncoder().encode(profiles) { UserDefaults.standard.set(d, forKey: "v2_profiles") }
        if let id = activePersonaId { UserDefaults.standard.set(id.uuidString, forKey: "v2_activePersona") }
    }

    func load() {
        isLoading = true
        defer { isLoading = false }
        if let d = UserDefaults.standard.data(forKey: "v2_bots"), let v = try? JSONDecoder().decode([CharacterBot].self, from: d) { bots = v }
        if let d = UserDefaults.standard.data(forKey: "v2_threads"), let v = try? JSONDecoder().decode([ChatThread].self, from: d) { threads = v }
        if let d = UserDefaults.standard.data(forKey: "v2_personas"), let v = try? JSONDecoder().decode([UserPersona].self, from: d) { personas = v }
        if let d = UserDefaults.standard.data(forKey: "v2_profiles"), let v = try? JSONDecoder().decode([APIKeyProfile].self, from: d) { profiles = v }
        if let s = UserDefaults.standard.string(forKey: "v2_activePersona") { activePersonaId = UUID(uuidString: s) }
        if let n = UserDefaults.standard.object(forKey: "v2_historyLimit") as? Int { historyLimit = max(2, n) }
    }

    func startNewChat(with bot: CharacterBot) -> UUID {
        if let existing = threads.first(where: { $0.botId == bot.id && $0.messages.isEmpty }) {
            return existing.id
        }
        let newThread = ChatThread(botId: bot.id, messages: [])
        threads.insert(newThread, at: 0)
        return newThread.id
    }

    func generateReply(threadId: UUID) async {
        guard let tIdx = threads.firstIndex(where: { $0.id == threadId }),
              let bot = bots.first(where: { $0.id == threads[tIdx].botId }) else { return }

        let validProfiles = profiles.filter { !$0.apiKey.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !validProfiles.isEmpty else {
            statusBanner = "Tap the Key icon to add a free API key!"
            return
        }

        let me = activePersona
        let systemPrompt = """
        You are roleplaying as \(bot.name).
        Character Persona: \(bot.persona)
        Character Background (ALWAYS remember this — appearance, age, history, important facts): \(bot.background)
        User Name: \(me.name)
        User Persona: \(me.description)
        Persistent Memory & Lore: \(bot.memoryNotes)
        Rules: Stay completely in character. Format actions in *italics* and dialogue in quotes. If the user introduces a new character (e.g. *Sarah appears*), immediately voice and play that character naturally alongside the scene. Never forget the Character Background.
        """

        var apiMessages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        apiMessages.append(["role": "assistant", "content": bot.greeting])
        // Send only the last `historyLimit` messages plus any pinned messages (kept in order).
        let all = threads[tIdx].messages
        let startIdx = max(0, all.count - historyLimit)
        let selected = all.enumerated()
            .filter { $0.offset >= startIdx || ($0.element.pinned ?? false) }
            .map { $0.element }
        for msg in selected {
            apiMessages.append(["role": msg.role, "content": msg.content])
        }

        for attempt in 0..<validProfiles.count {
            let idx = (activeProfileIndex + attempt) % validProfiles.count
            let profile = validProfiles[idx]
            statusBanner = "Using \(profile.name)..."

            let cleanBase = profile.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let url = URL(string: "\(cleanBase)/chat/completions") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(profile.apiKey.trimmingCharacters(in: .whitespaces))", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "model": profile.model,
                "messages": apiMessages,
                "temperature": 0.85
            ])

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = json["choices"] as? [[String: Any]],
                   let message = choices.first?["message"] as? [String: Any],
                   let reply = message["content"] as? String {
                    statusBanner = ""
                    guard let i = threads.firstIndex(where: { $0.id == threadId }) else { return }
                    activeProfileIndex = idx
                    threads[i].messages.append(ChatMessage(role: "assistant", content: reply.trimmingCharacters(in: .whitespacesAndNewlines)))
                    threads[i].updatedAt = Date()
                    return
                } else {
                    statusBanner = "\(profile.name) hit limit, rotating..."
                }
            } catch {
                statusBanner = "Network error on \(profile.name), rotating..."
            }
        }
        statusBanner = "All keys hit limits or failed. Check Settings."
    }
}
