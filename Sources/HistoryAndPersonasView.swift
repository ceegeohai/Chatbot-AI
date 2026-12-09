import SwiftUI
import PhotosUI

struct ChatHistoryView: View {
    @EnvironmentObject var store: AppStore

    var sortedSessions: [ChatThread] {
        store.threads.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func previewText(for thread: ChatThread, bot: CharacterBot?) -> String {
        if thread.messages.isEmpty, let greeting = bot?.greeting, !greeting.isEmpty {
            return greeting
        }
        return thread.firstFiveWords
    }

    var body: some View {
        List {
            if sortedSessions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("No Chats Yet")
                        .font(.headline)
                    Text("Tap Chat on any character to start a story.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .listRowBackground(Color.clear)
            } else {
                ForEach(sortedSessions) { session in
                    let bot = store.bots.first(where: { $0.id == session.botId })
                    NavigationLink(destination: ChatView(sessionId: session.id)) {
                        HStack(spacing: 12) {
                            AvatarCircle(data: bot?.avatarData, fallbackIcon: "person.fill", size: 52)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(bot?.name ?? "Deleted Character")
                                    .font(.headline)
                                Text(previewText(for: session, bot: bot))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete { offsets in
                    let idsToDelete = offsets.map { sortedSessions[$0].id }
                    store.threads.removeAll { idsToDelete.contains($0.id) }
                }
            }
        }
        .navigationTitle("Chat History")
    }
}

struct PersonaSwitcherView: View {
    @EnvironmentObject var store: AppStore
    @State private var showNewPersona = false
    @State private var name = ""
    @State private var bio = ""
    @State private var avatarData: Data?
    @State private var selectedPhoto: PhotosPickerItem?

    var body: some View {
        List {
            Section("Tap to Switch Active Persona") {
                ForEach(store.personas) { persona in
                    let activeId: UUID? = store.activePersonaId
                    let isSelected: Bool = (activeId == persona.id)
                    Button(action: { store.activePersonaId = persona.id }) {
                        HStack(spacing: 12) {
                            AvatarCircle(data: persona.avatarData, fallbackIcon: "person.crop.circle", size: 48)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(persona.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text(persona.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.purple)
                                    .font(.title3)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete { offsets in
                    store.personas.remove(atOffsets: offsets)
                    let stillExists = store.personas.contains(where: { $0.id == store.activePersonaId })
                    if !stillExists {
                        store.activePersonaId = store.personas.first?.id
                    }
                }
            }
        }
        .navigationTitle("My Personas")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    name = ""
                    bio = ""
                    avatarData = nil
                    showNewPersona = true
                }) {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showNewPersona) {
            NavigationStack {
                Form {
                    Section("Persona Avatar") {
                        HStack(spacing: 16) {
                            AvatarCircle(data: avatarData, fallbackIcon: "person.crop.circle", size: 60)
                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                Text(avatarData == nil ? "Choose Photo" : "Change Photo")
                            }
                        }
                    }
                    Section("Persona Details") {
                        TextField("Name (e.g. Detective Alex)", text: $name)
                        TextField("Description / Appearance / Role", text: $bio, axis: .vertical)
                            .lineLimit(3...6)
                    }
                }
                .navigationTitle("New Persona")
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
                        Button("Cancel") { showNewPersona = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") {
                            let newP = UserPersona(name: name, description: bio, avatarData: avatarData)
                            store.personas.append(newP)
                            store.activePersonaId = newP.id
                            showNewPersona = false
                        }
                        .disabled(name.isEmpty || bio.isEmpty)
                    }
                }
            }
        }
    }
}
