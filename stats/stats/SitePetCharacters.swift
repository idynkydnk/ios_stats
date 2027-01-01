import SwiftUI
import PhotosUI
import UIKit

struct SitePet: Decodable, Identifiable {
    let id: String
    let name: String
    let ready: Bool
    let jobId: Int
    let status: String
    let error: String?
    let playerName: String?

    func belongs(to player: String) -> Bool {
        playerName?.caseInsensitiveCompare(player) == .orderedSame
    }

    var generating: Bool { status == "pending" || status == "running" }
}

struct SitePetPromptButton: View {
    @Binding var prompt: String
    @State private var showingPets = false

    var body: some View {
        Button { showingPets = true } label: {
            Label("Pet characters", systemImage: "pawprint")
        }
        .buttonStyle(.borderless)
        .sheet(isPresented: $showingPets) {
            NavigationStack {
                SitePetCharactersView { name in
                    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    prompt = (trimmed.isEmpty ? "" : trimmed + "\n") + "Include \(name) in the picture."
                    showingPets = false
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingPets = false }
                    }
                }
            }
        }
    }
}

struct SitePetCharactersView: View {
    private let include: ((String) -> Void)?
    private let playerName: String?
    @State private var adding = false
    @State private var moving: SitePet?
    @State private var pets: [SitePet] = []
    @State private var name = ""
    @State private var picker: PhotosPickerItem?
    @State private var photo: Data?
    @State private var deleting: SitePet?
    @State private var busy = false
    @State private var error: String?
    @State private var loading = false
    @State private var revision = 0
    private let client = PythonAnywhereClient.shared

    init(playerName: String? = nil, include: ((String) -> Void)? = nil) {
        self.playerName = playerName
        self.include = include
    }

    @ViewBuilder private var status: some View {
        if loading && pets.isEmpty { ProgressView("Loading pets…") }
        if let error {
            Text(error).foregroundStyle(.red)
            Button("Refresh pets") { Task { await refresh() } }
        }
    }

