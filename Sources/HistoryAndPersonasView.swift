import SwiftUI
import PhotosUI

struct ChatHistoryView: View {
    @EnvironmentObject var store: AppStore

    var sortedSessions: [ChatSession] {
        store.sessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        List {
            if sortedSessions.isEmpty {
                ContentUnavailableView(
                    "No Chats Yet",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Tap Chat on any character to start a story.")
                )
            } else {
                ForEach(sortedSessions) { session in
                    let bot = store.bots.first(where: { $0.id == session.botId })
                    NavigationLink(destination: ChatView(sessionId: session.id)) {
                        HStack(spacing: 12) {
                            AvatarCircle(data: bot?.avatarData, fallbackIcon: "person.fill", size: 52)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(bot?.name ?? "Deleted Character")
                                    .font(.headline)
                                Text(session.firstFiveWords(fallback: bot?.greeting ?? "New chat"))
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
                    store.sessions.removeAll { idsToDelete.contains($0.id) }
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
                    let isSelected = (store.activePersonaId == persona.id)
                    Button(action: { store.activePersonaId = persona.id }) {
                        HStack(spacing: 12) {
                            AvatarCircle(data: persona.avatarData, fallbackIcon: "person.crop.circle", size: 48)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(persona.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text(persona.bio)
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
                    if store.activePersonaId == nil || !store.personas.contains(where: { $0.id == store.activePersonaId }) {
                        store.activePersonaId = store.personas.first?.id
                    }
                }
            }
        }
        .navigationTitle("My Personas")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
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
                            let newP = UserPersona(name: name, bio: bio, avatarData: avatarData)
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
