import SwiftUI
import PhotosUI

struct AvatarCircle: View {
    let data: Data?
    let fallbackIcon: String
    var size: CGFloat = 50

    var body: some View {
        if let data = data, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Image(systemName: fallbackIcon)
                .font(.system(size: size * 0.45))
                .foregroundColor(.purple)
                .frame(width: size, height: size)
                .background(Color.purple.opacity(0.18))
                .clipShape(Circle())
        }
    }
}

struct CharacterHubView: View {
    @EnvironmentObject var store: AppStore
    @State private var showCreateSheet = false
    @State private var editingBot: CharacterBot?
    @State private var activeSessionId: UUID?
    @State private var showSettings = false

    private var chatIsOpen: Binding<Bool> {
        Binding(
            get: { activeSessionId != nil },
            set: { if !$0 { activeSessionId = nil } }
        )
    }

    var body: some View {
        List {
            Section {
                Button(action: { showCreateSheet = true }) {
                    Label("Create New Character", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .foregroundColor(.purple)
                        .padding(.vertical, 6)
                }
            }

            Section("My Created Characters (\(store.bots.count))") {
                ForEach(store.bots) { bot in
                    HStack(spacing: 12) {
                        AvatarCircle(data: bot.avatarData, fallbackIcon: "person.fill", size: 52)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(bot.name)
                                .font(.headline)
                            Text(bot.persona)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }

                        Spacer()

                        Button("Edit") {
                            editingBot = bot
                        }
                        .buttonStyle(.bordered)
                        .tint(.gray)

                        Button("Chat") {
                            activeSessionId = store.startNewChat(with: bot)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.purple)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    let removedIds = offsets.map { store.bots[$0].id }
                    store.bots.remove(atOffsets: offsets)
                    store.threads.removeAll { removedIds.contains($0.botId) }
                }
            }
        }
        .navigationTitle("Characters")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { showSettings = true }) {
                    Image(systemName: "key.fill")
                }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CharacterEditorView(botToEdit: nil)
        }
        .sheet(item: $editingBot) { bot in
            CharacterEditorView(botToEdit: bot)
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
            }
        }
        .navigationDestination(isPresented: chatIsOpen) {
            if let sessionId = activeSessionId {
                ChatView(sessionId: sessionId)
            }
        }
    }
}

struct CharacterEditorView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    let botToEdit: CharacterBot?

    @State private var name = ""
    @State private var persona = ""
    @State private var greeting = ""
    @State private var memory = ""
    @State private var background = ""
    @State private var avatarData: Data?
    @State private var selectedPhoto: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section("Character Avatar") {
                    HStack(spacing: 16) {
                        AvatarCircle(data: avatarData, fallbackIcon: "person.fill", size: 64)
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Text(avatarData == nil ? "Choose Image from Photos" : "Change Image")
                        }
                    }
                }

                Section("Character Details") {
                    TextField("Name (e.g. Sarah)", text: $name)
                    TextField("Personality & Traits", text: $persona, axis: .vertical)
                        .lineLimit(3...6)
                    TextField("Opening Message (use *asterisks* for actions)", text: $greeting, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("Background (Always Remembered)") {
                    TextField("Appearance, age, important history, past events, etc.", text: $background, axis: .vertical)
                        .lineLimit(4...10)
                }

                Section("Starting Memory / Lorebook") {
                    TextField("Extra lore that can grow over time", text: $memory, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(botToEdit == nil ? "Create Character" : "Edit Character")
            .onAppear {
                if let b = botToEdit {
                    name = b.name
                    persona = b.persona
                    greeting = b.greeting
                    memory = b.memoryNotes
                    background = b.background
                    avatarData = b.avatarData
                }
            }
            .onChange(of: selectedPhoto) { newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self),
                       let uiImg = UIImage(data: data),
                       let compressed = uiImg.jpegData(compressionQuality: 0.6) {
                        avatarData = compressed
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let existing = botToEdit, let idx = store.bots.firstIndex(where: { $0.id == existing.id }) {
                            store.bots[idx].name = name
                            store.bots[idx].persona = persona
                            store.bots[idx].greeting = greeting
                            store.bots[idx].memoryNotes = memory
                            store.bots[idx].background = background
                            store.bots[idx].avatarData = avatarData
                        } else {
                            let newBot = CharacterBot(
                                name: name,
                                persona: persona,
                                greeting: greeting,
                                memoryNotes: memory,
                                background: background,
                                avatarData: avatarData
                            )
                            store.bots.append(newBot)
                        }
                        dismiss()
                    }
                    .disabled(name.isEmpty || greeting.isEmpty)
                }
            }
        }
    }
}
