import Foundation

public enum TournamentDivisionCategory: String, Codable, CaseIterable, Identifiable {
    case coedNovice2v2 = "2v2 Coed Novice"
    case coedIntermediate2v2 = "2v2 Coed Intermediate"
    case coed4v4 = "4v4 Coed"
    case mensIntermediate2v2 = "2v2 Men's Intermediate"
    
    public var id: String { rawValue }
    
    public var displayName: String { rawValue }
    
    public var icon: String {
        switch self {
        case .coedNovice2v2, .coedIntermediate2v2: return "👫"
        case .coed4v4: return "🏐"
        case .mensIntermediate2v2: return "👨"
        }
    }
    
    public var genderCategory: GameGenderCategory {
        switch self {
        case .coedNovice2v2, .coedIntermediate2v2, .coed4v4: return .coed
        case .mensIntermediate2v2: return .male
        }
    }
    
    public var skillLevel: String {
        switch self {
        case .coedNovice2v2: return "Novice"
        case .coedIntermediate2v2, .mensIntermediate2v2: return "Intermediate"
        case .coed4v4: return "Open"
        }
    }
    
    public var teamSize: Int {
        switch self {
        case .coed4v4: return 4
        case .coedNovice2v2, .coedIntermediate2v2, .mensIntermediate2v2: return 2
        }
    }
    
    public var isQuads: Bool {
        self == .coed4v4
    }
    
    public var isNovice: Bool {
        self == .coedNovice2v2
    }
    
    public var maxAllowedRating: RatingTier? {
        switch self {
        case .coedNovice2v2: return .novice
        default: return nil
        }
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let exact = TournamentDivisionCategory(rawValue: raw) {
            self = exact
            return
        }
        // Backward compatibility mapping for legacy values
        switch raw {
        case "Coed Novice", "2v2 Coed Novice":
            self = .coedNovice2v2
        case "Coed Intermediate", "2v2 Coed Intermediate":
            self = .coedIntermediate2v2
        case "Men's Intermediate", "2v2 Men's Intermediate":
            self = .mensIntermediate2v2
        case "4v4 Coed", "4v4":
            self = .coed4v4
        case "Men's Novice":
            // Men's Novice deprecated -> mapped to Men's Intermediate
            self = .mensIntermediate2v2
        case "Women's Novice", "Women's Intermediate":
            // Women's divisions deprecated -> mapped to Coed Intermediate
            self = .coedIntermediate2v2
        default:
            self = .coedNovice2v2
        }
    }
}

public enum TournamentTeamFormat: String, Codable, CaseIterable, Identifiable {
    case doubles2v2 = "2v2"
    case quads4v4 = "4v4"
    
    public var id: String { rawValue }
    
    public var displayName: String {
        switch self {
        case .doubles2v2: return "2v2 Doubles"
        case .quads4v4: return "4v4 Quads"
        }
    }
    
    public var icon: String {
        switch self {
        case .doubles2v2: return "👥"
        case .quads4v4: return "🏐"
        }
    }
    
    public var teamSize: Int {
        switch self {
        case .doubles2v2: return 2
        case .quads4v4: return 4
        }
    }
}

public struct TournamentPromoCode: Identifiable, Codable, Hashable {
    public var id: UUID
    public var code: String
    public var discountType: String // "percent", "fixed", "free"
    public var discountValue: Double
    public var maxUses: Int?
    public var usedCount: Int
    public var isActive: Bool
    public var expiresAt: Date?

    public init(
        id: UUID = UUID(),
        code: String,
        discountType: String = "percent",
        discountValue: Double = 0,
        maxUses: Int? = nil,
        usedCount: Int = 0,
        isActive: Bool = true,
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.code = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.discountType = discountType
        self.discountValue = discountValue
        self.maxUses = maxUses
        self.usedCount = usedCount
        self.isActive = isActive
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case id, code, discountType, discountValue, maxUses, usedCount, isActive, expiresAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid
        } else if let str = try? container.decode(String.self, forKey: .id), let parsed = UUID(uuidString: str) {
            id = parsed
        } else {
            id = UUID()
        }
        code = ((try? container.decode(String.self, forKey: .code)) ?? "").uppercased()
        discountType = (try? container.decode(String.self, forKey: .discountType)) ?? "percent"
        discountValue = (try? container.decode(Double.self, forKey: .discountValue)) ?? 0
        maxUses = try? container.decodeIfPresent(Int.self, forKey: .maxUses)
        usedCount = (try? container.decode(Int.self, forKey: .usedCount)) ?? 0
        isActive = (try? container.decode(Bool.self, forKey: .isActive)) ?? true
        if let expDate = try? container.decodeIfPresent(Date.self, forKey: .expiresAt) {
            expiresAt = expDate
        } else if let expStr = try? container.decodeIfPresent(String.self, forKey: .expiresAt), !expStr.isEmpty {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoBasic = ISO8601DateFormatter()
            expiresAt = iso.date(from: expStr) ?? isoBasic.date(from: expStr)
        } else {
            expiresAt = nil
        }
    }

    public var isExpired: Bool {
        guard let exp = expiresAt else { return false }
        return Date() > exp
    }

    public var isMaxedOut: Bool {
        guard let maxUses = maxUses, maxUses > 0 else { return false }
        return usedCount >= maxUses
    }

    public var remainingUses: Int? {
        guard let maxUses = maxUses, maxUses > 0 else { return nil }
        return max(0, maxUses - usedCount)
    }

    public var statusLabel: String {
        if !isActive { return "Paused" }
        if isExpired { return "Expired" }
        if isMaxedOut { return "Maxed Out" }
        return "Active"
    }

    public var isAvailable: Bool {
        isActive && !code.isEmpty && !isExpired && !isMaxedOut
    }

    public func discountAmount(for baseAmount: Double) -> Double {
        guard baseAmount > 0 else { return 0 }
        switch discountType.lowercased() {
        case "free":
            return baseAmount
        case "fixed":
            return min(baseAmount, max(0, discountValue))
        default: // "percent"
            let pct = min(100, max(0, discountValue))
            return (baseAmount * pct / 100.0 * 100).rounded() / 100.0
        }
    }

    public var discountBadgeText: String {
        switch discountType.lowercased() {
        case "free": return "100% OFF (Free)"
        case "fixed": return "$\(String(format: "%.0f", discountValue)) OFF"
        default: return "\(String(format: "%.0f", discountValue))% OFF"
        }
    }
}

