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

    init(include: ((String) -> Void)? = nil) {
        self.include = include
    }

    var body: some View {
        List {
            SiteListSection("My pets") {
                Text("Use a saved pet’s name in a recap or flyer picture prompt, like “Milo chasing the ball.” Only you can browse your pets.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if loading && pets.isEmpty { ProgressView("Loading pets…") }
                if let error {
                    Text(error).foregroundStyle(.red)
                    Button("Refresh pets") { Task { await refresh() } }
                }
                ForEach(pets) { pet in
                    petRow(pet)
                }
            }
            SiteListSection("New character") {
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
                Button("Create pet character") {
                    guard let photo else { return }
                    Task { await create(photo) }
                }
                .disabled(photo == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if busy { ProgressView() }
                Text("Creating a character sends the name and photo to OpenAI. Pets you include in recaps and flyers can appear in shared pictures.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section { SiteAIConsentControl() }
        }
        .disabled(busy)
        .navigationTitle("Pet characters")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .task(id: pets.contains(where: { $0.generating })) {
            while pets.contains(where: { $0.generating }) {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if !busy { await refresh() }
            }
        }
        .refreshable { await refresh() }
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
                if pet.generating {
                    Text("Creating character… You can come back later.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let error = pet.error, !error.isEmpty {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                if pet.ready, let include {
                    Button("Add to picture") { include(pet.name) }.buttonStyle(.borderless)
                }
                HStack(spacing: 18) {
                    if !pet.generating {
                        Button(pet.ready ? "Remake" : "Retry") { Task { await remake(pet) } }
                    }
                    Button("Delete", role: .destructive) { deleting = pet }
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
            pets = try await client.createPet(name: name.trimmingCharacters(in: .whitespacesAndNewlines), photo: data)
            name = ""
            photo = nil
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
