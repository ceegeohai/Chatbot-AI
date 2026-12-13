import SwiftUI

// MARK: - App Entry

@main
struct MyRoleplayApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack {
                    CharacterHubView()
                }
                .tabItem { Label("Characters", systemImage: "person.2.fill") }

                NavigationStack {
                    ChatHistoryView()
                }
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right.fill") }

                NavigationStack {
                    PersonaSwitcherView()
                }
                .tabItem { Label("Personas", systemImage: "person.crop.circle.fill") }
            }
            .preferredColorScheme(.dark)
            .environmentObject(store)
        }
    }
}

// MARK: - ChatMessage adapters

private extension ChatMessage {
    var isFromUser: Bool { String(describing: role).lowercased() == "user" }
}

private func makeUserMessage(_ text: String) -> ChatMessage {
    ChatMessage(role: "user", content: text)
}

// MARK: - ChatView

struct ChatView: View {
    let sessionId: UUID
    @EnvironmentObject var store: AppStore

    @State private var inputText = ""
    @State private var isSending = false
    @State private var editingMessageId: UUID?
    @State private var editText = ""
    @State private var showMemorySheet = false
    @FocusState private var inputFocused: Bool

    private var sessionIndex: Int? {
        store.threads.firstIndex { $0.id == sessionId }
    }

    private var botIndex: Int? {
        guard let si = sessionIndex else { return nil }
        let botId = store.threads[si].botId
        return store.bots.firstIndex { $0.id == botId }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.statusBanner.isEmpty {
                Text(store.statusBanner)
                    .font(.footnote)
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(Color.orange)
            }

            if let si = sessionIndex, let bi = botIndex {
                messageList(session: store.threads[si], bot: store.bots[bi])
                inputBar
            } else {
                Spacer()
                Text("This chat is no longer available.")
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .navigationTitle(botIndex.map { store.bots[$0].name } ?? "Chat")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.statusBanner = "" }
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    regenerate()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isSending || (sessionIndex.map { store.threads[$0].messages.isEmpty } ?? true))