public struct TournamentPaymentConfig: Codable, Hashable {
    public var isPaid: Bool
    public var teamFee: Double
    public var freeAgentFee: Double
    public var earlyBirdTeamFee: Double?
    public var earlyBirdFreeAgentFee: Double?
    public var earlyBirdDeadline: Date?
    public var venmoHandle: String?
    public var zelleContact: String?
    public var cardPaymentUrl: String?
    public var paymentInstructions: String?

    public init(
        isPaid: Bool = false,
        teamFee: Double = 0,
        freeAgentFee: Double = 0,
        earlyBirdTeamFee: Double? = nil,
        earlyBirdFreeAgentFee: Double? = nil,
        earlyBirdDeadline: Date? = nil,
        venmoHandle: String? = nil,
        zelleContact: String? = nil,
        cardPaymentUrl: String? = nil,
        paymentInstructions: String? = nil
    ) {
        self.isPaid = isPaid
        self.teamFee = teamFee
        self.freeAgentFee = freeAgentFee
        self.earlyBirdTeamFee = earlyBirdTeamFee
        self.earlyBirdFreeAgentFee = earlyBirdFreeAgentFee
        self.earlyBirdDeadline = earlyBirdDeadline
        self.venmoHandle = venmoHandle
        self.zelleContact = zelleContact
        self.cardPaymentUrl = cardPaymentUrl
        self.paymentInstructions = paymentInstructions
    }

    enum CodingKeys: String, CodingKey {
        case isPaid, teamFee, freeAgentFee, earlyBirdTeamFee, earlyBirdFreeAgentFee, earlyBirdDeadline, venmoHandle, zelleContact, cardPaymentUrl, paymentInstructions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isPaid = (try? container.decode(Bool.self, forKey: .isPaid)) ?? false
        teamFee = (try? container.decode(Double.self, forKey: .teamFee)) ?? 0
        freeAgentFee = (try? container.decode(Double.self, forKey: .freeAgentFee)) ?? 0
        earlyBirdTeamFee = try? container.decodeIfPresent(Double.self, forKey: .earlyBirdTeamFee)
        earlyBirdFreeAgentFee = try? container.decodeIfPresent(Double.self, forKey: .earlyBirdFreeAgentFee)
        if let ebDate = try? container.decodeIfPresent(Date.self, forKey: .earlyBirdDeadline) {
            earlyBirdDeadline = ebDate
        } else if let ebStr = try? container.decodeIfPresent(String.self, forKey: .earlyBirdDeadline), !ebStr.isEmpty {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoBasic = ISO8601DateFormatter()
            earlyBirdDeadline = iso.date(from: ebStr) ?? isoBasic.date(from: ebStr)
        } else {
            earlyBirdDeadline = nil
        }
        venmoHandle = try? container.decodeIfPresent(String.self, forKey: .venmoHandle)
        zelleContact = try? container.decodeIfPresent(String.self, forKey: .zelleContact)
        cardPaymentUrl = try? container.decodeIfPresent(String.self, forKey: .cardPaymentUrl)
        paymentInstructions = try? container.decodeIfPresent(String.self, forKey: .paymentInstructions)
    }

    public func effectiveEarlyBirdDeadline(for tournamentDate: Date) -> Date? {
        if let explicit = earlyBirdDeadline { return explicit }
        let hasEb = (earlyBirdTeamFee ?? 0) > 0 || (earlyBirdFreeAgentFee ?? 0) > 0
        guard hasEb else { return nil }
        return Calendar.current.date(byAdding: .day, value: -14, to: tournamentDate)
    }

    public func isEarlyBirdActive(for tournamentDate: Date, now: Date = Date()) -> Bool {
        guard isPaid else { return false }
        let hasEb = (earlyBirdTeamFee ?? 0) > 0 || (earlyBirdFreeAgentFee ?? 0) > 0
        guard hasEb, let cutoff = effectiveEarlyBirdDeadline(for: tournamentDate) else { return false }
        return now <= cutoff
    }

    public func currentTeamFee(for tournamentDate: Date, now: Date = Date()) -> Double {
        if isEarlyBirdActive(for: tournamentDate, now: now), let eb = earlyBirdTeamFee, eb > 0 {
            return eb
        }
        return teamFee
    }

    public func currentFreeAgentFee(for tournamentDate: Date, now: Date = Date()) -> Double {
        if isEarlyBirdActive(for: tournamentDate, now: now), let eb = earlyBirdFreeAgentFee, eb > 0 {
            return eb
        }
        return freeAgentFee
    }

    public var cleanVenmoHandle: String? {
        guard let raw = venmoHandle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let stripped = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        let noSpaces = stripped.replacingOccurrences(of: " ", with: "")
        return noSpaces.isEmpty ? nil : noSpaces
    }

    public func venmoPayURL(amount: Double, note: String) -> URL? {
        guard let handle = cleanVenmoHandle else { return nil }
        let encodedHandle = handle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? handle
        let encodedNote = note.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let amtStr = String(format: "%.2f", max(0, amount))
        return URL(string: "venmo://paycharge?txn=pay&recipients=\(encodedHandle)&amount=\(amtStr)&note=\(encodedNote)")
    }

    public func venmoWebURL(amount: Double, note: String) -> URL? {
        guard let handle = cleanVenmoHandle else { return nil }
        let encodedHandle = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
        let encodedNote = note.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let amtStr = String(format: "%.2f", max(0, amount))
        return URL(string: "https://venmo.com/\(encodedHandle)?txn=pay&amount=\(amtStr)&note=\(encodedNote)")
    }

    public var normalizedCardURL: URL? {
        guard let raw = cardPaymentUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let urlString = raw.hasPrefix("http://") || raw.hasPrefix("https://") ? raw : "https://\(raw)"
        return URL(string: urlString)
    }