    @ViewBuilder private var newPet: some View {
        TextField("Pet name", text: $name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
        PhotosPicker(selection: $picker, matching: .images) {
            HStack {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: 66, height: 72)
                }
                Label(photo == nil ? "Choose pet photo" : "Change photo", systemImage: "photo")
            }
        }
        Button(playerName == nil ? "Create pet character" : "Create and add pet") {
            guard let photo else { return }
            Task { await create(photo) }
        }
        .disabled(photo == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Text("Creating a character sends the name and photo to OpenAI. Pets in a recap or flyer can appear in shared pictures.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func profile(_ player: String) -> some View {
        SiteListSection("Pets") {
            Text("When \(player) appears in your AI recap picture, their pets join them automatically. Only you can manage these links.")
                .font(.subheadline).foregroundStyle(.secondary)
            status
            ForEach(pets.filter { $0.belongs(to: player) }) { pet in petRow(pet) }
            DisclosureGroup("Add a pet", isExpanded: $adding) {
                ForEach(pets.filter { !$0.belongs(to: player) }) { pet in
                    Button {
                        if pet.playerName != nil { moving = pet }
                        else { Task { await link(pet, to: player) } }
                    } label: {
                        Label(pet.playerName.map { "Move \(pet.name) from \($0)" } ?? "Add \(pet.name)",
                              systemImage: "pawprint")
                    }
                    .buttonStyle(.borderless)
                }
                newPet
            }
            if busy { ProgressView() }
        }
        .confirmationDialog("Move this pet to \(player)?", isPresented: Binding(
            get: { moving != nil }, set: { if !$0 { moving = nil } }
        ), titleVisibility: .visible, presenting: moving) { pet in
            Button("Move \(pet.name)") { Task { await link(pet, to: player) } }
        } message: { pet in
            Text("\(pet.name) will no longer appear automatically with \(pet.playerName ?? "the previous player").")
        }
    }

    var body: some View {
        Group {
            if let playerName {
                profile(playerName)
            } else {
                List {
                    SiteListSection("My pets") {
                        Text("Add pets to player profiles to include them in recap pictures automatically. You can also request a pet by name in any picture prompt.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        status
                        ForEach(pets) { pet in petRow(pet) }
                    }
                    SiteListSection("New character") {
                        newPet
                        if busy { ProgressView() }
                    }
                    Section { SiteAIConsentControl() }
                }
                .navigationTitle("Pet characters")
                .navigationBarTitleDisplayMode(.inline)
                .refreshable { await refresh() }
            }
        }
        .disabled(busy)
        .task { await refresh() }
        .task(id: pets.contains(where: { $0.generating })) {
            while pets.contains(where: { $0.generating }) {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if !busy { await refresh() }
            }
        }
        .onChange(of: picker) { _, item in
            guard let item else { return }
            Task { await prepare(item) }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "pet") and its photo?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { pet in
            Button("Delete pet", role: .destructive) { Task { await remove(pet) } }
        } message: { _ in
            Text("Previously shared pictures will stay the same.")
        }
    }

    private func petRow(_ pet: SitePet) -> some View {
        HStack(alignment: .top, spacing: 14) {
            SitePetPicture(pet: pet)
            VStack(alignment: .leading, spacing: 6) {
                Text(pet.name).font(.headline)
                if playerName == nil, let player = pet.playerName {
                    Text(player).font(.subheadline).foregroundStyle(.secondary)
                }
                if pet.generating {
                    Text("Creating character… You can come back later.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let error = pet.error, !error.isEmpty {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else if pet.ready {
                    Text("Ready to use").font(.caption).foregroundStyle(.secondary)
                }
                if pet.ready, let include {
                    Button("Add to picture") { include(pet.name) }.buttonStyle(.borderless)
                }
                HStack(spacing: 18) {
                    if !pet.generating {
                        Button(pet.ready ? "Remake" : "Retry") { Task { await remake(pet) } }
                    }
                    if playerName != nil {
                        Button("Remove from profile") { Task { await link(pet, to: nil) } }
                    } else {
                        Button("Delete", role: .destructive) { deleting = pet }
                    }
                }
                .buttonStyle(.borderless)
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
    }

    private func refresh() async {
        guard !loading && !busy else { return }
        loading = true
        let requestedRevision = revision
        defer { loading = false }
        do {
            let result = try await client.petCharacters()
            guard !Task.isCancelled, requestedRevision == revision else { return }
            pets = result
            error = nil
        } catch {
            if !Task.isCancelled && requestedRevision == revision { self.error = error.localizedDescription }
        }
    }

    private func prepare(_ item: PhotosPickerItem) async {
        busy = true
        photo = nil
        error = nil
        defer { busy = false; picker = nil }
        do {
            guard let original = try await item.loadTransferable(type: Data.self) else {
                throw SitePhotoUpload.Failure.unreadable
            }
            photo = try await Task.detached(priority: .userInitiated) {
                try SitePhotoUpload.jpeg(from: original)
            }.value
        } catch { self.error = error.localizedDescription }
    }

    private func create(_ data: Data) async {
        guard !busy else { return }
        revision += 1
        busy = true
        error = nil
        defer { busy = false }
        do {
            pets = try await client.createPet(name: name.trimmingCharacters(in: .whitespacesAndNewlines), photo: data, playerName: playerName)
            adding = false
            name = ""
            photo = nil
        } catch { self.error = error.localizedDescription }
    }

    private func link(_ pet: SitePet, to player: String?) async {
        guard !busy else { return }
        revision += 1
        busy = true
        error = nil
        defer { busy = false }
        do {
            pets = try await client.linkPet(id: pet.id, playerName: player)
            adding = false
        } catch { self.error = error.localizedDescription }
    }

    private func remake(_ pet: SitePet) async {
        guard !busy else { return }
        revision += 1
        busy = true
        error = nil
        defer { busy = false }
        do { pets = try await client.remakePet(id: pet.id) }
        catch { self.error = error.localizedDescription }
    }

    private func remove(_ pet: SitePet) async {
        guard !busy else { return }
        revision += 1
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await client.deletePet(id: pet.id)
            pets.removeAll { $0.id == pet.id }
        } catch { self.error = error.localizedDescription }
    }
}

private struct SitePetPicture: View {
    let pet: SitePet
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "pawprint").foregroundStyle(.secondary)
            }
        }
        .frame(width: 80, height: 106)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(pet.name)
        .task(id: "\(pet.id)-\(pet.jobId)-\(pet.status)") {
            if let data = try? await PythonAnywhereClient.shared.petPicture(id: pet.id), !Task.isCancelled {
                image = UIImage(data: data)
            }
        }
    }
}