                Button {
                    showMemorySheet = true
                } label: {
                    Image(systemName: "brain.head.profile")
                }
                .disabled(botIndex == nil)
            }
        }
        .sheet(isPresented: $showMemorySheet) { memorySheet }
        .sheet(isPresented: Binding(
            get: { editingMessageId != nil },
            set: { if !$0 { editingMessageId = nil } }
        )) { editMessageSheet }
    }

    // MARK: Message list

    private func messageList(session: ChatThread, bot: CharacterBot) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if !bot.greeting.isEmpty {
                        bubble(text: bot.greeting, isUser: false, isPinned: false)
                    }
                    ForEach(session.messages, id: \.id) { message in
                        bubble(text: message.content, isUser: message.isFromUser, isPinned: message.pinned ?? false)
                            .id(message.id)
                            .contextMenu {
                                Button {
                                    togglePin(message.id)
                                } label: {
                                    Label((message.pinned ?? false) ? "Unpin" : "Pin to memory",
                                          systemImage: (message.pinned ?? false) ? "pin.slash" : "pin")
                                }
                                Button {
                                    editText = message.content
                                    editingMessageId = message.id
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                Button {
                                    UIPasteboard.general.string = message.content
                                } label: {
                                    Label("Copy", systemImage: "doc.on.doc")
                                }
                                Button(role: .destructive) {
                                    deleteMessage(message.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                    if isSending {
                        HStack {
                            ProgressView().padding(10)
                            Spacer()
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal)
                .padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.messages.count) { _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: isSending) { _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private func bubble(text: String, isUser: Bool, isPinned: Bool) -> some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            Text(renderMarkdown(text))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isUser ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundColor(isUser ? .white : .primary)
                .cornerRadius(16)
                .overlay(alignment: .topTrailing) {
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                            .padding(4)
                    }
                }
                .textSelection(.enabled)
            if !isUser { Spacer(minLength: 40) }
        }
    }

    private func renderMarkdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return attributed
        }
        return AttributedString(text)
    }

    // MARK: Input bar

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: $inputText, axis: .vertical)
                .lineLimit(1...5)
                .focused($inputFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(18)

            // Go On button
            Button {
                goOn()
            } label: {
                Image(systemName: "arrow.forward.circle.fill")
                    .font(.system(size: 32))
                    .foregroundColor(.purple)
            }
            .disabled(isSending)

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
            }
            .disabled(isSending || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: Actions

    private func send() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let si = sessionIndex, !isSending else { return }
        inputText = ""
        store.threads[si].messages.append(makeUserMessage(text))
        store.threads[si].updatedAt = Date()
        runGeneration()
    }

    private func goOn() {
        guard sessionIndex != nil, !isSending else { return }
        runGeneration()
    }

    private func regenerate() {
        guard let si = sessionIndex, !isSending else { return }
        if let last = store.threads[si].messages.last, !last.isFromUser {
            store.threads[si].messages.removeLast()
        }
        runGeneration()
    }

    private func runGeneration() {
        isSending = true
        Task {
            await store.generateReply(threadId: sessionId)
            isSending = false
        }
    }

    private func togglePin(_ id: UUID) {
        guard let si = sessionIndex,
              let mi = store.threads[si].messages.firstIndex(where: { $0.id == id }) else { return }
        let current = store.threads[si].messages[mi].pinned ?? false
        store.threads[si].messages[mi].pinned = !current
    }

    private func deleteMessage(_ id: UUID) {
        guard let si = sessionIndex else { return }
        store.threads[si].messages.removeAll { $0.id == id }
        store.threads[si].updatedAt = Date()
    }

    private func saveEditedMessage() {
        guard let id = editingMessageId, let si = sessionIndex,
              let mi = store.threads[si].messages.firstIndex(where: { $0.id == id }) else {
            editingMessageId = nil
            return
        }
        store.threads[si].messages[mi].content = editText
        store.threads[si].updatedAt = Date()
        editingMessageId = nil
    }

    // MARK: Sheets

    private var editMessageSheet: some View {
        NavigationStack {
            TextEditor(text: $editText)
                .padding()
                .navigationTitle("Edit Message")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editingMessageId = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveEditedMessage() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private var memorySheet: some View {
        NavigationStack {
            Form {
                Section("Memory Notes") {
                    TextEditor(text: botBinding(\.memoryNotes))
                        .frame(minHeight: 140)
                }
                Section("Persona") {
                    TextEditor(text: botBinding(\.persona))
                        .frame(minHeight: 180)
                }
                Section("Background (Always Remembered)") {
                    TextEditor(text: botBinding(\.background))
                        .frame(minHeight: 140)
                }
            }
            .navigationTitle("Character Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showMemorySheet = false }
                }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private func botBinding(_ keyPath: WritableKeyPath<CharacterBot, String>) -> Binding<String> {
        Binding(
            get: {
                guard let bi = botIndex else { return "" }
                return store.bots[bi][keyPath: keyPath]
            },
            set: { newValue in
                guard let bi = botIndex else { return }
                store.bots[bi][keyPath: keyPath] = newValue
            }
        )
    }
}

// MARK: - SettingsView

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        List {
            Section {
                Stepper(value: $store.historyLimit, in: 2...50) {
                    Text("Recent messages sent: \(store.historyLimit)")
                }
            } header: {
                Text("Memory")
            } footer: {
                Text("Only this many recent messages are sent to the AI, plus any messages you pin (long-press a message > Pin to memory). Lower = fewer tokens used.")
            }

            Section {
                ForEach($store.profiles) { $profile in
                    NavigationLink {
                        APIProfileEditor(profile: $profile)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name.isEmpty ? "Untitled" : profile.name)
                            Text(profile.model.isEmpty ? "No model set" : profile.model)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    store.profiles.remove(atOffsets: offsets)
                }

                Button {
                    addProfile()
                } label: {
                    Label("Add API Key Profile", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("API Key Profiles")
            } footer: {
                Text("Profiles are rotated automatically in order when a key fails or hits a rate limit.")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }

    private func addProfile() {
        let profile = APIKeyProfile(
            id: UUID(),
            name: "Profile \(store.profiles.count + 1)",
            baseURL: "https://openrouter.ai/api/v1",
            apiKey: "",
            model: ""
        )
        store.profiles.append(profile)
    }
}

private struct APIProfileEditor: View {
    @Binding var profile: APIKeyProfile
    @State private var showKey = false

    var body: some View {
        Form {
            Section("Name") {
                TextField("Profile name", text: $profile.name)
            }
            Section("Endpoint") {
                TextField("Base URL", text: $profile.baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Model", text: $profile.model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("API Key") {
                HStack {
                    Group {
                        if showKey {
                            TextField("API key", text: $profile.apiKey)
                        } else {
                            SecureField("API key", text: $profile.apiKey)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle(profile.name.isEmpty ? "Profile" : profile.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