    public var hasAnyPaymentMethod: Bool {
        cleanVenmoHandle != nil ||
        !(zelleContact?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ||
        normalizedCardURL != nil
    }
}

public struct TournamentFreeAgent: Identifiable, Codable, Hashable {
    public var id: UUID
    public var playerId: UUID
    public var division: TournamentDivisionCategory
    public var notes: String
    public var registeredAt: Date
    public var paymentStatus: String
    public var paymentMethod: String?
    public var amountDue: Double
    public var amountPaid: Double
    public var discountAmount: Double
    public var promoCodeUsed: String?
    public var paymentReference: String?
    public var paidAt: Date?
    
    public init(
        id: UUID = UUID(),
        playerId: UUID,
        division: TournamentDivisionCategory,
        notes: String = "",
        registeredAt: Date = Date(),
        paymentStatus: String = "unpaid",
        paymentMethod: String? = nil,
        amountDue: Double = 0,
        amountPaid: Double = 0,
        discountAmount: Double = 0,
        promoCodeUsed: String? = nil,
        paymentReference: String? = nil,
        paidAt: Date? = nil
    ) {
        self.id = id
        self.playerId = playerId
        self.division = division
        self.notes = notes
        self.registeredAt = registeredAt
        self.paymentStatus = paymentStatus
        self.paymentMethod = paymentMethod
        self.amountDue = amountDue
        self.amountPaid = amountPaid
        self.discountAmount = discountAmount
        self.promoCodeUsed = promoCodeUsed
        self.paymentReference = paymentReference
        self.paidAt = paidAt
    }
    
    enum CodingKeys: String, CodingKey {
        case id, playerId, division, notes, registeredAt
        case paymentStatus, paymentMethod, amountDue, amountPaid, discountAmount, promoCodeUsed, paymentReference, paidAt
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? container.decode(String.self, forKey: .id) {
            id = UUID(uuidString: raw) ?? SetGame.parseUUID(from: raw) ?? UUID()
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid
        } else {
            id = UUID()
        }
        
        if let pRaw = try? container.decode(String.self, forKey: .playerId) {
            playerId = UUID(uuidString: pRaw) ?? SetGame.parseUUID(from: pRaw) ?? UUID()
        } else {
            playerId = (try? container.decode(UUID.self, forKey: .playerId)) ?? UUID()
        }
        
        division = try container.decode(TournamentDivisionCategory.self, forKey: .division)
        notes = (try? container.decode(String.self, forKey: .notes)) ?? ""
        registeredAt = (try? container.decode(Date.self, forKey: .registeredAt)) ?? Date()
        paymentStatus = (try? container.decode(String.self, forKey: .paymentStatus)) ?? "unpaid"
        paymentMethod = try? container.decodeIfPresent(String.self, forKey: .paymentMethod)
        amountDue = (try? container.decode(Double.self, forKey: .amountDue)) ?? 0
        amountPaid = (try? container.decode(Double.self, forKey: .amountPaid)) ?? 0
        discountAmount = (try? container.decode(Double.self, forKey: .discountAmount)) ?? 0
        promoCodeUsed = try? container.decodeIfPresent(String.self, forKey: .promoCodeUsed)
        paymentReference = try? container.decodeIfPresent(String.self, forKey: .paymentReference)
        paidAt = try? container.decodeIfPresent(Date.self, forKey: .paidAt)
    }
}

public struct TournamentTeam: Identifiable, Codable, Hashable {
    public var id: UUID
    public var teamName: String
    public var player1Id: UUID
    public var player2Id: UUID?
    public var player3Id: UUID?
    public var player4Id: UUID?
    public var player5Id: UUID?
    public var seed: Int?
    public var poolName: String?
    public var poolSeed: Int?
    public var division: TournamentDivisionCategory
    public var isConfirmed: Bool
    public var registeredAt: Date
    public var messages: [GameChatMessage]
    public var paymentStatus: String
    public var paymentMethod: String?
    public var amountDue: Double
    public var amountPaid: Double
    public var discountAmount: Double
    public var promoCodeUsed: String?
    public var paymentReference: String?
    public var paidAt: Date?
    
    public init(
        id: UUID = UUID(),
        teamName: String,
        player1Id: UUID,
        player2Id: UUID? = nil,
        player3Id: UUID? = nil,
        player4Id: UUID? = nil,
        player5Id: UUID? = nil,
        seed: Int? = nil,
        poolName: String? = nil,
        poolSeed: Int? = nil,
        division: TournamentDivisionCategory,
        isConfirmed: Bool = true,
        registeredAt: Date = Date(),
        messages: [GameChatMessage] = [],
        paymentStatus: String = "unpaid",
        paymentMethod: String? = nil,
        amountDue: Double = 0,
        amountPaid: Double = 0,
        discountAmount: Double = 0,
        promoCodeUsed: String? = nil,
        paymentReference: String? = nil,
        paidAt: Date? = nil
    ) {
        self.id = id
        self.teamName = teamName
        self.player1Id = player1Id
        self.player2Id = player2Id
        self.player3Id = player3Id
        self.player4Id = player4Id
        self.player5Id = player5Id
        self.seed = seed
        self.poolName = poolName
        self.poolSeed = poolSeed
        self.division = division
        self.isConfirmed = isConfirmed
        self.registeredAt = registeredAt
        self.messages = messages
        self.paymentStatus = paymentStatus
        self.paymentMethod = paymentMethod
        self.amountDue = amountDue
        self.amountPaid = amountPaid
        self.discountAmount = discountAmount
        self.promoCodeUsed = promoCodeUsed
        self.paymentReference = paymentReference
        self.paidAt = paidAt
    }
    
    enum CodingKeys: String, CodingKey {
        case id, teamName, player1Id, player2Id, player3Id, player4Id, player5Id, seed, poolName, poolSeed, division, isConfirmed, registeredAt, messages
        case paymentStatus, paymentMethod, amountDue, amountPaid, discountAmount, promoCodeUsed, paymentReference, paidAt
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? container.decode(String.self, forKey: .id) {
            id = UUID(uuidString: raw) ?? SetGame.parseUUID(from: raw) ?? UUID()
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid
        } else {
            id = UUID()
        }
        
        teamName = (try? container.decode(String.self, forKey: .teamName)) ?? "Team"
        
