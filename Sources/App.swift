import SwiftUI

struct APIKeyProfile: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var baseURL: String
    var apiKey: String
    var model: String
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id = UUID()
    var role: String
    var content: String
}

struct CharacterBot: Identifiable, Codable {
    var id = UUID()
    var name: String
    var persona: String
    var greeting: String
    var memoryNotes: String
    var messages: [ChatMessage]
}

@MainActor
class AppStore: ObservableObject {
    @Published var bots: [CharacterBot] = [] { didSet { save() } }
    @Published var profiles: [APIKeyProfile] = [] { didSet { save() } }
    @Published var userPersona: String = "You are a mysterious traveler." { didSet { save() } }
    @Published var activeProfileIndex: Int = 0
    @Published var statusBanner: String = ""

    init() {
        load()
        if profiles.isEmpty {
            profiles = [
                APIKeyProfile(name: "OpenRouter Free (Uncensored)", baseURL: "https://openrouter.ai", apiKey: "", model: "cognitivecomputations/dolphin-mistral-24b-venice-edition:free"),
                APIKeyProfile(name: "OpenRouter Backup Key", baseURL: "https://openrouter.ai", apiKey: "", model: "nousresearch/hermes-3-llama-3.1-405b:free"),
                APIKeyProfile(name: "Mistral Free Tier", baseURL: "https://mistral.ai", apiKey: "", model: "mistral-small-latest")
            ]
        }
        if bots.isEmpty {
            let starter = CharacterBot(
                name: "Sandbox Narrator",
                persona: "An unfiltered, dynamic roleplay narrator and multi-character worldbuilder. Vivid, reactive, never breaks character.",
                greeting: "*The neon-lit café hums quietly as rain taps against the glass. Across the booth, someone slides a folded note toward you.* \"Didn't think you'd actually show up.\"",
                memoryNotes: "Setting: Rainy cyberpunk diner at midnight.",
                messages: []
            )
            bots = [starter]
        }
    }

    func save() {
        if let b = try? JSONEncoder().encode(bots) { UserDefaults.standard.set(b, forKey: "bots") }
        if let p = try? JSONEncoder().encode(profiles) { UserDefaults.standard.set(p, forKey: "profiles") }
        UserDefaults.standard.set(userPersona, forKey: "userPersona")
    }

    func load() {
        if let b = UserDefaults.standard.data(forKey: "bots"), let decoded = try? JSONDecoder().decode([CharacterBot].self, from: b) { bots = decoded }
        if let p = UserDefaults.standard.data(forKey: "profiles"), let decoded = try? JSONDecoder().decode([APIKeyProfile].self, from: p) { profiles = decoded }
        if let u = UserDefaults.standard.string(forKey: "userPersona") { userPersona = u }
    }

    func generateReply(for botIndex: Int) async {
        let validProfiles = profiles.filter { !$0.apiKey.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !validProfiles.isEmpty else {
            statusBanner = "Add at least one free API key in Settings!"
            return
        }

        let bot = bots[botIndex]
        let systemPrompt = """
        You are roleplaying as \(bot.name).
        Character Persona: \(bot.persona)
        User Persona: \(userPersona)
        Persistent Story & Character Memory: \(bot.memoryNotes)
        Rules: Stay completely in character. Format actions in *italics* and dialogue in quotes. If the user introduces a new character (e.g. *Sarah appears*), immediately voice and play that character naturally alongside the scene.
        """

        var apiMessages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        apiMessages.append(["role": "assistant", "content": bot.greeting])
        for msg in bot.messages.suffix(30) {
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

            let body: [String: Any] = [
                "model": profile.model,
                "messages": apiMessages,
                "temperature": 0.85
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = json["choices"] as? [[String: Any]],
                   let message = choices.first?["message"] as? [String: Any],
                   let reply = message["content"] as? String {
                    activeProfileIndex = idx
                    bots[botIndex].messages.append(ChatMessage(role: "assistant", content: reply.trimmingCharacters(in: .whitespacesAndNewlines)))
                    statusBanner = ""
                    return
                } else {
                    statusBanner = "\(profile.name) hit limit, rotating key..."
                }
            } catch {
                statusBanner = "Connection error on \(profile.name), rotating..."
            }
        }
        statusBanner = "All keys hit rate limits or failed. Check Settings."
    }
}

@main
struct MyRoleplayApp: App {
    @StateObject private var store = AppStore()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                BotListView()
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
        }
    }
}

struct BotListView: View {
    @EnvironmentObject var store: AppStore
    @State private var showNewBot = false
    @State private var showSettings = false

