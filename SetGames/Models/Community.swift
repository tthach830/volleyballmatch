import Foundation

public struct Community: Identifiable, Codable, Hashable {
    public var id: UUID
    public var rawId: String?
    public var name: String
    public var tagline: String
    public var description: String
    public var homeBeach: String
    public var icon: String
    public var founderPlayerId: UUID?
    public var adminPlayerIds: [UUID]
    public var memberPlayerIds: [UUID]
    public var promoCodes: [TournamentPromoCode]
    public var createdAt: Date

    public static let noAttitudeId = UUID(uuidString: "A1B2C3D4-E5F6-47A8-9B0C-1D2E3F4A5B6C")!

    public static func defaultNoAttitude(founderId: UUID? = nil) -> Community {
        Community(
            id: noAttitudeId,
            rawId: noAttitudeId.uuidString,
            name: "No Attitude Beach Volleyball",
            tagline: "Good vibes only • Competitive & welcoming beach volleyball",
            description: "Welcome to No Attitude Beach Volleyball! Join our community to connect with local players, sign up for community tournaments, and hit the sand with good vibes only.",
            homeBeach: "Harbor Beach",
            icon: "🌴",
            founderPlayerId: founderId,
            adminPlayerIds: founderId.map { [$0] } ?? [],
            memberPlayerIds: founderId.map { [$0] } ?? [],
            createdAt: Date()
        )
    }

    public init(
        id: UUID = UUID(),
        rawId: String? = nil,
        name: String,
        tagline: String = "",
        description: String = "",
        homeBeach: String = "Harbor Beach",
        icon: String = "🌴",
        founderPlayerId: UUID? = nil,
        adminPlayerIds: [UUID] = [],
        memberPlayerIds: [UUID] = [],
        promoCodes: [TournamentPromoCode] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.rawId = rawId ?? id.uuidString
        self.name = name
        self.tagline = tagline
        self.description = description
        self.homeBeach = homeBeach
        self.icon = icon
        self.founderPlayerId = founderPlayerId
        self.adminPlayerIds = adminPlayerIds
        self.memberPlayerIds = memberPlayerIds
        self.promoCodes = promoCodes
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, rawId, name, tagline, description, homeBeach, icon
        case founderPlayerId, adminPlayerIds, memberPlayerIds, promoCodes, createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if let uuidVal = try? container.decode(UUID.self, forKey: .id) {
            id = uuidVal
            rawId = try container.decodeIfPresent(String.self, forKey: .rawId) ?? uuidVal.uuidString
        } else if let strVal = try? container.decode(String.self, forKey: .id) {
            rawId = strVal
            id = UUID(uuidString: strVal) ?? UUID()
        } else {
            id = UUID()
            rawId = id.uuidString
        }

        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Beach Volleyball Community"
        tagline = try container.decodeIfPresent(String.self, forKey: .tagline) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        homeBeach = try container.decodeIfPresent(String.self, forKey: .homeBeach) ?? "Harbor Beach"
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "🌴"
        founderPlayerId = try? container.decodeIfPresent(UUID.self, forKey: .founderPlayerId)
        adminPlayerIds = (try? container.decodeIfPresent([UUID].self, forKey: .adminPlayerIds)) ?? []
        memberPlayerIds = (try? container.decodeIfPresent([UUID].self, forKey: .memberPlayerIds)) ?? []
        promoCodes = (try? container.decodeIfPresent([TournamentPromoCode].self, forKey: .promoCodes)) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    public func isMember(playerId: UUID) -> Bool {
        memberPlayerIds.contains(playerId) || founderPlayerId == playerId || adminPlayerIds.contains(playerId)
    }

    public func isAdmin(playerId: UUID) -> Bool {
        founderPlayerId == playerId || adminPlayerIds.contains(playerId)
    }
}