        if let p1Raw = try? container.decode(String.self, forKey: .player1Id) {
            player1Id = UUID(uuidString: p1Raw) ?? SetGame.parseUUID(from: p1Raw) ?? UUID()
        } else {
            player1Id = (try? container.decode(UUID.self, forKey: .player1Id)) ?? UUID()
        }
        
        if let p2Raw = try? container.decode(String.self, forKey: .player2Id) {
            player2Id = UUID(uuidString: p2Raw) ?? SetGame.parseUUID(from: p2Raw)
        } else {
            player2Id = try? container.decode(UUID.self, forKey: .player2Id)
        }
        
        if let p3Raw = try? container.decode(String.self, forKey: .player3Id) {
            player3Id = UUID(uuidString: p3Raw) ?? SetGame.parseUUID(from: p3Raw)
        } else {
            player3Id = try? container.decode(UUID.self, forKey: .player3Id)
        }
        
        if let p4Raw = try? container.decode(String.self, forKey: .player4Id) {
            player4Id = UUID(uuidString: p4Raw) ?? SetGame.parseUUID(from: p4Raw)
        } else {
            player4Id = try? container.decode(UUID.self, forKey: .player4Id)
        }
        
        if let p5Raw = try? container.decode(String.self, forKey: .player5Id) {
            player5Id = UUID(uuidString: p5Raw) ?? SetGame.parseUUID(from: p5Raw)
        } else {
            player5Id = try? container.decode(UUID.self, forKey: .player5Id)
        }
        
        seed = try container.decodeIfPresent(Int.self, forKey: .seed)
        poolName = try container.decodeIfPresent(String.self, forKey: .poolName)
        poolSeed = try container.decodeIfPresent(Int.self, forKey: .poolSeed)
        division = try container.decode(TournamentDivisionCategory.self, forKey: .division)
        isConfirmed = try container.decodeIfPresent(Bool.self, forKey: .isConfirmed) ?? true
        registeredAt = try container.decodeIfPresent(Date.self, forKey: .registeredAt) ?? Date()
        messages = (try? container.decode([GameChatMessage].self, forKey: .messages)) ?? []
        paymentStatus = (try? container.decode(String.self, forKey: .paymentStatus)) ?? "unpaid"
        paymentMethod = try? container.decodeIfPresent(String.self, forKey: .paymentMethod)
        amountDue = (try? container.decode(Double.self, forKey: .amountDue)) ?? 0
        amountPaid = (try? container.decode(Double.self, forKey: .amountPaid)) ?? 0
        discountAmount = (try? container.decode(Double.self, forKey: .discountAmount)) ?? 0
        promoCodeUsed = try? container.decodeIfPresent(String.self, forKey: .promoCodeUsed)
        paymentReference = try? container.decodeIfPresent(String.self, forKey: .paymentReference)
        paidAt = try? container.decodeIfPresent(Date.self, forKey: .paidAt)
    }
    
    public var allPlayerIds: [UUID] {
        var list: [UUID] = [player1Id]
        if let p2 = player2Id { list.append(p2) }
        if let p3 = player3Id { list.append(p3) }
        if let p4 = player4Id { list.append(p4) }
        if let p5 = player5Id { list.append(p5) }
        return list
    }
    
    public func containsPlayer(_ playerId: UUID) -> Bool {
        allPlayerIds.contains(playerId)
    }
    
    public static func formatFirstLastInit(from name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        
        if trimmed.contains("/") {
            return trimmed.components(separatedBy: "/")
                .map { formatFirstLastInit(from: $0) }
                .joined(separator: "/")
        }
        
        let parts = trimmed.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        guard parts.count > 1 else { return parts.first ?? "" }
        
        let first = parts[0]
        let second = parts[1]
        
        if let initial = second.first {
            return "\(first) \(initial.uppercased())"
        }
        return first
    }

    public func playerNamesDisplay(players: [Player]) -> String {
        let resolvedNames: [String] = allPlayerIds.compactMap { pid in
            if let p = players.first(where: { $0.id == pid }) {
                return p.displayName
            }
            return nil
        }
        
        if !resolvedNames.isEmpty {
            return resolvedNames.joined(separator: "/")
        }
        
        // Demo team name mapping fallback
        let lower = teamName.lowercased()
        if lower.contains("sandstorm") {
            return "Lauren L/Peter T"
        } else if lower.contains("spike force") {
            return "Alicia M/Emily S"
        } else if lower.contains("net ninjas") {
            return "Billy K/Harshal P"
        } else if lower.contains("ace bandits") {
            return "Lucas V/Chloe B"
        } else if lower.contains("block party") {
            return "Kai R/Taylor J"
        } else if lower.contains("sun spikers") {
            return "Maya L/Carlos G"
        } else if lower.contains("coast crushers") {
            return "Sam R/Jordan H"
        } else if lower.contains("dune diggers") {
            return "Alex M/Chris P"
        }
        
        if teamName.contains("/") {
            return TournamentTeam.formatFirstLastInit(from: teamName)
        }
        if teamName.contains("&") {
            return teamName.components(separatedBy: "&")
                .map { TournamentTeam.formatFirstLastInit(from: $0) }
                .joined(separator: "/")
        }
        
        return teamName
    }
}

public struct PoolTeamStanding: Identifiable, Hashable {
    public var id: UUID { team.id }
    public let team: TournamentTeam
    public let matchesPlayed: Int
    public let wins: Int
    public let losses: Int
    public let pointsFor: Int
    public let pointsAgainst: Int
    public var pointDifferential: Int { pointsFor - pointsAgainst }
    public var winRate: Double {
        matchesPlayed > 0 ? Double(wins) / Double(matchesPlayed) : 0.0
    }
}

public struct TournamentMatch: Identifiable, Codable, Hashable {
    public var id: UUID
    public var roundNumber: Int
    public var matchNumber: Int
    public var division: TournamentDivisionCategory
    public var courtNumber: String
    public var team1Id: UUID?
    public var team2Id: UUID?
    public var team1Score: Int?
    public var team2Score: Int?
    public var winningTeamId: UUID?
    public var isCompleted: Bool
    public var poolName: String?
    public var stage: String // "pool", "quarterfinal", "semifinal", "final", "third_place"
    public var bracketRound: Int?
    public var nextMatchId: UUID?
    public var nextMatchSlot: Int? // 1 or 2
    public var appliedStatsWinnerTeamId: UUID?
    
