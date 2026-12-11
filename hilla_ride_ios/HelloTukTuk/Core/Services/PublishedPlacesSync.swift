import FirebaseAuth
import FirebaseFirestore
import Foundation

struct PublishedPlaceRecord: Codable, Equatable {
    let id: String
    let nameAr: String
    let nameEn: String
    let keywords: [String]
    let lat: Double
    let lon: Double
    let areaId: String
}

/// Local copy of places published from the admin dashboard. Search reads this
/// file, so a later publish, edit, unpublish, or delete shows up without a
/// new App Store build.
final class PublishedPlacesStore {
    static let shared = PublishedPlacesStore()

    private let lock = NSLock()
    private var cached: [PublishedPlaceRecord] = []
    private var loaded = false
    private var storedVersion: Int?

    private init() {
        loadFromDisk()
    }

    var hasPlaces: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !cached.isEmpty
    }

    func records() -> [PublishedPlaceRecord] {
        lock.lock()
        defer { lock.unlock() }
        if !loaded { loadFromDiskLocked() }
        return cached
    }

    func storedCatalogVersion() -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if !loaded { loadFromDiskLocked() }
        return storedVersion
    }

    func replace(version: Int, records: [PublishedPlaceRecord]) {
        lock.lock()
        cached = records
        storedVersion = version
        loaded = true
        let snapshot = records
        lock.unlock()
        save(version: version, records: snapshot)
        LocalPlacesCatalog.shared.invalidate()
    }

    private func loadFromDisk() {
        lock.lock()
        loadFromDiskLocked()
        lock.unlock()
    }

    private func loadFromDiskLocked() {
        loaded = true
        guard let data = try? Data(contentsOf: Self.fileURL),
              let file = try? JSONDecoder().decode(DiskFile.self, from: data) else {
            return
        }
        cached = file.places
        storedVersion = file.version
    }

    private func save(version: Int, records: [PublishedPlaceRecord]) {
        let file = DiskFile(version: version, places: records)
        guard let data = try? JSONEncoder().encode(file) else { return }
        let url = Self.fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }

    private static var fileURL: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent("published_places.json")
    }

    private struct DiskFile: Codable {
        let version: Int
        let places: [PublishedPlaceRecord]
    }
}

@MainActor
final class PublishedPlacesSync {
    static let shared = PublishedPlacesSync()

    private var listener: ListenerRegistration?
    private var running = false
    private var queued = false
    private var gaveUp = false

    private init() {}

    func start() {
        guard Auth.auth().currentUser != nil else { return }
        guard listener == nil else {
            resume()
            return
        }
        listener = Firestore.firestore()
            .document("config/placesCatalog")
            .addSnapshotListener { snapshot, _ in
                guard let snapshot else { return }
                Task { @MainActor in
                    await PublishedPlacesSync.shared.refresh(catalog: snapshot)
                }
            }
        resume()
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    func resume() {
        gaveUp = false
        Task { await refresh(catalog: nil) }
    }

    /// Wait for the first published copy when search opens before the listener
    /// has finished. Later searches use the file already on disk.
    func ensureReady() async {
        guard Auth.auth().currentUser != nil else { return }
        if PublishedPlacesStore.shared.hasPlaces || gaveUp { return }
        await refresh(catalog: nil)
        if !PublishedPlacesStore.shared.hasPlaces {
            gaveUp = true
        }
    }

    private func refresh(catalog: DocumentSnapshot?) async {
        if running {
            queued = true
            return
        }
        running = true
        var snapshot = catalog
        repeat {
            queued = false
            await performRefresh(catalog: snapshot)
            snapshot = nil
        } while queued
        running = false
    }

    private func performRefresh(catalog: DocumentSnapshot?) async {
        guard Auth.auth().currentUser != nil else { return }
        let remote: DocumentSnapshot?
        if let catalog, catalog.exists {
            remote = catalog
        } else {
            remote = try? await Firestore.firestore().document("config/placesCatalog").getDocument()
        }
        guard let remote, let data = remote.data() else { return }
        let version = (data["version"] as? NSNumber)?.intValue ?? 0
        guard version > 0 else { return }
        if PublishedPlacesStore.shared.storedCatalogVersion() == version,
           PublishedPlacesStore.shared.hasPlaces {
            return
        }
        let rows = await fetchPublished()
        guard !rows.isEmpty else { return }
        PublishedPlacesStore.shared.replace(version: version, records: rows)
    }

    private func fetchPublished() async -> [PublishedPlaceRecord] {
        var rows: [PublishedPlaceRecord] = []
        var cursor: DocumentSnapshot?
        let db = Firestore.firestore()
        do {
            while rows.count < 8000 {
                var query: Query = db.collection("places")
                    .whereField("published", isEqualTo: true)
                    .order(by: "updatedAt")
                    .limit(to: 500)
                if let cursor {
                    query = query.start(afterDocument: cursor)
                }
                let snap = try await query.getDocuments()
                for document in snap.documents {
                    if let row = Self.row(document) {
                        rows.append(row)
                    }
                }
                if snap.documents.count < 500 { break }
                cursor = snap.documents.last
            }
        } catch {
            return []
        }
        return rows
    }

    private static func row(_ document: QueryDocumentSnapshot) -> PublishedPlaceRecord? {
        let data = document.data()
        guard (data["published"] as? Bool) == true else { return nil }
        let nameAr = (data["nameAr"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nameEn = (data["nameEn"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !nameAr.isEmpty || !nameEn.isEmpty else { return nil }
        let lat = (data["lat"] as? NSNumber)?.doubleValue ?? 0
        let lon = (data["lng"] as? NSNumber)?.doubleValue ?? 0
        guard lat != 0, lon != 0 else { return nil }
        let aliases = (data["aliases"] as? [Any])?.compactMap { $0 as? String } ?? []
        let category = (data["category"] as? String) ?? ""
        return PublishedPlaceRecord(
            id: document.documentID,
            nameAr: nameAr.isEmpty ? nameEn : nameAr,
            nameEn: nameEn.isEmpty ? nameAr : nameEn,
            keywords: [nameAr, nameEn, category] + aliases,
            lat: lat,
            lon: lon,
            areaId: (data["areaId"] as? String) ?? ""
        )
    }
}