    var body: some View {
        List {
            ForEach(store.bots.indices, id: \.self) { index in
                NavigationLink(destination: ChatView(botIndex: index)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.bots[index].name).font(.headline)
                        Text(store.bots[index].persona).font(.caption).foregroundColor(.secondary).lineLimit(2)
                    }
                    .padding(.vertical, 4)
                }
            }
            .onDelete { store.bots.remove(atOffsets: $0) }
        }
        .navigationTitle("Characters")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: { showSettings = true }) { Image(systemName: "key.fill") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: { showNewBot = true }) { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showNewBot) { NewBotView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

struct ChatView: View {
    @EnvironmentObject var store: AppStore
    let botIndex: Int
    @State private var input = ""
    @State private var isLoading = false
    @State private var showMemory = false
    @State private var editingMessage: ChatMessage?
    @State private var editBuffer = ""

    var body: some View {
        VStack(spacing: 0) {
            if !store.statusBanner.isEmpty {
                Text(store.statusBanner)
                    .font(.caption)
                    .padding(6)
                    .frame(maxWidth: .infinity)
                    .background(Color.orange.opacity(0.25))
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        MessageBubble(text: store.bots[botIndex].greeting, isUser: false)

                        ForEach(store.bots[botIndex].messages) { msg in
                            MessageBubble(text: msg.content, isUser: msg.role == "user")
                                .id(msg.id)
                                .contextMenu {
                                    Button("Edit Message") {
                                        editingMessage = msg
                                        editBuffer = msg.content
                                    }
                                    Button("Delete", role: .destructive) {
                                        store.bots[botIndex].messages.removeAll { $0.id == msg.id }
                                    }
                                }
                        }
                    }
                    .padding()
                }
                .onChange(of: store.bots[botIndex].messages.count) { _ in
                    if let last = store.bots[botIndex].messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            HStack(spacing: 8) {
                Button(action: regenerateLast) {
                    Image(systemName: "arrow.clockwise")
                        .padding(10)
                        .background(Color(.systemGray5))
                        .clipShape(Circle())
                }
                .disabled(isLoading || store.bots[botIndex].messages.isEmpty)

                TextField("Say something or *action*...", text: $input, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                                  .lineLimit(1...4)

                Button(action: sendMessage) {
                    Image(systemName: isLoading ? "hourglass" : "paperplane.fill")
                        .padding(10)
                        .background(Color.purple)
                        .foregroundColor(.white)
                        .clipShape(Circle())
                }
                .disabled(isLoading || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
            .background(Color(.systemGray6))
        }
        .navigationTitle(store.bots[botIndex].name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(action: { showMemory = true }) {
                Label("Memory", systemImage: "brain.head.profile")
            }
        }
        .sheet(isPresented: $showMemory) {
            NavigationStack {
                Form {
                    Section("Persistent Memory / Lorebook (Sent every turn)") {
                        TextEditor(text: $store.bots[botIndex].memoryNotes).frame(height: 180)
                    }
                    Section("Character Persona") {
                        TextEditor(text: $store.bots[botIndex].persona).frame(height: 120)
                    }
                }
                .navigationTitle("Chat Memory")
                .toolbar { Button("Done") { showMemory = false } }
            }
        }
        .alert("Edit Message", isPresented: Binding(get: { editingMessage != nil }, set: { if !$0 { editingMessage = nil } })) {
            TextField("Message", text: $editBuffer)
            Button("Save") {
                if let target = editingMessage, let i = store.bots[botIndex].messages.firstIndex(where: { $0.id == target.id }) {
                    store.bots[botIndex].messages[i].content = editBuffer
                }
                editingMessage = nil
            }
            Button("Cancel", role: .cancel) { editingMessage = nil }
        }
    }

    func sendMessage() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        store.bots[botIndex].messages.append(ChatMessage(role: "user", content: text))
        isLoading = true
        Task {
            await store.generateReply(for: botIndex)
            isLoading = false
        }
    }

    func regenerateLast() {
        if store.bots[botIndex].messages.last?.role == "assistant" {
            store.bots[botIndex].messages.removeLast()
        }
        isLoading = true
        Task {
            await store.generateReply(for: botIndex)
            isLoading = false
        }
    }
}

struct MessageBubble: View {
    let text: String
    let isUser: Bool
    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            Text(LocalizedStringKey(text))
                .padding(12)
                .background(isUser ? Color.purple.opacity(0.8) : Color(.systemGray5))
                .foregroundColor(.white)
                .cornerRadius(16)
            if !isUser { Spacer(minLength: 40) }
        }
    }
}

struct NewBotView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var persona = ""
    @State private var greeting = ""
    @State private var memory = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Character Details") {
                    TextField("Name (e.g. Sarah)", text: $name)
                    TextField("Personality & Traits", text: $persona, axis: .vertical).lineLimit(3...6)
                    TextField("Opening Message (use *asterisks* for actions)", text: $greeting, axis: .vertical).lineLimit(3...6)
                    TextField("Starting Memory / World Lore (Optional)", text: $memory, axis: .vertical).lineLimit(2...4)
                }
            }
            .navigationTitle("New Character")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        store.bots.append(CharacterBot(name: name, persona: persona, greeting: greeting, memoryNotes: memory, messages: []))
                        dismiss()
                    }
                    .disabled(name.isEmpty || greeting.isEmpty)
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Your Persona (Who you play as)") {
                    TextEditor(text: $store.userPersona).frame(height: 80)
                }
                Section("API Key Auto-Rotator (Cycles automatically on limits)") {
                    ForEach($store.profiles) { $profile in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Profile Name", text: $profile.name).font(.headline)
                            TextField("Base URL", text: $profile.baseURL).font(.caption).autocapitalization(.none)
                            TextField("Model ID", text: $profile.model).font(.caption).autocapitalization(.none)
                            SecureField("Paste API Key Here", text: $profile.apiKey)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { store.profiles.remove(atOffsets: $0) }

                    Button("Add Another Key Slot") {
                        store.profiles.append(APIKeyProfile(name: "Extra Free Key", baseURL: "https://openrouter.ai", apiKey: "", model: "cognitivecomputations/dolphin-mistral-24b-venice-edition:free"))
                    }
                }
            }
            .navigationTitle("API & Persona")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