    public var status: String {
        if isCompleted { return "completed" }
        if team1Score != nil || team2Score != nil { return "in_progress" }
        return "scheduled"
    }
    
    public init(
        id: UUID = UUID(),
        roundNumber: Int = 1,
        matchNumber: Int = 1,
        division: TournamentDivisionCategory,
        courtNumber: String = "Court #1",
        team1Id: UUID? = nil,
        team2Id: UUID? = nil,
        team1Score: Int? = nil,
        team2Score: Int? = nil,
        winningTeamId: UUID? = nil,
        isCompleted: Bool = false,
        poolName: String? = nil,
        stage: String = "pool",
        bracketRound: Int? = nil,
        nextMatchId: UUID? = nil,
        nextMatchSlot: Int? = nil,
        appliedStatsWinnerTeamId: UUID? = nil
    ) {
        self.id = id
        self.roundNumber = roundNumber
        self.matchNumber = matchNumber
        self.division = division
        self.courtNumber = courtNumber
        self.team1Id = team1Id
        self.team2Id = team2Id
        self.team1Score = team1Score
        self.team2Score = team2Score
        self.winningTeamId = winningTeamId
        self.isCompleted = isCompleted
        self.poolName = poolName
        self.stage = stage
        self.bracketRound = bracketRound
        self.nextMatchId = nextMatchId
        self.nextMatchSlot = nextMatchSlot
        self.appliedStatsWinnerTeamId = appliedStatsWinnerTeamId
    }
    
    enum CodingKeys: String, CodingKey {
        case id, roundNumber, matchNumber, division, courtNumber, team1Id, team2Id, team1Score, team2Score, winningTeamId, isCompleted, poolName, stage, bracketRound, nextMatchId, nextMatchSlot, appliedStatsWinnerTeamId
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? container.decode(String.self, forKey: .id) {
            id = UUID(uuidString: raw) ?? SetGame.parseUUID(from: raw) ?? UUID()
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid
        } else {
            id = UUID()
        }
        
        roundNumber = (try? container.decode(Int.self, forKey: .roundNumber)) ?? 1
        matchNumber = (try? container.decode(Int.self, forKey: .matchNumber)) ?? 1
        division = try container.decode(TournamentDivisionCategory.self, forKey: .division)
        courtNumber = (try? container.decode(String.self, forKey: .courtNumber)) ?? "Court #1"
        
        if let t1Raw = try? container.decode(String.self, forKey: .team1Id) {
            team1Id = UUID(uuidString: t1Raw) ?? SetGame.parseUUID(from: t1Raw)
        } else {
            team1Id = try? container.decode(UUID.self, forKey: .team1Id)
        }
        
        if let t2Raw = try? container.decode(String.self, forKey: .team2Id) {
            team2Id = UUID(uuidString: t2Raw) ?? SetGame.parseUUID(from: t2Raw)
        } else {
            team2Id = try? container.decode(UUID.self, forKey: .team2Id)
        }
        
        team1Score = try? container.decode(Int.self, forKey: .team1Score)
        team2Score = try? container.decode(Int.self, forKey: .team2Score)
        
        if let wRaw = try? container.decode(String.self, forKey: .winningTeamId) {
            winningTeamId = UUID(uuidString: wRaw) ?? SetGame.parseUUID(from: wRaw)
        } else {
            winningTeamId = try? container.decode(UUID.self, forKey: .winningTeamId)
        }
        
        isCompleted = (try? container.decode(Bool.self, forKey: .isCompleted)) ?? false
        poolName = try? container.decode(String.self, forKey: .poolName)
        stage = (try? container.decode(String.self, forKey: .stage)) ?? "pool"
        bracketRound = try? container.decode(Int.self, forKey: .bracketRound)
        
        if let nextRaw = try? container.decode(String.self, forKey: .nextMatchId) {
            nextMatchId = UUID(uuidString: nextRaw) ?? SetGame.parseUUID(from: nextRaw)
        } else {
            nextMatchId = try? container.decode(UUID.self, forKey: .nextMatchId)
        }
        
        nextMatchSlot = try? container.decode(Int.self, forKey: .nextMatchSlot)
        
        if let appliedRaw = try? container.decode(String.self, forKey: .appliedStatsWinnerTeamId) {
            appliedStatsWinnerTeamId = UUID(uuidString: appliedRaw) ?? SetGame.parseUUID(from: appliedRaw)
        } else {
            appliedStatsWinnerTeamId = try? container.decode(UUID.self, forKey: .appliedStatsWinnerTeamId)
        }
    }
}

public enum PlayoffAdvanceMode: String, Codable, CaseIterable, Identifiable {
    case allTeams = "all_teams"
    case topTeamsOnly = "top_teams"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .allTeams: return "All Teams Advance"
        case .topTeamsOnly: return "Top 2 Teams Per Pool"
        }
    }
    
    public var description: String {
        switch self {
        case .allTeams: return "Every team advances to the single-elimination playoffs (Quarterfinals & Semifinals)."
        case .topTeamsOnly: return "Only the top 2 teams from each pool advance directly to the Semifinals (A1 vs B2, B1 vs A2)."
        }
    }
}

public struct TournamentScheduleEstimate {
    public let totalMinutes: Int
    public let poolMinutes: Int
    public let playoffMinutes: Int
    public let poolMatchCount: Int
    public let playoffMatchCount: Int
    public let roundsPool: Int
    public let roundsPlayoff: Int
    public let endTime: Date
    public let courtCount: Int
    public let advanceMode: PlayoffAdvanceMode
    
    public var formattedDuration: String {
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours == 0 {
            return "\(mins) mins"
        } else if mins == 0 {
            return "\(hours)h"
        } else {
            return "\(hours)h \(mins)m"
        }
    }
    
    public var formattedPoolDuration: String {
        let hours = poolMinutes / 60
        let mins = poolMinutes % 60
        if hours == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hours)h" }
        return "\(hours)h \(mins)m"
    }
    
    public var formattedPlayoffDuration: String {
        let hours = playoffMinutes / 60
        let mins = playoffMinutes % 60
        if hours == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hours)h" }
        return "\(hours)h \(mins)m"
    }
    
    public var formattedEndTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: endTime)
    }
}

