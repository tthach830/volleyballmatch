import Foundation
import Combine
import FirebaseFirestore

public class FirestoreService: ObservableObject {
    public static let shared = FirestoreService()
    
    private let db = Firestore.firestore()
    private var playersListener: ListenerRegistration?
    private var gamesListener: ListenerRegistration?
    private var slotsListener: ListenerRegistration?
    private var tournamentsListener: ListenerRegistration?
    private var communitiesListener: ListenerRegistration?
    
    private init() {
        let settings = FirestoreSettings()
        settings.cacheSettings = PersistentCacheSettings()
        db.settings = settings
    }
    
    deinit {
        stopListening()
    }
    
    private func sanitizeForJSON(_ value: Any) -> Any {
        if let timestamp = value as? Timestamp {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return iso.string(from: timestamp.dateValue())
        } else if let date = value as? Date {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return iso.string(from: date)
        } else if let dict = value as? [String: Any] {
            return dict.mapValues { sanitizeForJSON($0) }
        } else if let array = value as? [Any] {
            return array.map { sanitizeForJSON($0) }
        } else {
            return value
        }
    }
    private func createDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let container = try d.singleValueContainer()
            if let str = try? container.decode(String.self) {
                let isoFormatter = ISO8601DateFormatter()
                isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = isoFormatter.date(from: str) { return date }
                isoFormatter.formatOptions = [.withInternetDateTime]
                if let date = isoFormatter.date(from: str) { return date }
                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                df.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
                if let date = df.date(from: str) { return date }
                df.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
                if let date = df.date(from: str) { return date }
            }
            if let double = try? container.decode(Double.self) {
                if double > 10_000_000_000 {
                    return Date(timeIntervalSince1970: double / 1000)
                }
                return Date(timeIntervalSince1970: double)
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date format")
        }
        return decoder
    }
    
    public func startListening(
        onPlayersUpdate: @escaping ([Player]) -> Void,
        onGamesUpdate: @escaping ([SetGame]) -> Void,
        onSlotsUpdate: @escaping ([AvailabilitySlot]) -> Void,
        onTournamentsUpdate: (([Tournament]) -> Void)? = nil,
        onCommunitiesUpdate: (([Community]) -> Void)? = nil
    ) {
        // Real-time listener for Players
        playersListener = db.collection("players").addSnapshotListener { [weak self] snapshot, error in
            if let error = error {
                print("❌ [FirestoreService] playersListener error: \(error.localizedDescription)")
                return
            }
            guard let self = self, let documents = snapshot?.documents else { return }
            let decoder = self.createDecoder()
            let players: [Player] = documents.compactMap { doc in
                do {
                    let safeDict = self.sanitizeForJSON(doc.data())
                    let data = try JSONSerialization.data(withJSONObject: safeDict)
                    return try decoder.decode(Player.self, from: data)
                } catch {
                    print("⚠️ Error decoding player \(doc.documentID): \(error)")
                    return nil
                }
            }
            if !players.isEmpty {
                DispatchQueue.main.async {
                    onPlayersUpdate(players)
                }
            }
        }
        
        // Real-time listener for Set Games
        gamesListener = db.collection("games").addSnapshotListener { [weak self] snapshot, error in
            if let error = error {
                print("❌ [FirestoreService] gamesListener error: \(error.localizedDescription)")
                return
            }
            guard let self = self, let documents = snapshot?.documents else { return }
            let decoder = self.createDecoder()
            let games: [SetGame] = documents.compactMap { doc in
                do {
                    var safeDict = (self.sanitizeForJSON(doc.data()) as? [String: Any]) ?? [:]
                    if safeDict["id"] == nil {
                        safeDict["id"] = doc.documentID
                    }
                    let data = try JSONSerialization.data(withJSONObject: safeDict)
                    return try decoder.decode(SetGame.self, from: data)
                } catch {
                    print("⚠️ Error decoding game \(doc.documentID): \(error)")
                    return nil
                }
            }
            DispatchQueue.main.async {
                onGamesUpdate(games)
            }
        }
        
        // Real-time listener for Availability
        slotsListener = db.collection("availabilitySlots").addSnapshotListener { [weak self] snapshot, error in
            if let error = error {
                print("❌ [FirestoreService] slotsListener error: \(error.localizedDescription)")
                return
            }
            guard let self = self, let documents = snapshot?.documents else { return }
            let decoder = self.createDecoder()
            let slots: [AvailabilitySlot] = documents.compactMap { doc in
                do {
                    var safeDict = (self.sanitizeForJSON(doc.data()) as? [String: Any]) ?? [:]
                    if safeDict["id"] == nil {
                        safeDict["id"] = doc.documentID
                    }
                    let data = try JSONSerialization.data(withJSONObject: safeDict)
                    return try decoder.decode(AvailabilitySlot.self, from: data)
                } catch {
                    print("⚠️ Error decoding slot \(doc.documentID): \(error)")
                    return nil
                }
            }
            DispatchQueue.main.async {
                onSlotsUpdate(slots)
            }
        }
        
        // Real-time listener for Tournaments
        if let onTournamentsUpdate = onTournamentsUpdate {
            tournamentsListener = db.collection("tournaments").addSnapshotListener { [weak self] snapshot, error in
                if let error = error {
                    print("❌ [FirestoreService] tournamentsListener error: \(error.localizedDescription)")
                    return
                }
                guard let self = self, let documents = snapshot?.documents else { return }
                let decoder = self.createDecoder()
                let tournaments: [Tournament] = documents.compactMap { doc in
                    do {
                        var safeDict = (self.sanitizeForJSON(doc.data()) as? [String: Any]) ?? [:]
                        if safeDict["id"] == nil {
                            safeDict["id"] = doc.documentID
                        }
                        let data = try JSONSerialization.data(withJSONObject: safeDict)
                        return try decoder.decode(Tournament.self, from: data)
                    } catch {
                        print("⚠️ Error decoding tournament \(doc.documentID): \(error)")
                        return nil
                    }
                }
                DispatchQueue.main.async {
                    onTournamentsUpdate(tournaments)
                }
            }
        }

        // Real-time listener for Communities
        if let onCommunitiesUpdate = onCommunitiesUpdate {
            communitiesListener = db.collection("communities").addSnapshotListener { [weak self] snapshot, error in
                if let error = error {
                    print("❌ [FirestoreService] communitiesListener error: \(error.localizedDescription)")
                    return
                }
                guard let self = self, let documents = snapshot?.documents else { return }
                let decoder = self.createDecoder()
                let communities: [Community] = documents.compactMap { doc in
                    do {
                        var safeDict = (self.sanitizeForJSON(doc.data()) as? [String: Any]) ?? [:]
                        if safeDict["id"] == nil {
                            safeDict["id"] = doc.documentID
                        }
                        let data = try JSONSerialization.data(withJSONObject: safeDict)
                        return try decoder.decode(Community.self, from: data)
                    } catch {
                        print("⚠️ Error decoding community \(doc.documentID): \(error)")
                        return nil
                    }
                }
                DispatchQueue.main.async {
                    onCommunitiesUpdate(communities)
                }
            }
        }
    }
    
    public func stopListening() {
        playersListener?.remove()
        gamesListener?.remove()
        slotsListener?.remove()
        tournamentsListener?.remove()
        communitiesListener?.remove()
    }
    
    // MARK: - Save Operations to Cloud Firestore
    
    public func savePlayer(_ player: Player) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(player),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        
        db.collection("players").document(player.id.uuidString).setData(dict, merge: true)
    }
    
    public func saveDeviceToken(playerId: UUID, token: String) {
        db.collection("players").document(playerId.uuidString).setData(["deviceToken": token], merge: true)
    }
    
    public func fetchDeviceToken(for playerId: UUID, completion: @escaping (String?) -> Void) {
        db.collection("players").document(playerId.uuidString).getDocument { snapshot, _ in
            let token = snapshot?.data()?["deviceToken"] as? String
            completion(token)
        }
    }
    
    public func saveGame(_ game: SetGame) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(game),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        
        let docId = game.rawId ?? game.id.uuidString
        if dict["id"] == nil {
            dict["id"] = docId
        }
        db.collection("games").document(docId).setData(dict, merge: true) { error in
            if let error = error {
                print("❌ Error saving game \(docId) to Firestore: \(error.localizedDescription)")
            } else {
                print("✅ Successfully synced game \(docId) to Firestore")
            }
        }
    }
    
    public func deleteGame(id: UUID, rawId: String? = nil) {
        let docId = rawId ?? id.uuidString
        db.collection("games").document(docId).delete { error in
            if let error = error {
                print("Error deleting game from Firestore: \(error.localizedDescription)")
            }
        }
    }
    
    public func deletePlayer(id: UUID) {
        db.collection("players").document(id.uuidString).delete { error in
            if let error = error {
                print("Error deleting player from Firestore: \(error.localizedDescription)")
            }
        }
    }
    
    public func saveAvailabilitySlot(_ slot: AvailabilitySlot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(slot),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        
        let docId = slot.rawId ?? slot.id.uuidString
        if dict["id"] == nil {
            dict["id"] = docId
        }
        db.collection("availabilitySlots").document(docId).setData(dict, merge: true)
    }
    
    public func deleteAvailabilitySlot(id: UUID, rawId: String? = nil) {
        let docId = rawId ?? id.uuidString
        db.collection("availabilitySlots").document(docId).delete { error in
            if let error = error {
                print("Error deleting availability slot from Firestore: \(error.localizedDescription)")
            }
        }
    }
    
    public func saveTournament(_ tournament: Tournament) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(tournament),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        
        let docId = tournament.rawId ?? tournament.id.uuidString
        if dict["id"] == nil {
            dict["id"] = docId
        }
        db.collection("tournaments").document(docId).setData(dict, merge: true)
    }
    
    public func deleteTournament(id: UUID, rawId: String? = nil) {
        let docId = rawId ?? id.uuidString
        db.collection("tournaments").document(docId).delete { error in
            if let error = error {
                print("Error deleting tournament from Firestore: \(error.localizedDescription)")
            }
        }
        if let raw = rawId, raw != id.uuidString {
            db.collection("tournaments").document(id.uuidString).delete { _ in }
        }
    }

    public func saveCommunity(_ community: Community) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(community),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        let docId = community.rawId ?? community.id.uuidString
        if dict["id"] == nil {
            dict["id"] = docId
        }
        db.collection("communities").document(docId).setData(dict, merge: true)
    }

    public func deleteCommunity(id: UUID, rawId: String? = nil) {
        let docId = rawId ?? id.uuidString
        db.collection("communities").document(docId).delete { error in
            if let error = error {
                print("Error deleting community from Firestore: \(error.localizedDescription)")
            }
        }
        if let raw = rawId, raw != id.uuidString {
            db.collection("communities").document(id.uuidString).delete { _ in }
        }
    }
    
    public func seedInitialCommunityIfEmpty(initialPlayers: [Player], initialGames: [SetGame], initialSlots: [AvailabilitySlot]) {
        db.collection("players").limit(to: 1).getDocuments { [weak self] snapshot, error in
            guard let self = self else { return }
            if let count = snapshot?.documents.count, count == 0 {
                for p in initialPlayers {
                    self.savePlayer(p)
                }
            }
        }
        
        db.collection("availabilitySlots").limit(to: 1).getDocuments { [weak self] snapshot, error in
            guard let self = self else { return }
            if let count = snapshot?.documents.count, count == 0 {
                for s in initialSlots {
                    self.saveAvailabilitySlot(s)
                }
            }
        }
    }
}