public struct Tournament: Identifiable, Codable, Hashable {
    public var id: UUID
    public var rawId: String?
    public var title: String
    public var hostPlayerId: UUID?
    public var coHostPlayerIds: [UUID]
    public var date: Date
    public var location: String
    public var courts: [String]
    public var allowedDivisions: [TournamentDivisionCategory]
    public var maxTeamsPerDivision: Int
    public var teams: [TournamentTeam]
    public var freeAgents: [TournamentFreeAgent]
    public var matches: [TournamentMatch]
    public var status: String // "registration_open", "in_progress", "completed"
    public var notes: String
    public var createdAt: Date
    public var teamFormat: TournamentTeamFormat
    public var playoffAdvanceMode: PlayoffAdvanceMode
    public var messages: [GameChatMessage]
    public var communityId: UUID?
    public var communityName: String?
    public var isMembersOnly: Bool
    public var paymentConfig: TournamentPaymentConfig?
    public var promoCodes: [TournamentPromoCode]
    
    public init(
        id: UUID = UUID(),
        rawId: String? = nil,
        title: String,
        hostPlayerId: UUID? = nil,
        coHostPlayerIds: [UUID] = [],
        date: Date,
        location: String = "Main Beach",
        courts: [String] = ["Court #1", "Court #2", "Court #3", "Court #4"],
        allowedDivisions: [TournamentDivisionCategory] = TournamentDivisionCategory.allCases,
        maxTeamsPerDivision: Int = 8,
        teams: [TournamentTeam] = [],
        freeAgents: [TournamentFreeAgent] = [],
        matches: [TournamentMatch] = [],
        status: String = "registration_open",
        notes: String = "Standard beach rules. Rally score to 21, switch sides every 7 points.",
        createdAt: Date = Date(),
        teamFormat: TournamentTeamFormat = .doubles2v2,
        playoffAdvanceMode: PlayoffAdvanceMode = .allTeams,
        messages: [GameChatMessage] = [],
        communityId: UUID? = nil,
        communityName: String? = nil,
        isMembersOnly: Bool = false,
        paymentConfig: TournamentPaymentConfig? = nil,
        promoCodes: [TournamentPromoCode] = []
    ) {
        self.id = id
        self.rawId = rawId ?? id.uuidString
        self.title = title
        self.hostPlayerId = hostPlayerId
        self.coHostPlayerIds = coHostPlayerIds
        self.date = date
        self.location = location
        self.courts = courts
        self.allowedDivisions = allowedDivisions
        self.maxTeamsPerDivision = maxTeamsPerDivision
        self.teams = teams
        self.freeAgents = freeAgents
        self.matches = matches
        self.status = status
        self.notes = notes
        self.createdAt = createdAt
        self.teamFormat = teamFormat
        self.playoffAdvanceMode = playoffAdvanceMode
        self.messages = messages
        self.communityId = communityId
        self.communityName = communityName
        self.isMembersOnly = isMembersOnly
        self.paymentConfig = paymentConfig
        self.promoCodes = promoCodes
    }
    
    enum CodingKeys: String, CodingKey {
        case id, rawId, title, hostPlayerId, coHostPlayerIds, date, location, courts, allowedDivisions, maxTeamsPerDivision, teams, freeAgents, matches, status, notes, createdAt, teamFormat, playoffAdvanceMode, messages
        case communityId, communityName, isMembersOnly, paymentConfig, promoCodes
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? container.decode(String.self, forKey: .id) {
            rawId = raw
            id = UUID(uuidString: raw) ?? SetGame.parseUUID(from: raw) ?? UUID()
        } else if let uuid = try? container.decode(UUID.self, forKey: .id) {
            id = uuid
            rawId = uuid.uuidString
        } else {
            id = UUID()
            rawId = id.uuidString
        }
        
        title = (try? container.decode(String.self, forKey: .title)) ?? "Tournament"
        
        if let hRaw = try? container.decode(String.self, forKey: .hostPlayerId) {
            hostPlayerId = UUID(uuidString: hRaw) ?? SetGame.parseUUID(from: hRaw)
        } else {
            hostPlayerId = try? container.decode(UUID.self, forKey: .hostPlayerId)
        }
        
        if let coHosts = try? container.decode([UUID].self, forKey: .coHostPlayerIds) {
            coHostPlayerIds = coHosts
        } else if let strHosts = try? container.decode([String].self, forKey: .coHostPlayerIds) {
            coHostPlayerIds = strHosts.compactMap { UUID(uuidString: $0) ?? SetGame.parseUUID(from: $0) }
        } else {
            coHostPlayerIds = []
        }
        
        if let d = try? container.decode(Date.self, forKey: .date) {
            date = d
        } else if let dStr = try? container.decode(String.self, forKey: .date),
                  let parsed = ISO8601DateFormatter().date(from: dStr) {
            date = parsed
        } else {
            date = Date()
        }
        
        location = (try? container.decode(String.self, forKey: .location)) ?? "Main Beach"
        courts = (try? container.decode([String].self, forKey: .courts)) ?? ["Court #1", "Court #2"]
        allowedDivisions = (try? container.decode([TournamentDivisionCategory].self, forKey: .allowedDivisions)) ?? TournamentDivisionCategory.allCases
        maxTeamsPerDivision = (try? container.decode(Int.self, forKey: .maxTeamsPerDivision)) ?? 8
        teams = (try? container.decode([TournamentTeam].self, forKey: .teams)) ?? []
        freeAgents = (try? container.decode([TournamentFreeAgent].self, forKey: .freeAgents)) ?? []
        matches = (try? container.decode([TournamentMatch].self, forKey: .matches)) ?? []
        status = (try? container.decode(String.self, forKey: .status)) ?? "registration_open"
        notes = (try? container.decode(String.self, forKey: .notes)) ?? ""
        
        if let c = try? container.decode(Date.self, forKey: .createdAt) {
            createdAt = c
        } else {
            createdAt = Date()
        }
        
        let decodedFormat = try? container.decode(TournamentTeamFormat.self, forKey: .teamFormat)
        if let fmt = decodedFormat {
            if fmt == .doubles2v2 && !allowedDivisions.isEmpty && allowedDivisions.allSatisfy({ $0 == .coed4v4 }) {
                teamFormat = .quads4v4
            } else {
                teamFormat = fmt
            }
        } else {
            if !allowedDivisions.isEmpty && allowedDivisions.allSatisfy({ $0 == .coed4v4 }) {
                teamFormat = .quads4v4
            } else {
                teamFormat = .doubles2v2
            }
        }
        
        playoffAdvanceMode = (try? container.decode(PlayoffAdvanceMode.self, forKey: .playoffAdvanceMode)) ?? .allTeams
        messages = (try? container.decode([GameChatMessage].self, forKey: .messages)) ?? []
        if let cRaw = try? container.decode(String.self, forKey: .communityId) {
            communityId = UUID(uuidString: cRaw) ?? SetGame.parseUUID(from: cRaw)
        } else {
            communityId = try? container.decodeIfPresent(UUID.self, forKey: .communityId)
        }
        communityName = try? container.decodeIfPresent(String.self, forKey: .communityName)
        isMembersOnly = (try? container.decode(Bool.self, forKey: .isMembersOnly)) ?? false
        paymentConfig = try? container.decodeIfPresent(TournamentPaymentConfig.self, forKey: .paymentConfig)
        promoCodes = (try? container.decode([TournamentPromoCode].self, forKey: .promoCodes)) ?? []
    }

    public var isPaidTournament: Bool {
        guard let cfg = paymentConfig, cfg.isPaid else { return false }
        return cfg.teamFee > 0 || cfg.freeAgentFee > 0 || (cfg.earlyBirdTeamFee ?? 0) > 0 || (cfg.earlyBirdFreeAgentFee ?? 0) > 0
    }

    public func evaluatePromoCode(
        _ rawCode: String,
        baseAmount: Double,
        communityPromoCodes: [TournamentPromoCode] = []
    ) -> (promo: TournamentPromoCode?, discount: Double, finalAmount: Double, source: String?, errorMessage: String?) {
        let cleaned = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else {
            return (nil, 0, baseAmount, nil, "Please enter a promo code.")
        }

        let matched: (promo: TournamentPromoCode, source: String)? = {
            if let tPromo = promoCodes.first(where: { $0.code.uppercased() == cleaned }) {
                return (tPromo, "tournament")
            }
            if let cPromo = communityPromoCodes.first(where: { $0.code.uppercased() == cleaned }) {
                return (cPromo, "community")
            }
            return nil
        }()

        guard let found = matched else {
            return (nil, 0, baseAmount, nil, "Invalid promo code.")
        }
        let promo = found.promo
        if !promo.isActive {
            return (nil, 0, baseAmount, found.source, "Promo code is currently paused.")
        }
        if promo.isExpired {
            return (nil, 0, baseAmount, found.source, "Promo code has expired.")
        }
        if promo.isMaxedOut {
            return (nil, 0, baseAmount, found.source, "Promo code has reached its usage limit.")
        }

        let discount = promo.discountAmount(for: baseAmount)
        let finalAmount = max(0, ((baseAmount - discount) * 100).rounded() / 100.0)
        return (promo, discount, finalAmount, found.source, nil)
    }

    public func validatePromoCode(_ rawCode: String, baseAmount: Double) -> (promo: TournamentPromoCode, discount: Double, finalAmount: Double)? {
        let eval = evaluatePromoCode(rawCode, baseAmount: baseAmount)
        guard let promo = eval.promo else { return nil }
        return (promo, eval.discount, eval.finalAmount)
    }
    
    public var effectiveTeamFormat: TournamentTeamFormat {
        if teamFormat == .quads4v4 { return .quads4v4 }
        if !allowedDivisions.isEmpty && allowedDivisions.allSatisfy({ $0 == .coed4v4 }) {
            return .quads4v4
        }
        return teamFormat
    }
    
    public func isHostOrCoHost(_ playerId: UUID?) -> Bool {
        guard let pid = playerId else { return false }
        return (hostPlayerId == pid) || coHostPlayerIds.contains(pid)
    }
    
    public func coHosts(from allPlayers: [Player]) -> [Player] {
        allPlayers.filter { coHostPlayerIds.contains($0.id) }
    }
    
    public func poolMatchProgress(for division: TournamentDivisionCategory, poolName: String? = nil) -> (played: Int, total: Int, percent: Double) {
        let poolM = poolMatches(for: division, poolName: poolName)
        let total = poolM.count
        guard total > 0 else { return (0, 0, 0.0) }
        let played = poolM.filter { $0.isCompleted }.count
        let pct = Double(played) / Double(total)
        return (played, total, pct)
    }
    
    public var teamSize: Int {
        teamFormat.teamSize
    }
    
    public var isQuads: Bool {
        teamFormat == .quads4v4
    }
    
    public var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d • h:mm a"
        return formatter.string(from: date)
    }
    
    public func teams(for division: TournamentDivisionCategory) -> [TournamentTeam] {
        teams.filter { $0.division == division }
    }
    
    public func freeAgents(for division: TournamentDivisionCategory) -> [TournamentFreeAgent] {
        freeAgents.filter { $0.division == division }
    }
    
    public func matches(for division: TournamentDivisionCategory) -> [TournamentMatch] {
        matches.filter { $0.division == division }
    }
    
    public func isPlayerRegistered(_ playerId: UUID) -> Bool {
        teams.contains { $0.containsPlayer(playerId) } || freeAgents.contains { $0.playerId == playerId }
    }
    
    public func registrationStatus(for division: TournamentDivisionCategory) -> String {
        let count = teams(for: division).count
        if count >= maxTeamsPerDivision {
            return "Full (Waitlist Available)"
        }
        return "\(count)/\(maxTeamsPerDivision) Teams"
    }
    
    public var effectiveStatus: String {
        if status == "completed" {
            return "completed"
        }
        
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfTournDay = calendar.startOfDay(for: date)
        
        // If tournament was on a prior day or scheduled time + 12h has elapsed, it is completed
        if startOfTournDay < startOfToday || date.addingTimeInterval(12 * 3600) < Date() {
            return "completed"
        }
        
        // If playoff finals are completed or all matches are completed
        let finals = matches.filter { $0.stage == "final" }
        if !finals.isEmpty && finals.allSatisfy({ $0.isCompleted }) {
            return "completed"
        }
        if !matches.isEmpty && matches.allSatisfy({ $0.isCompleted }) {
            return "completed"
        }
        
        return status
    }
    
    public var isRegistrationOpen: Bool {
        effectiveStatus == "registration_open"
    }
    
    public var isInProgress: Bool {
        effectiveStatus == "in_progress"
    }
    
    public var isCompleted: Bool {
        effectiveStatus == "completed"
    }
    
    public func poolNames(for division: TournamentDivisionCategory) -> [String] {
        let divTeams = teams(for: division)
        let names = Set(divTeams.compactMap { $0.poolName })
        return names.sorted()
    }
    
    public func poolMatches(for division: TournamentDivisionCategory, poolName: String? = nil) -> [TournamentMatch] {
        matches(for: division).filter { m in
            m.stage == "pool" && (poolName == nil || m.poolName == poolName)
        }
    }
    
    public func bracketMatches(for division: TournamentDivisionCategory) -> [TournamentMatch] {
        matches(for: division).filter { m in
            m.stage != "pool"
        }
    }
    
    public func poolStandings(for division: TournamentDivisionCategory, poolName: String) -> [PoolTeamStanding] {
        let poolTeams = teams(for: division).filter { $0.poolName == poolName }
        let pMatches = matches(for: division).filter { $0.poolName == poolName && $0.stage == "pool" }
        
        var standings: [PoolTeamStanding] = poolTeams.map { team in
            var mp = 0
            var wins = 0
            var losses = 0
            var pf = 0
            var pa = 0
            
            for m in pMatches where m.isCompleted {
                if m.team1Id == team.id {
                    mp += 1
                    let s1 = m.team1Score ?? 0
                    let s2 = m.team2Score ?? 0
                    pf += s1
                    pa += s2
                    if m.winningTeamId == team.id { wins += 1 } else { losses += 1 }
                } else if m.team2Id == team.id {
                    mp += 1
                    let s1 = m.team1Score ?? 0
                    let s2 = m.team2Score ?? 0
                    pf += s2
                    pa += s1
                    if m.winningTeamId == team.id { wins += 1 } else { losses += 1 }
                }
            }
            
            return PoolTeamStanding(
                team: team,
                matchesPlayed: mp,
                wins: wins,
                losses: losses,
                pointsFor: pf,
                pointsAgainst: pa
            )
        }
        
        standings.sort { a, b in
            if a.wins != b.wins {
                return a.wins > b.wins
            }
            if a.pointDifferential != b.pointDifferential {
                return a.pointDifferential > b.pointDifferential
            }
            return a.pointsFor > b.pointsFor
        }
        
        return standings
    }
    
    // MARK: - Schedule Time & Duration Estimation
    public func estimateSchedule(
        for division: TournamentDivisionCategory? = nil,
        customAdvanceMode: PlayoffAdvanceMode? = nil,
        minutesPerMatch: Int = 30
    ) -> TournamentScheduleEstimate {
        let activeAdvanceMode = customAdvanceMode ?? playoffAdvanceMode
        let targetDiv = division ?? allowedDivisions.first ?? .coedNovice2v2
        let divTeams = teams(for: targetDiv)
        let teamCount = max(divTeams.count, 4) // minimum 4 teams benchmark
        
        let poolCount = 2
        let teamsPerPool = (teamCount + 1) / poolCount
        // Round robin in pool of n teams = n * (n - 1) / 2 matches
        let matchesPerPool = teamsPerPool * max(teamsPerPool - 1, 1) / 2
        let totalPoolMatches = matchesPerPool * poolCount
        
        // Courts allocated (default to courts array count or min 2)
        let numCourts = max(courts.count, 1)
        
        // Pool rounds: each court can run matches in parallel
        let poolRounds = Int(ceil(Double(totalPoolMatches) / Double(numCourts)))
        let poolMinutes = poolRounds * minutesPerMatch
        
        // Playoff matches & rounds
        let playoffMatchCount: Int
        let playoffRounds: Int
        
        switch activeAdvanceMode {
        case .allTeams:
            if teamCount > 4 {
                // 4 Quarterfinals + 2 Semifinals + 1 Final + 1 3rd place = 8 matches
                playoffMatchCount = 8
                // Round 1 (QF: 4 matches / courts), Round 2 (SF: 2 matches), Round 3 (Final & 3rd: 2 matches)
                let qfRounds = Int(ceil(4.0 / Double(numCourts)))
                let sfRounds = Int(ceil(2.0 / Double(numCourts)))
                let fRounds = Int(ceil(2.0 / Double(numCourts)))
                playoffRounds = qfRounds + sfRounds + fRounds
            } else {
                // 4 teams: 2 Semis + 1 Final + 1 3rd place = 4 matches
                playoffMatchCount = 4
                let sfRounds = Int(ceil(2.0 / Double(numCourts)))
                let fRounds = Int(ceil(2.0 / Double(numCourts)))
                playoffRounds = sfRounds + fRounds
            }
        case .topTeamsOnly:
            // Top 2 advance: 2 Semifinals + 1 Final + 1 3rd place = 4 matches
            playoffMatchCount = 4
            let sfRounds = Int(ceil(2.0 / Double(numCourts)))
            let fRounds = Int(ceil(2.0 / Double(numCourts)))
            playoffRounds = sfRounds + fRounds
        }
        
        let playoffMinutes = playoffRounds * minutesPerMatch
        let totalMinutes = poolMinutes + playoffMinutes
        let estimatedEnd = date.addingTimeInterval(TimeInterval(totalMinutes * 60))
        
        return TournamentScheduleEstimate(
            totalMinutes: totalMinutes,
            poolMinutes: poolMinutes,
            playoffMinutes: playoffMinutes,
            poolMatchCount: totalPoolMatches,
            playoffMatchCount: playoffMatchCount,
            roundsPool: poolRounds,
            roundsPlayoff: playoffRounds,
            endTime: estimatedEnd,
            courtCount: numCourts,
            advanceMode: activeAdvanceMode
        )
    }
}
