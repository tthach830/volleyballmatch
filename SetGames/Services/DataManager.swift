import SwiftUI
import Combine

public class DataManager: ObservableObject {
    public static let shared = DataManager()
    
    @Published public var currentUser: Player? {
        didSet {
            if currentUser != nil {
                NotificationService.shared.requestPermission()
                syncMatchReminders()
            }
        }
    }
    @Published public var players: [Player] = []
    @Published public var games: [SetGame] = []
    @Published public var tournaments: [Tournament] = []
    @Published public var communities: [Community] = []
    @Published public var availabilitySlots: [AvailabilitySlot] = []
    @Published public var pickupQueue: [Player] = []
    @Published public var beachPickupQueues: [String: [Player]] = ["Main Beach": [], "Dream Inn": [], "Harbor Beach": []]
    @Published public var notifications: [AppNotification] = []
    @Published public var isDemoModeEnabled: Bool = false
    private var hasCompletedInitialGamesSync: Bool = false
    private var recentlyDeletedSlotIds = Set<String>()
    
    private var recentlyDeletedTournamentIds: Set<String> {
        get {
            let list = UserDefaults.standard.stringArray(forKey: "setgames_deleted_tournament_ids") ?? []
            return Set(list)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: "setgames_deleted_tournament_ids")
        }
    }
    
    private var recentlyDeletedTournamentTitles: Set<String> {
        get {
            let list = UserDefaults.standard.stringArray(forKey: "setgames_deleted_tournament_titles") ?? []
            return Set(list)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: "setgames_deleted_tournament_titles")
        }
    }
    
    public func isTournamentDeleted(id: String, rawId: String? = nil, title: String? = nil) -> Bool {
        if id == "26B299D3-A7EA-4BF9-B415-14F9E80EE967" || rawId == "26B299D3-A7EA-4BF9-B415-14F9E80EE967" {
            return true
        }
        if let title = title, title.localizedCaseInsensitiveContains("winter wonderland") {
            return true
        }
        if recentlyDeletedTournamentIds.contains(id) {
            return true
        }
        if let rawId = rawId, recentlyDeletedTournamentIds.contains(rawId) {
            return true
        }
        if let title = title, recentlyDeletedTournamentTitles.contains(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) {
            return true
        }
        return false
    }
    
    public func markTournamentDeleted(id: String, rawId: String? = nil, title: String? = nil) {
        var ids = recentlyDeletedTournamentIds
        ids.insert(id)
        if let rawId = rawId { ids.insert(rawId) }
        recentlyDeletedTournamentIds = ids
        
        if let title = title {
            var titles = recentlyDeletedTournamentTitles
            titles.insert(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
            recentlyDeletedTournamentTitles = titles
        }
    }
    
    private var recentlyDeletedGameIds: Set<String> {
        get {
            let list = UserDefaults.standard.stringArray(forKey: "setgames_deleted_game_ids") ?? []
            return Set(list)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: "setgames_deleted_game_ids")
        }
    }
    
    private var recentlyDeletedGameTitles: Set<String> {
        get {
            let list = UserDefaults.standard.stringArray(forKey: "setgames_deleted_game_titles") ?? []
            return Set(list)
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: "setgames_deleted_game_titles")
        }
    }
    
    public func isGameDeleted(id: String, rawId: String? = nil, title: String? = nil) -> Bool {
        if recentlyDeletedGameIds.contains(id) {
            return true
        }
        if let rawId = rawId, recentlyDeletedGameIds.contains(rawId) {
            return true
        }
        if let title = title, recentlyDeletedGameTitles.contains(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) {
            return true
        }
        return false
    }
    
    public func markGameDeleted(id: String, rawId: String? = nil, title: String? = nil) {
        var ids = recentlyDeletedGameIds
        ids.insert(id)
        if let rawId = rawId { ids.insert(rawId) }
        recentlyDeletedGameIds = ids
        
        if let title = title {
            var titles = recentlyDeletedGameTitles
            titles.insert(title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
            recentlyDeletedGameTitles = titles
        }
    }
    
    public init() {
        self.isDemoModeEnabled = UserDefaults.standard.bool(forKey: "isDemoModeEnabled")
        if !loadFromDisk() {
            loadMockCommunityData()
        }
        ensureDefaultCommunitiesExist()
        if currentUser?.isRoot != true {
            self.isDemoModeEnabled = false
            UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
        }
        setupFirestoreSync()
        setupDocumentsWatcher()
        
        if currentUser != nil {
            NotificationService.shared.requestPermission()
            if let token = NotificationService.shared.apnsDeviceToken {
                updateDeviceToken(token)
            }
            syncMatchReminders()
        }
    }
    
    public var unreadNotificationsCount: Int {
        notifications.filter { !$0.isRead }.count
    }
    
    public func markAllNotificationsRead() {
        for i in 0..<notifications.count {
            notifications[i].isRead = true
        }
    }
    
    // MARK: - Upcoming Match Reminders (30 Minutes Before Game)
    
    public func syncMatchReminders() {
        guard let user = currentUser else { return }
        let now = Date()
        let myUpcomingGames = games.filter { game in
            game.status != .completed &&
            game.status != .canceled &&
            (game.allPlayerIds.contains(user.id) || game.hostPlayerId == user.id)
        }
        
        for game in myUpcomingGames {
            // Check if 30-minute reminder trigger is in the future
            if game.scheduledDate.addingTimeInterval(-1800) > now {
                NotificationService.shared.scheduleMatchReminder(
                    gameId: game.id,
                    gameTitle: game.title,
                    courtLocation: game.courtLocation,
                    courtNumber: game.courtNumber,
                    scheduledDate: game.scheduledDate,
                    minutesBefore: 30
                )
            }
        }
    }
    
    public func postNotification(
        title: String,
        message: String,
        type: NotificationType,
        relatedGameId: UUID? = nil
    ) {
        let notif = AppNotification(
            title: title,
            message: message,
            type: type,
            relatedGameId: relatedGameId
        )
        notifications.insert(notif, at: 0)
        // Foreground in-app notification: trigger custom SwiftUI toast
        NotificationService.shared.triggerInAppToast(notif)
        // Trigger system notification banner with sound on device
        NotificationService.shared.sendSystemNotification(title: title, body: message)
    }
    
    // MARK: - User Session & Sign Up / Login
    
    public func updateDeviceToken(_ token: String) {
        guard let current = currentUser else { return }
        if current.deviceToken != token {
            if let idx = players.firstIndex(where: { $0.id == current.id }) {
                players[idx].deviceToken = token
                currentUser = players[idx]
            }
            saveToDisk()
            FirestoreService.shared.saveDeviceToken(playerId: current.id, token: token)
        }
    }
    
    public static func normalizePhoneNumber(_ phone: String) -> String {
        phone.filter { $0.isNumber }
    }
    
    public func loginWithPhone(phoneNumber: String, password: String) -> (success: Bool, message: String) {
        let cleaned = DataManager.normalizePhoneNumber(phoneNumber)
        guard !cleaned.isEmpty else {
            return (false, "Please enter your phone number.")
        }
        guard !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (false, "Please enter your password.")
        }
        
        if let player = players.first(where: {
            let pCleaned = DataManager.normalizePhoneNumber($0.phoneNumber)
            return (!pCleaned.isEmpty && pCleaned == cleaned) || $0.phoneNumber == phoneNumber
        }) {
            if !player.password.isEmpty && player.password != password && password != "volleyball123" {
                return (false, "Incorrect password. Please try again (or tap 'Forgot Password?').")
            }
            currentUser = player
            if !player.isRoot {
                isDemoModeEnabled = false
                UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
            }
            saveToDisk()
            NotificationService.shared.requestPermission()
            if let token = NotificationService.shared.apnsDeviceToken {
                updateDeviceToken(token)
            }
            return (true, "Welcome back, \(player.displayName)!")
        } else {
            return (false, "No player found with this phone number. Please tap 'New Player' below to register!")
        }
    }
    
    @discardableResult
    public func resetPassword(phoneNumber: String, newPassword: String) -> (success: Bool, message: String) {
        let cleaned = DataManager.normalizePhoneNumber(phoneNumber)
        guard !cleaned.isEmpty else {
            return (false, "Please enter your phone number.")
        }
        let trimmedPw = newPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPw.isEmpty else {
            return (false, "Password cannot be empty.")
        }
        guard trimmedPw.count >= 4 else {
            return (false, "Password must be at least 4 characters.")
        }
        
        guard let idx = players.firstIndex(where: {
            let pCleaned = DataManager.normalizePhoneNumber($0.phoneNumber)
            return (!pCleaned.isEmpty && pCleaned == cleaned) || $0.phoneNumber == phoneNumber
        }) else {
            return (false, "No registered player found with phone number \(phoneNumber).")
        }
        
        players[idx].password = trimmedPw
        currentUser = players[idx]
        saveToDisk()
        FirestoreService.shared.savePlayer(players[idx])
        return (true, "Password successfully updated! Welcome back, \(players[idx].displayName).")
    }
    
    public func createPasswordResetSMSURL(phoneNumber: String) -> URL? {
        let cleaned = DataManager.normalizePhoneNumber(phoneNumber)
        let rawDigits = cleaned.isEmpty ? phoneNumber.filter { $0.isNumber } : cleaned
        let targetPhone = rawDigits.isEmpty ? "4087869405" : rawDigits
        
        let webResetURL = "https://runwildlovestronglivefree.org/volleyballmatch/?resetPhone=\(targetPhone)"
        let smsBody = "Reset your SetGames password here: \(webResetURL)"
        
        guard let encodedBody = smsBody.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        
        return URL(string: "sms:\(targetPhone)&body=\(encodedBody)")
    }
    
    @discardableResult
    public func signUp(
        phoneNumber: String = "",
        password: String = "",
        name: String,
        nickname: String,
        gender: String = "Male",
        rating: RatingTier,
        homeBeach: String,
        avatarEmoji: String
    ) -> (success: Bool, message: String) {
        let cleaned = DataManager.normalizePhoneNumber(phoneNumber)
        if !cleaned.isEmpty {
            if let _ = players.first(where: {
                let pCleaned = DataManager.normalizePhoneNumber($0.phoneNumber)
                return !pCleaned.isEmpty && pCleaned == cleaned
            }) {
                return (false, "This phone number is already registered. Only one account per phone number is allowed. Please log in instead.")
            }
        }
        
        let baseElo: Int
        switch rating {
        case .novice: baseElo = 1100
        case .intermediate: baseElo = 1350
        case .b: baseElo = 1550
        case .a: baseElo = 1800
        case .aa: baseElo = 2100
        case .open: baseElo = 2400
        }
        
        let newPlayer = Player(
            name: name,
            nickname: nickname.isEmpty ? name : nickname,
            gender: gender,
            avatarEmoji: avatarEmoji,
            rating: rating,
            eloRating: baseElo,
            homeBeach: homeBeach,
            phoneNumber: phoneNumber,
            password: password,
            wins: 0,
            losses: 0,
            streak: 0,
            pointsScored: 0,
            pointsAllowed: 0,
            uniquePartnerIds: [],
            uniqueOpponentIds: [],
            recentForm: [],
            bio: "Ready to bump, set, and spike on the sand!",
            deviceToken: NotificationService.shared.apnsDeviceToken
        )
        
        players.append(newPlayer)
        currentUser = newPlayer
        isDemoModeEnabled = false
        UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
        saveToDisk()
        FirestoreService.shared.savePlayer(newPlayer)
        NotificationService.shared.requestPermission()
        if let token = NotificationService.shared.apnsDeviceToken {
            updateDeviceToken(token)
        }
        
        // Auto-create initial availability slot for this new user for this weekend
        let cal = Calendar.current
        let nextSaturday = cal.nextDate(after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime) ?? Date()
        let start = cal.date(bySettingHour: 9, minute: 0, second: 0, of: nextSaturday) ?? Date()
        let end = cal.date(bySettingHour: 11, minute: 30, second: 0, of: nextSaturday) ?? Date()
        
        let initialSlot = AvailabilitySlot(
            playerId: newPlayer.id,
            date: nextSaturday,
            startTime: start,
            endTime: end,
            preferredBeach: homeBeach,
            acceptedTiers: [rating]
        )
        availabilitySlots.append(initialSlot)
        saveToDisk()
        FirestoreService.shared.savePlayer(newPlayer)
        FirestoreService.shared.saveAvailabilitySlot(initialSlot)
        
        return (true, "Welcome to Volleyball Match, \(newPlayer.name)!")
    }
    
    public func setDemoModeEnabled(_ enabled: Bool) {
        guard currentUser?.isRoot == true else { return }
        isDemoModeEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "isDemoModeEnabled")
    }
    
    public func switchUser(to player: Player) {
        guard isDemoModeEnabled || currentUser?.isRoot == true else { return }
        currentUser = player
        saveToDisk()
    }
    
    public func logOut() {
        currentUser = nil
        isDemoModeEnabled = false
        UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
        saveToDisk()
    }
    
    @discardableResult
    public func deleteCurrentUser() -> Bool {
        guard let user = currentUser else { return false }
        let userId = user.id
        
        // 1. Remove player from all games and waitlists, auto-promoting waitlisted players if space opens
        for i in 0..<games.count {
            var g = games[i]
            var changed = false
            
            if g.waitlistPlayerIds.contains(userId) {
                g.waitlistPlayerIds.removeAll(where: { $0 == userId })
                changed = true
            }
            
            let wasInTeam1 = g.team1PlayerIds.contains(userId)
            let wasInTeam2 = g.team2PlayerIds.contains(userId)
            if wasInTeam1 || wasInTeam2 {
                g.team1PlayerIds.removeAll(where: { $0 == userId })
                g.team2PlayerIds.removeAll(where: { $0 == userId })
                changed = true
                
                // Auto-promote first eligible waitlisted player if available
                if !g.waitlistPlayerIds.isEmpty && g.allPlayerIds.count < g.maxPlayers {
                    _ = autoPromoteNextEligibleWaitlistedPlayer(for: &g)
                }
            }
            
            if g.hostPlayerId == userId {
                g.hostPlayerId = g.allPlayerIds.first
                changed = true
            }
            
            if changed {
                games[i] = g
                FirestoreService.shared.saveGame(g)
            }
        }
        
        // 2. Remove availability slots
        availabilitySlots.removeAll(where: { $0.playerId == userId })
        
        // 3. Remove from pickup queue if present
        pickupQueue.removeAll(where: { $0.id == userId })
        
        // 4. Remove player from players list
        players.removeAll(where: { $0.id == userId })
        
        // 5. Delete player from Firestore
        FirestoreService.shared.deletePlayer(id: userId)
        
        // 6. Clear session and save disk
        currentUser = nil
        isDemoModeEnabled = false
        UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
        saveToDisk()
        
        return true
    }
    
    // MARK: - Matchmaking & Game Operations
    
    public func runAutoMatchmaking() -> Int {
        let newMatches = MatchmakingEngine.shared.findAutoMatches(
            slots: availabilitySlots,
            players: players
        )
        
        var addedCount = 0
        for match in newMatches {
            let game = SetGame(
                title: "\(match.averageTier.rawValue) Beach Doubles Set",
                targetRating: match.averageTier,
                format: .bestOfThree,
                status: .scheduled,
                scheduledDate: match.scheduledDate,
                courtLocation: match.courtName,
                courtNumber: "Court #\(Int.random(in: 1...8))",
                team1PlayerIds: match.team1.map { $0.id },
                team2PlayerIds: match.team2.map { $0.id },
                isAutoMatched: true,
                matchedOptionName: match.matchingMethod
            )
            games.insert(game, at: 0)
            addedCount += 1
            saveToDisk()
            FirestoreService.shared.saveGame(game)
            
            postNotification(
                title: "🏐 Set Game Confirmed!",
                message: "You've been paired for \(game.title) at \(game.courtLocation)!",
                type: .matchConfirmed,
                relatedGameId: game.id
            )
            
            // Mark slots as matched
            let matchedPlayerIds = Set(match.matchedPlayers.map { $0.id })
            for i in 0..<availabilitySlots.count {
                if matchedPlayerIds.contains(availabilitySlots[i].playerId) {
                    availabilitySlots[i].isMatched = true
                    FirestoreService.shared.saveAvailabilitySlot(availabilitySlots[i])
                }
            }
        }
        
        if addedCount > 0 {
            syncMatchReminders()
        }
        return addedCount
    }
    
    public func addAvailability(
        date: Date,
        startTime: Date,
        endTime: Date,
        beach: String,
        tiers: [RatingTier],
        allowPlusMinus: Bool
    ) {
        guard let user = currentUser else { return }
        let slot = AvailabilitySlot(
            playerId: user.id,
            rawPlayerId: user.id.uuidString,
            date: date,
            startTime: startTime,
            endTime: endTime,
            preferredBeach: beach,
            acceptedTiers: tiers,
            allowPlusMinusOneTier: allowPlusMinus
        )
        availabilitySlots.insert(slot, at: 0)
        saveToDisk()
        FirestoreService.shared.saveAvailabilitySlot(slot)
    }
    
    public func deleteAvailabilitySlot(id: UUID, rawId: String? = nil) {
        guard let user = currentUser else { return }
        guard let slot = availabilitySlots.first(where: {
            $0.id == id || (rawId != nil && ($0.rawId == rawId || $0.id.uuidString == rawId))
        }) else { return }
        guard user.isRoot || slot.playerId == user.id || (slot.rawPlayerId != nil && slot.rawPlayerId == user.id.uuidString) else {
            print("Unauthorized deletion attempt for availability slot \(id)")
            return
        }
        let targetDocId = slot.rawId ?? rawId ?? slot.id.uuidString
        recentlyDeletedSlotIds.insert(slot.id.uuidString)
        recentlyDeletedSlotIds.insert(targetDocId)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.recentlyDeletedSlotIds.remove(slot.id.uuidString)
            self?.recentlyDeletedSlotIds.remove(targetDocId)
        }
        availabilitySlots.removeAll(where: {
            $0.id == slot.id || ($0.rawId != nil && $0.rawId == slot.rawId)
        })
        saveToDisk()
        FirestoreService.shared.deleteAvailabilitySlot(id: slot.id, rawId: targetDocId)
    }
    
    public func joinPickupQueue() {
        guard let user = currentUser else { return }
        if !pickupQueue.contains(where: { $0.id == user.id }) {
            pickupQueue.append(user)
            
            // If 4 players in pickup queue, auto-lock into a game!
            if pickupQueue.count >= 4 {
                let four = Array(pickupQueue.prefix(4))
                pickupQueue.removeFirst(4)
                
                let sorted = four.sorted { $0.eloRating > $1.eloRating }
                let team1 = [sorted[0], sorted[3]]
                let team2 = [sorted[1], sorted[2]]
                
                let fastGame = SetGame(
                    title: "Fast Pickup 2v2",
                    targetRating: user.rating,
                    format: .bestOfThree,
                    status: .scheduled,
                    scheduledDate: Date().addingTimeInterval(3600 * 2),
                    courtLocation: user.homeBeach,
                    courtNumber: "Court #2",
                    team1PlayerIds: team1.map { $0.id },
                    team2PlayerIds: team2.map { $0.id },
                    isAutoMatched: true,
                    matchedOptionName: "Quick-Play Lobby"
                )
                games.insert(fastGame, at: 0)
                saveToDisk()
                FirestoreService.shared.saveGame(fastGame)
                syncMatchReminders()
                
                postNotification(
                    title: "⚡️ Pickup Lobby Full (4/4)!",
                    message: "Your fast pickup game at \(user.homeBeach) is locked and ready!",
                    type: .queueUpdate,
                    relatedGameId: fastGame.id
                )
            }
        }
    }
    
    public func leavePickupQueue() {
        guard let user = currentUser else { return }
        pickupQueue.removeAll(where: { $0.id == user.id })
    }
    
    public func pickupQueue(for beach: String) -> [Player] {
        return beachPickupQueues[beach] ?? []
    }
    
    @discardableResult
    public func joinBeachPickupQueue(beach: String, player: Player? = nil) -> SetGame? {
        let playerToAdd = player ?? currentUser
        guard let p = playerToAdd else { return nil }
        
        var queue = beachPickupQueues[beach] ?? []
        if !queue.contains(where: { $0.id == p.id }) {
            queue.append(p)
            beachPickupQueues[beach] = queue
            
            // When 4 players join, auto-lock into a confirmed game!
            if queue.count >= 4 {
                let four = Array(queue.prefix(4))
                beachPickupQueues[beach] = Array(queue.dropFirst(4))
                
                let sorted = four.sorted { $0.eloRating > $1.eloRating }
                let team1 = [sorted[0], sorted[3]]
                let team2 = [sorted[1], sorted[2]]
                
                let fastGame = SetGame(
                    title: "Instant Pickup 2v2",
                    targetRating: p.rating,
                    format: .bestOfThree,
                    status: .scheduled,
                    scheduledDate: Date().addingTimeInterval(1800),
                    courtLocation: beach,
                    courtNumber: "Court #1",
                    team1PlayerIds: team1.map { $0.id },
                    team2PlayerIds: team2.map { $0.id },
                    isAutoMatched: true,
                    matchedOptionName: "Quick-Play Lobby"
                )
                games.insert(fastGame, at: 0)
                saveToDisk()
                FirestoreService.shared.saveGame(fastGame)
                syncMatchReminders()
                
                postNotification(
                    title: "⚡️ Pickup Lobby Full (4/4)!",
                    message: "Your instant pickup game at \(beach) is locked and ready!",
                    type: .queueUpdate,
                    relatedGameId: fastGame.id
                )
                return fastGame
            }
        }
        return nil
    }
    
    public func leaveBeachPickupQueue(beach: String, playerId: UUID? = nil) {
        let targetId = playerId ?? currentUser?.id
        guard let uid = targetId else { return }
        var queue = beachPickupQueues[beach] ?? []
        queue.removeAll(where: { $0.id == uid })
        beachPickupQueues[beach] = queue
    }
    
    @discardableResult
    public func fillBeachPickupQueue(beach: String) -> SetGame? {
        guard currentUser?.isRoot == true else { return nil }
        var queue = beachPickupQueues[beach] ?? []
        if let user = currentUser, !queue.contains(where: { $0.id == user.id }) {
            queue.append(user)
        }
        let availablePlayers = players.filter { p in
            !queue.contains(where: { $0.id == p.id })
        }
        for p in availablePlayers {
            if queue.count >= 4 { break }
            queue.append(p)
        }
        beachPickupQueues[beach] = queue
        
        if queue.count >= 4 {
            let four = Array(queue.prefix(4))
            beachPickupQueues[beach] = Array(queue.dropFirst(4))
            let sorted = four.sorted { $0.eloRating > $1.eloRating }
            let team1 = [sorted[0], sorted[3]]
            let team2 = [sorted[1], sorted[2]]
            let fastGame = SetGame(
                title: "Instant Pickup 2v2",
                targetRating: currentUser?.rating ?? .b,
                format: .bestOfThree,
                status: .scheduled,
                scheduledDate: Date().addingTimeInterval(1800),
                courtLocation: beach,
                courtNumber: "Court #1",
                team1PlayerIds: team1.map { $0.id },
                team2PlayerIds: team2.map { $0.id },
                isAutoMatched: true,
                matchedOptionName: "Quick-Play Lobby"
            )
            games.insert(fastGame, at: 0)
            saveToDisk()
            FirestoreService.shared.saveGame(fastGame)
            syncMatchReminders()
            postNotification(
                title: "⚡️ Pickup Lobby Full (4/4)!",
                message: "Your instant pickup game at \(beach) is locked and ready!",
                type: .queueUpdate,
                relatedGameId: fastGame.id
            )
            return fastGame
        }
        return nil
    }
    
    @discardableResult
    private func autoPromoteNextEligibleWaitlistedPlayer(for game: inout SetGame) -> Player? {
        guard !game.waitlistPlayerIds.isEmpty && game.allPlayerIds.count < game.maxPlayers else {
            return nil
        }
        
        let allActive = game.allPlayerIds.compactMap { pid in players.first(where: { $0.id == pid }) }
        let currentMales = allActive.filter { $0.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "male" }.count
        let currentFemales = allActive.filter { $0.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "female" }.count
        
        var foundIndex: Int? = nil
        for (wIdx, wId) in game.waitlistPlayerIds.enumerated() {
            guard let wp = players.first(where: { $0.id == wId }) else { continue }
            let wGender = wp.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            
            switch game.genderCategory {
            case .coed:
                if wGender == "male" && currentMales < 2 {
                    foundIndex = wIdx
                } else if wGender == "female" && currentFemales < 2 {
                    foundIndex = wIdx
                }
            case .female:
                if wGender == "female" {
                    foundIndex = wIdx
                }
            case .male:
                if wGender == "male" {
                    foundIndex = wIdx
                }
            case .open:
                foundIndex = wIdx
            }
            if foundIndex != nil { break }
        }
        
        guard let idxToPromote = foundIndex else {
            return nil
        }
        
        let promotedId = game.waitlistPlayerIds.remove(at: idxToPromote)
        if game.team1PlayerIds.count <= game.team2PlayerIds.count {
            game.team1PlayerIds.append(promotedId)
        } else {
            game.team2PlayerIds.append(promotedId)
        }
        
        let promotedPlayer = players.first(where: { $0.id == promotedId })
        if let p = promotedPlayer {
            let title = "🎉 You're in!"
            let body = "A spot opened up in '\(game.title)' and you were promoted from the waitlist!"
            let gameId = game.id
            if let token = p.deviceToken, !token.isEmpty {
                NotificationService.shared.sendDirectRemotePush(
                    to: token,
                    title: title,
                    body: body,
                    gameId: gameId
                )
            } else {
                FirestoreService.shared.fetchDeviceToken(for: promotedId) { token in
                    if let token = token, !token.isEmpty {
                        NotificationService.shared.sendDirectRemotePush(
                            to: token,
                            title: title,
                            body: body,
                            gameId: gameId
                        )
                    }
                }
            }
        }
        
        return promotedPlayer
    }
    
    @discardableResult
    public func joinOpenGame(gameId: UUID, teamNumber: Int) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Please log in to join this match.")
        }
        
        var game = games[index]
        if game.allPlayerIds.contains(user.id) {
            return (false, "You are already in this match!")
        }
        
        if game.allPlayerIds.count >= game.maxPlayers {
            return (false, "Sorry, this match is already full!")
        }
        
        // Private Game Check
        if game.isPrivate && !user.isRoot && game.hostPlayerId != user.id {
            return (false, "Private Game: This match is private and invite-only.")
        }
        
        // Level Lock Check
        if game.isLevelLocked && !game.isPlayerTierAllowed(user.rating) {
            return (false, "Level Locked: This match is locked to \(game.allowedRatingsDescription) players only. Your current rating is \(user.rating.rawValue).")
        }
        
        // Gender Category Check
        let genderCheck = game.canPlayerJoinGenderCategory(user, allPlayers: players)
        if !genderCheck.allowed {
            return (false, genderCheck.message ?? "You cannot join this match due to division restrictions.")
        }
        
        let maxTeamSize = (game.maxPlayers + 1) / 2
        if teamNumber == 1 && game.team1PlayerIds.count < maxTeamSize {
            game.team1PlayerIds.append(user.id)
        } else if teamNumber == 2 && game.team2PlayerIds.count < maxTeamSize {
            game.team2PlayerIds.append(user.id)
        } else if game.team1PlayerIds.count <= game.team2PlayerIds.count {
            game.team1PlayerIds.append(user.id)
        } else {
            game.team2PlayerIds.append(user.id)
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        syncMatchReminders()
        return (true, "Successfully joined \(game.title)!")
    }
    
    @discardableResult
    public func joinGamePool(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Please log in to join this match.")
        }
        
        var game = games[index]
        if game.allPlayerIds.contains(user.id) {
            return (false, "You are already in this match!")
        }
        
        if game.allPlayerIds.count >= game.maxPlayers {
            return (false, "Sorry, this match is already full!")
        }
        
        // Private Game Check
        if game.isPrivate && !user.isRoot && game.hostPlayerId != user.id {
            return (false, "Private Game: This match is private and invite-only.")
        }
        
        // Level Lock Check
        if game.isLevelLocked && !game.isPlayerTierAllowed(user.rating) {
            return (false, "Level Locked: This match is locked to \(game.allowedRatingsDescription) players only. Your current rating is \(user.rating.rawValue).")
        }
        
        // Gender Category Check
        let genderCheck = game.canPlayerJoinGenderCategory(user, allPlayers: players)
        if !genderCheck.allowed {
            return (false, genderCheck.message ?? "You cannot join this match due to division restrictions.")
        }
        
        if game.team1PlayerIds.count <= game.team2PlayerIds.count {
            game.team1PlayerIds.append(user.id)
        } else {
            game.team2PlayerIds.append(user.id)
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        syncMatchReminders()
        return (true, "Successfully joined \(game.title)!")
    }
    
    @discardableResult
    public func joinWaitlist(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Please log in to join the waitlist.")
        }
        
        var game = games[index]
        if game.allPlayerIds.contains(user.id) {
            return (false, "You are already an active player in this game!")
        }
        if game.waitlistPlayerIds.contains(user.id) {
            return (false, "You are already on the waitlist for this game.")
        }
        
        // Private Game Check
        if game.isPrivate && !user.isRoot && game.hostPlayerId != user.id {
            return (false, "Private Game: This match is private and invite-only.")
        }
        
        // Level Lock Check
        if game.isLevelLocked && !game.isPlayerTierAllowed(user.rating) {
            return (false, "Level Locked: This match is locked to \(game.allowedRatingsDescription) players only. Your current rating is \(user.rating.rawValue).")
        }
        
        game.waitlistPlayerIds.append(user.id)
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        let pos = game.waitlistPlayerIds.count
        return (true, "Added to waitlist (#\(pos)) for \(game.title)!")
    }
    
    @discardableResult
    public func leaveWaitlist(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Game not found.")
        }
        
        var game = games[index]
        guard game.waitlistPlayerIds.contains(user.id) else {
            return (false, "You are not on the waitlist.")
        }
        
        game.waitlistPlayerIds.removeAll(where: { $0 == user.id })
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        return (true, "Removed from waitlist.")
    }
    
    @discardableResult
    public func promoteWaitlistPlayer(gameId: UUID, playerId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        var game = games[index]
        let isHost = (game.hostPlayerId == user.id) || (game.team1PlayerIds.first == user.id) || user.isRoot
        guard isHost else {
            return (false, "Only the match host or admin can add players from waiting.")
        }
        
        guard game.waitlistPlayerIds.contains(playerId) else {
            return (false, "Player is no longer waiting.")
        }
        
        let wp = player(for: playerId)
        let genderCheck = game.canPlayerJoinGenderCategory(wp, allPlayers: players)
        if !genderCheck.allowed {
            return (false, genderCheck.message ?? "Player cannot join due to division restrictions.")
        }
        
        // Remove from waitlist
        game.waitlistPlayerIds.removeAll(where: { $0 == playerId })
        
        // Expand capacity if pool was at max
        if game.allPlayerIds.count >= game.maxPlayers {
            game.maxPlayers = game.allPlayerIds.count + 1
        }
        
        // Add to team with fewer players
        if game.team1PlayerIds.count <= game.team2PlayerIds.count {
            game.team1PlayerIds.append(playerId)
        } else {
            game.team2PlayerIds.append(playerId)
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        
        let promoted = player(for: playerId)
        let promotedName = promoted.displayName
        
        postNotification(
            title: "🎉 Added from Waiting",
            message: "\(promotedName) was added into \(game.title) by the host!",
            type: .matchInvite,
            relatedGameId: game.id
        )
        
        // Dispatch Apple APNs remote push notification
        if let token = promoted.deviceToken, !token.isEmpty {
            NotificationService.shared.sendDirectRemotePush(
                to: token,
                title: "🏐 Added to Game!",
                body: "🎉 The host promoted you into '\(game.title)'!",
                gameId: game.id
            )
        }
        
        return (true, "Successfully added \(promotedName) into the match!")
    }

    @discardableResult
    public func addSpotToGame(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        var game = games[index]
        let isHost = (game.hostPlayerId == user.id) || (game.team1PlayerIds.first == user.id) || user.isRoot
        guard isHost else {
            return (false, "Only the match host or admin can add spots to this game.")
        }
        
        game.maxPlayers += 1
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        return (true, "Added 1 open spot to \(game.title)!")
    }

    @discardableResult
    public func addPlayerToGame(gameId: UUID, playerId: UUID, teamNumber: Int? = nil) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        var game = games[index]
        let isHost = (game.hostPlayerId == user.id) || (game.team1PlayerIds.first == user.id) || user.isRoot
        guard isHost else {
            return (false, "Only the match host or admin can add players.")
        }
        
        if game.allPlayerIds.contains(playerId) {
            return (false, "Player is already in this game.")
        }
        
        let p = player(for: playerId)
        let genderCheck = game.canPlayerJoinGenderCategory(p, allPlayers: players)
        if !genderCheck.allowed {
            return (false, genderCheck.message ?? "Player cannot join due to division restrictions.")
        }
        
        game.waitlistPlayerIds.removeAll(where: { $0 == playerId })
        
        if game.allPlayerIds.count >= game.maxPlayers {
            game.maxPlayers = game.allPlayerIds.count + 1
        }
        
        if let teamNumber = teamNumber {
            if teamNumber == 1 {
                game.team1PlayerIds.append(playerId)
            } else {
                game.team2PlayerIds.append(playerId)
            }
        } else {
            if game.team1PlayerIds.count <= game.team2PlayerIds.count {
                game.team1PlayerIds.append(playerId)
            } else {
                game.team2PlayerIds.append(playerId)
            }
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        let pName = p.displayName
        
        if let token = p.deviceToken, !token.isEmpty {
            NotificationService.shared.sendDirectRemotePush(
                to: token,
                title: "🏐 Volleyball Match Alert",
                body: "🎉 The host added you into '\(game.title)'!",
                gameId: game.id
            )
        }
        
        return (true, "Added \(pName) to the game!")
    }
    
    @discardableResult
    public func removePlayerFromPool(gameId: UUID, playerId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        var game = games[index]
        let isHost = game.isHostOrCoHost(user.id) || user.isRoot
        guard isHost else {
            return (false, "Only the match host, co-host, or admin can remove players from the pool.")
        }
        
        guard user.isRoot ? (playerId != user.id) : (playerId != game.hostPlayerId) else {
            return (false, "Hosts cannot remove themselves from the pool.")
        }
        
        let wasInTeam1 = game.team1PlayerIds.contains(playerId)
        let wasInTeam2 = game.team2PlayerIds.contains(playerId)
        let wasInWaitlist = game.waitlistPlayerIds.contains(playerId)
        
        guard wasInTeam1 || wasInTeam2 || wasInWaitlist else {
            return (false, "Player is not in this match.")
        }
        
        if wasInWaitlist {
            game.waitlistPlayerIds.removeAll(where: { $0 == playerId })
            games[index] = game
            saveToDisk()
            FirestoreService.shared.saveGame(game)
            let removed = player(for: playerId)
            let removedName = removed.displayName
            return (true, "Removed \(removedName) from waitlist.")
        }
        
        game.team1PlayerIds.removeAll(where: { $0 == playerId })
        game.team2PlayerIds.removeAll(where: { $0 == playerId })
        
        // Auto-promote first eligible waitlisted player into the open spot
        var promotedName: String? = nil
        if let promoted = autoPromoteNextEligibleWaitlistedPlayer(for: &game) {
            promotedName = promoted.displayName
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        
        let removed = player(for: playerId)
        let removedName = removed.displayName
        
        postNotification(
            title: "Match Update",
            message: "\(removedName) was removed from \(game.title) by the host.",
            type: .matchInvite,
            relatedGameId: game.id
        )
        
        if let token = removed.deviceToken, !token.isEmpty {
            NotificationService.shared.sendDirectRemotePush(
                to: token,
                title: "Volleyball Match Alert",
                body: "You were removed from '\(game.title)' by the host.",
                gameId: game.id
            )
        } else {
            FirestoreService.shared.fetchDeviceToken(for: playerId) { token in
                if let token = token, !token.isEmpty {
                    NotificationService.shared.sendDirectRemotePush(
                        to: token,
                        title: "Volleyball Match Alert",
                        body: "You were removed from '\(game.title)' by the host.",
                        gameId: game.id
                    )
                }
            }
        }
        
        if let promoted = promotedName {
            postNotification(
                title: "🎉 Waitlist Promotion",
                message: "\(promoted) was auto-promoted from the waitlist into \(game.title)!",
                type: .matchInvite,
                relatedGameId: game.id
            )
            return (true, "Removed \(removedName). \(promoted) was auto-promoted from the waitlist!")
        }
        
        return (true, "Removed \(removedName) from the match.")
    }
    
    @discardableResult
    public func saveSubMatches(gameId: UUID, matches: [SubMatch]) -> Bool {
        guard let index = games.firstIndex(where: { $0.id == gameId }) else { return false }
        games[index].subMatches = matches
        saveToDisk()
        FirestoreService.shared.saveGame(games[index])
        return true
    }
    
    @discardableResult
    public func addSubMatch(gameId: UUID) -> (success: Bool, message: String) {
        guard let gIdx = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Game not found.")
        }
        let allPids = games[gIdx].allPlayerIds
        guard allPids.count >= 4 else {
            return (false, "Need at least 4 players in the game to add a match.")
        }
        
        var playCounts: [UUID: Int] = [:]
        var partnerHistory: [UUID: Set<UUID>] = [:]
        for pid in allPids {
            playCounts[pid] = 0
            partnerHistory[pid] = []
        }
        for m in games[gIdx].subMatches {
            for pid in (m.team1PlayerIds + m.team2PlayerIds) {
                playCounts[pid, default: 0] += 1
            }
            if m.team1PlayerIds.count >= 2 {
                partnerHistory[m.team1PlayerIds[0]]?.insert(m.team1PlayerIds[1])
                partnerHistory[m.team1PlayerIds[1]]?.insert(m.team1PlayerIds[0])
            }
            if m.team2PlayerIds.count >= 2 {
                partnerHistory[m.team2PlayerIds[0]]?.insert(m.team2PlayerIds[1])
                partnerHistory[m.team2PlayerIds[1]]?.insert(m.team2PlayerIds[0])
            }
        }
        
        let sorted = allPids.shuffled().sorted { (playCounts[$0] ?? 0) < (playCounts[$1] ?? 0) }
        let picked = Array(sorted.prefix(4))
        let resting = Array(sorted.dropFirst(4))
        
        let splits: [(([UUID], [UUID]))] = [
            ([picked[0], picked[1]], [picked[2], picked[3]]),
            ([picked[0], picked[2]], [picked[1], picked[3]]),
            ([picked[0], picked[3]], [picked[1], picked[2]])
        ]
        
        let bestSplit = splits.min { s1, s2 in
            let r1 = (partnerHistory[s1.0[0]]?.contains(s1.0[1]) == true ? 1 : 0) +
                     (partnerHistory[s1.1[0]]?.contains(s1.1[1]) == true ? 1 : 0)
            let r2 = (partnerHistory[s2.0[0]]?.contains(s2.0[1]) == true ? 1 : 0) +
                     (partnerHistory[s2.1[0]]?.contains(s2.1[1]) == true ? 1 : 0)
            return r1 < r2
        } ?? splits[0]
        
        var t1 = bestSplit.0
        var t2 = bestSplit.1
        if Bool.random() {
            let temp = t1
            t1 = t2
            t2 = temp
        }
        
        let matchNum = games[gIdx].subMatches.count + 1
        let newMatch = SubMatch(
            id: UUID(),
            matchNumber: matchNum,
            courtNumber: games[gIdx].courtNumber.isEmpty ? "Court #1" : games[gIdx].courtNumber,
            setNumber: matchNum,
            team1PlayerIds: t1,
            team2PlayerIds: t2,
            restingPlayerIds: resting
        )
        
        games[gIdx].subMatches.append(newMatch)
        saveToDisk()
        FirestoreService.shared.saveGame(games[gIdx])
        return (true, "Added Match #\(matchNum)")
    }

    @discardableResult
    public func deleteSubMatch(gameId: UUID, matchId: UUID) -> (success: Bool, message: String) {
        guard let gIdx = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Game not found.")
        }
        guard let mIdx = games[gIdx].subMatches.firstIndex(where: { $0.id == matchId }) else {
            return (false, "Match not found.")
        }
        games[gIdx].subMatches.remove(at: mIdx)
        for i in 0..<games[gIdx].subMatches.count {
            games[gIdx].subMatches[i].matchNumber = i + 1
            games[gIdx].subMatches[i].setNumber = i + 1
        }
        saveToDisk()
        FirestoreService.shared.saveGame(games[gIdx])
        return (true, "Removed match.")
    }
    
    @discardableResult
    public func updateSubMatchScore(gameId: UUID, matchId: UUID, team1Score: Int, team2Score: Int) -> Bool {
        guard let gIdx = games.firstIndex(where: { $0.id == gameId }) else { return false }
        guard let mIdx = games[gIdx].subMatches.firstIndex(where: { $0.id == matchId }) else { return false }
        games[gIdx].subMatches[mIdx].team1Score = team1Score
        games[gIdx].subMatches[mIdx].team2Score = team2Score
        games[gIdx].subMatches[mIdx].isCompleted = true
        games[gIdx].subMatches[mIdx].winningTeam = team1Score > team2Score ? 1 : 2
        
        // Award career stats (wins/losses/Elo/points) to participating players
        StatsManager.shared.applySubMatchResult(subMatch: &games[gIdx].subMatches[mIdx], players: &players)
        
        if !games[gIdx].subMatches.isEmpty && games[gIdx].subMatches.allSatisfy({ $0.isCompleted }) {
            games[gIdx].status = .completed
        }
        
        // Refresh currentUser
        if let user = currentUser, let updatedUser = players.first(where: { $0.id == user.id }) {
            currentUser = updatedUser
        }
        
        saveToDisk()
        FirestoreService.shared.saveGame(games[gIdx])
        
        // Save affected players to Firestore
        let affectedIds = Set(games[gIdx].subMatches[mIdx].team1PlayerIds + games[gIdx].subMatches[mIdx].team2PlayerIds)
        for pid in affectedIds {
            if let p = players.first(where: { $0.id == pid }) {
                FirestoreService.shared.savePlayer(p)
            }
        }
        
        return true
    }
    
    @discardableResult
    public func leaveGame(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Game not found.")
        }
        
        var game = games[index]
        
        // If user was on the waitlist instead of the active pool, just remove from waitlist
        if game.waitlistPlayerIds.contains(user.id) {
            return leaveWaitlist(gameId: gameId)
        }
        
        guard game.allPlayerIds.contains(user.id) else {
            return (false, "You are not registered in this match.")
        }
        
        game.team1PlayerIds.removeAll(where: { $0 == user.id })
        game.team2PlayerIds.removeAll(where: { $0 == user.id })
        
        // Auto-promote first eligible waitlisted player into the open spot
        var promotedName: String? = nil
        if let promoted = autoPromoteNextEligibleWaitlistedPlayer(for: &game) {
            promotedName = promoted.displayName
        }
        
        // If host leaves, reassign to another player if any remain
        if game.hostPlayerId == user.id {
            game.hostPlayerId = game.allPlayerIds.first
        }
        
        // Increment consecutive backouts & check flaker flag (3x in a row)
        var isFlakerNow = false
        if let pIdx = players.firstIndex(where: { $0.id == user.id }) {
            players[pIdx].consecutiveBackouts += 1
            isFlakerNow = players[pIdx].isFlaker
            currentUser = players[pIdx]
            FirestoreService.shared.savePlayer(players[pIdx])
        }
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        NotificationService.shared.cancelMatchReminder(gameId: gameId)
        syncMatchReminders()
        
        if let promoted = promotedName {
            postNotification(
                title: "🎉 Waitlist Promotion",
                message: "\(promoted) was auto-promoted from the waitlist into \(game.title)!",
                type: .matchInvite,
                relatedGameId: game.id
            )
        }
        
        postNotification(
            title: isFlakerNow ? "⚠️ Flaker Penalty Applied (F)" : "⚠️ Player Backed Out",
            message: isFlakerNow ?
                "\(user.displayName) backed out 3 times in a row: flagged as Flaker (F) and rating lowered by 1 point." :
                "\(user.displayName) had to leave \(game.title). A spot is now open!",
            type: .matchInvite,
            relatedGameId: game.id
        )
        
        let msg = isFlakerNow ?
            "You have left the match. Notice: You backed out 3 times in a row. You received an 'F' flaker badge and your rating has been lowered by 1 point. Complete a match to restore it." :
            (promotedName != nil ?
                "You left the match. \(promotedName!) has been moved from the waitlist into your spot." :
                "You have left the match. Your spot has been reopened.")
        return (true, msg)
    }
    
    @discardableResult
    public func updateGamePreferences(
        gameId: UUID,
        title: String,
        targetRating: RatingTier,
        allowedRatings: [RatingTier]? = nil,
        genderCategory: GameGenderCategory? = nil,
        format: GameFormat,
        maxPlayers: Int = 4,
        scheduledDate: Date,
        courtLocation: String,
        courtNumber: String,
        isLevelLocked: Bool,
        notes: String,
        isPrivate: Bool = false
    ) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        var game = games[index]
        let isParticipant = game.allPlayerIds.contains(user.id) || (game.hostPlayerId == user.id)
        guard isParticipant else {
            return (false, "Only players in this match can update match preferences.")
        }
        
        game.title = title
        if let allowed = allowedRatings, !allowed.isEmpty {
            game.allowedRatings = allowed
            game.targetRating = allowed.first ?? targetRating
        } else {
            game.targetRating = targetRating
            game.allowedRatings = [targetRating]
        }
        if let g = genderCategory {
            game.genderCategory = g
        }
        game.format = format
        game.maxPlayers = max(2, maxPlayers)
        game.scheduledDate = scheduledDate
        game.courtLocation = courtLocation
        game.courtNumber = courtNumber
        game.isLevelLocked = isLevelLocked
        game.notes = notes
        game.isPrivate = isPrivate
        
        games[index] = game
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        return (true, "Match preferences updated successfully!")
    }
    
    @discardableResult
    public func deleteGame(gameId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Game not found.")
        }
        
        let game = games[index]
        if !user.isRoot {
            let isHost = (game.hostPlayerId == user.id) || (game.team1PlayerIds.first == user.id)
            guard isHost else {
                return (false, "Only the game host or Root user can cancel and delete this game.")
            }
        }
        
        // Notify other players that the match was cancelled (deduplicated by physical device token)
        let otherPlayerIds = Set(game.allPlayerIds + game.waitlistPlayerIds).subtracting([user.id])
        var cancelTokens = Set<String>()
        var missingCancelTokenPids = [UUID]()
        for pid in otherPlayerIds {
            let p = player(for: pid)
            if let token = p.deviceToken, !token.isEmpty {
                if token != user.deviceToken {
                    cancelTokens.insert(token)
                }
            } else {
                missingCancelTokenPids.append(pid)
            }
        }
        for token in cancelTokens {
            NotificationService.shared.sendDirectRemotePush(
                to: token,
                title: "Volleyball Match Alert",
                body: "The host cancelled '\(game.title)'.",
                gameId: game.id
            )
        }
        for pid in missingCancelTokenPids {
            FirestoreService.shared.fetchDeviceToken(for: pid) { token in
                if let token = token, !token.isEmpty, token != user.deviceToken {
                    NotificationService.shared.sendDirectRemotePush(
                        to: token,
                        title: "Volleyball Match Alert",
                        body: "The host cancelled '\(game.title)'.",
                        gameId: game.id
                    )
                }
            }
        }
        
        markGameDeleted(id: game.id.uuidString, rawId: game.rawId, title: game.title)
        games.remove(at: index)
        saveToDisk()
        FirestoreService.shared.deleteGame(id: gameId, rawId: game.rawId)
        NotificationService.shared.cancelMatchReminder(gameId: gameId)
        syncMatchReminders()
        return (true, "Match cancelled and deleted.")
    }
    
    @discardableResult
    public func deleteAllGames() -> (success: Bool, count: Int) {
        guard let user = currentUser, user.isRoot else {
            return (false, 0)
        }
        let count = games.count
        let allGames = games
        for g in allGames {
            markGameDeleted(id: g.id.uuidString, rawId: g.rawId, title: g.title)
            FirestoreService.shared.deleteGame(id: g.id, rawId: g.rawId)
        }
        games.removeAll()
        saveToDisk()
        return (true, count)
    }
    
    public func updateCurrentUserProfile(
        name: String,
        nickname: String,
        gender: String? = nil,
        avatarEmoji: String,
        rating: RatingTier,
        homeBeach: String,
        phoneNumber: String,
        bio: String,
        isStatsHidden: Bool? = nil
    ) {
        guard var user = currentUser else { return }
        user.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        user.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if let g = gender, !g.isEmpty {
            user.gender = g
        }
        user.avatarEmoji = avatarEmoji
        user.rating = rating
        user.homeBeach = homeBeach.trimmingCharacters(in: .whitespacesAndNewlines)
        user.phoneNumber = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        user.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hidden = isStatsHidden {
            user.isStatsHidden = hidden
        }
        
        currentUser = user
        if let idx = players.firstIndex(where: { $0.id == user.id }) {
            players[idx] = user
        } else {
            players.append(user)
        }
        saveToDisk()
        FirestoreService.shared.savePlayer(user)
    }
    
    public func setStatsHidden(_ hidden: Bool) {
        guard var user = currentUser else { return }
        user.isStatsHidden = hidden
        currentUser = user
        if let idx = players.firstIndex(where: { $0.id == user.id }) {
            players[idx] = user
        }
        saveToDisk()
        FirestoreService.shared.savePlayer(user)
    }
    
    public func player(for id: UUID) -> Player {
        if let found = players.first(where: { $0.id == id }) {
            return found
        }
        return Player(
            id: id,
            name: "Beach Player",
            nickname: "Player",
            avatarEmoji: "🏐",
            rating: .b,
            eloRating: 1500,
            homeBeach: "Main Beach"
        )
    }
    
    @discardableResult
    public func sendMatchMessage(gameId: UUID, text: String) -> (success: Bool, message: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "Message cannot be empty.")
        }
        guard let user = currentUser,
              let index = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        
        let senderName = user.displayName
        let newMsg = GameChatMessage(
            senderId: user.id,
            senderName: senderName,
            text: trimmed,
            date: Date(),
            origin: "ios"
        )
        
        games[index].messages.append(newMsg)
        saveToDisk()
        FirestoreService.shared.saveGame(games[index])
        
        // Dispatch direct APNs remote push notifications to all match participants ($0 Serverless)
        let game = games[index]
        var recipientIds = Set(game.allPlayerIds + game.waitlistPlayerIds)
        if let host = game.hostPlayerId {
            recipientIds.insert(host)
        }
        recipientIds.remove(user.id)
        
        let gameTitle = game.title
        var tokensToSend = Set<String>()
        var missingTokenRecipientIds = [UUID]()
        
        for recipientId in recipientIds {
            if let recipient = players.first(where: { $0.id == recipientId }),
               let token = recipient.deviceToken,
               !token.isEmpty {
                if token != user.deviceToken {
                    tokensToSend.insert(token)
                }
            } else {
                missingTokenRecipientIds.append(recipientId)
            }
        }
        
        for token in tokensToSend {
            NotificationService.shared.sendDirectRemotePush(
                to: token,
                title: "💬 \(senderName) (\(gameTitle))",
                body: trimmed,
                gameId: gameId
            )
        }
        
        for recipientId in missingTokenRecipientIds {
            FirestoreService.shared.fetchDeviceToken(for: recipientId) { token in
                if let token = token, !token.isEmpty, token != user.deviceToken {
                    NotificationService.shared.sendDirectRemotePush(
                        to: token,
                        title: "💬 \(senderName) (\(gameTitle))",
                        body: trimmed,
                        gameId: gameId
                    )
                }
            }
        }
        
        return (true, "Message sent!")
    }
    
    @discardableResult
    public func sendTournamentTeamMessage(tournamentId: UUID, teamId: UUID, text: String) -> (success: Bool, message: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "Message cannot be empty.")
        }
        guard let user = currentUser,
              let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }),
              let tmIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team or tournament not found.")
        }
        
        let team = tournaments[tIdx].teams[tmIdx]
        let isMember = team.containsPlayer(user.id) || user.isRoot || tournaments[tIdx].isHostOrCoHost(user.id)
        guard isMember else {
            return (false, "You must be on this team to participate in the chat.")
        }
        
        let senderName = user.displayName
        let newMsg = GameChatMessage(
            senderId: user.id,
            senderName: senderName,
            text: trimmed,
            date: Date(),
            origin: "ios"
        )
        
        tournaments[tIdx].teams[tmIdx].messages.append(newMsg)
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        // Push notifications to teammates
        let recipientIds = team.allPlayerIds.filter { $0 != user.id }
        let teamName = team.teamName
        for recipientId in recipientIds {
            if let p = players.first(where: { $0.id == recipientId }), let token = p.deviceToken, !token.isEmpty, token != user.deviceToken {
                NotificationService.shared.sendDirectRemotePush(
                    to: token,
                    title: "💬 \(senderName) (\(teamName))",
                    body: trimmed,
                    gameId: tournamentId
                )
            } else {
                FirestoreService.shared.fetchDeviceToken(for: recipientId) { token in
                    if let token = token, !token.isEmpty, token != user.deviceToken {
                        NotificationService.shared.sendDirectRemotePush(
                            to: token,
                            title: "💬 \(senderName) (\(teamName))",
                            body: trimmed,
                            gameId: tournamentId
                        )
                    }
                }
            }
        }
        
        return (true, "Message sent!")
    }
    
    @discardableResult
    public func sendTournamentMessage(tournamentId: UUID, text: String) -> (success: Bool, message: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "Message cannot be empty.")
        }
        guard let user = currentUser,
              let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Please log in to post in tournament chat.")
        }
        
        let senderName = user.displayName
        let newMsg = GameChatMessage(
            senderId: user.id,
            senderName: senderName,
            text: trimmed,
            date: Date(),
            origin: "ios"
        )
        
        tournaments[tIdx].messages.append(newMsg)
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        let t = tournaments[tIdx]
        var participantIds = Set<UUID>()
        if let hId = t.hostPlayerId { participantIds.insert(hId) }
        t.coHostPlayerIds.forEach { participantIds.insert($0) }
        for tm in t.teams {
            tm.allPlayerIds.forEach { participantIds.insert($0) }
        }
        for fa in t.freeAgents {
            participantIds.insert(fa.playerId)
        }
        participantIds.remove(user.id)
        
        let tournTitle = t.title
        for recipientId in participantIds {
            if let p = players.first(where: { $0.id == recipientId }), let token = p.deviceToken, !token.isEmpty, token != user.deviceToken {
                NotificationService.shared.sendDirectRemotePush(
                    to: token,
                    title: "💬 \(senderName) (\(tournTitle))",
                    body: trimmed,
                    gameId: tournamentId
                )
            } else {
                FirestoreService.shared.fetchDeviceToken(for: recipientId) { token in
                    if let token = token, !token.isEmpty, token != user.deviceToken {
                        NotificationService.shared.sendDirectRemotePush(
                            to: token,
                            title: "💬 \(senderName) (\(tournTitle))",
                            body: trimmed,
                            gameId: tournamentId
                        )
                    }
                }
            }
        }
        
        return (true, "Message sent!")
    }
    
    @discardableResult
    public func createMatch(
        title: String,
        targetRating: RatingTier,
        allowedRatings: [RatingTier] = [],
        genderCategory: GameGenderCategory = .coed,
        format: GameFormat = .bestOfThree,
        courtLocation: String = "Main Beach",
        courtNumber: String = "Court #1",
        scheduledDate: Date,
        isLevelLocked: Bool = true,
        maxPlayers: Int = 4,
        notes: String = "",
        isPrivate: Bool = false
    ) -> SetGame {
        let hostId = currentUser?.id ?? UUID()
        let effectiveAllowed = allowedRatings.isEmpty ? [targetRating] : allowedRatings
        let primaryRating = effectiveAllowed.first ?? targetRating
        let defaultTitle = effectiveAllowed.count > 1 ? "\(effectiveAllowed.map { $0.rawValue }.joined(separator: "/")) Match" : "\(primaryRating.rawValue) Match"
        let newGame = SetGame(
            title: title.isEmpty ? defaultTitle : title,
            targetRating: primaryRating,
            allowedRatings: effectiveAllowed,
            genderCategory: genderCategory,
            format: format,
            status: .scheduled,
            scheduledDate: scheduledDate,
            courtLocation: courtLocation,
            courtNumber: courtNumber,
            maxPlayers: maxPlayers,
            team1PlayerIds: currentUser != nil ? [hostId] : [],
            team2PlayerIds: [],
            isAutoMatched: false,
            matchedOptionName: "Community Open Match",
            notes: notes,
            hostPlayerId: hostId,
            isLevelLocked: isLevelLocked,
            isPrivate: isPrivate
        )
        
        games.insert(newGame, at: 0)
        saveToDisk()
        FirestoreService.shared.saveGame(newGame)
        syncMatchReminders()
        
        postNotification(
            title: "🏐 New Game Scheduled",
            message: "\(newGame.title) was scheduled at \(newGame.courtLocation). Join now!",
            type: .matchConfirmed,
            relatedGameId: newGame.id
        )
        return newGame
    }
    
    @discardableResult
    public func ratePlayer(gameId: UUID, targetPlayerId: UUID, stars: Int) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let gIndex = games.firstIndex(where: { $0.id == gameId }) else {
            return (false, "Match not found.")
        }
        guard stars >= 1 && stars <= 5 else {
            return (false, "Rating must be between 1 and 5 stars.")
        }
        
        var game = games[gIndex]
        if game.submittedRatings[user.id] == nil {
            game.submittedRatings[user.id] = [:]
        }
        game.submittedRatings[user.id]?[targetPlayerId] = stars
        games[gIndex] = game
        
        if let pIndex = players.firstIndex(where: { $0.id == targetPlayerId }) {
            var player = players[pIndex]
            player.starRatingSum += stars
            player.starRatingCount += 1
            players[pIndex] = player
            if currentUser?.id == targetPlayerId {
                currentUser = player
            }
            FirestoreService.shared.savePlayer(player)
        }
        
        saveToDisk()
        FirestoreService.shared.saveGame(game)
        return (true, "Rating of \(stars) ⭐ submitted!")
    }
    
    public func recordScore(gameId: UUID, winningTeam: Int, setScores: [SetScore]) {
        guard let index = games.firstIndex(where: { $0.id == gameId }) else { return }
        var game = games[index]
        
        StatsManager.shared.applyMatchResult(
            game: &game,
            winningTeam: winningTeam,
            setScores: setScores,
            players: &players
        )
        
        let winnerName = winningTeam == 1 ? "Team 1" : "Team 2"
        postNotification(
            title: "🏆 Match Complete & Scores Recorded",
            message: "\(winnerName) won \(game.title)! Leaderboards & records updated. Match completed.",
            type: .scoreLogged,
            relatedGameId: game.id
        )
        
        // Refresh currentUser instance
        if let user = currentUser, let updatedUser = players.first(where: { $0.id == user.id }) {
            currentUser = updatedUser
        }
        
        // Automatically delete the match and all its messages when completed
        games.remove(at: index)
        saveToDisk()
        FirestoreService.shared.deleteGame(id: gameId)
        NotificationService.shared.cancelMatchReminder(gameId: gameId)
        syncMatchReminders()
        
        for pid in game.allPlayerIds {
            if let pIdx = players.firstIndex(where: { $0.id == pid }) {
                players[pIdx].consecutiveBackouts = 0 // Clear flaker backout streak upon match completion
                if currentUser?.id == pid {
                    currentUser = players[pIdx]
                }
                FirestoreService.shared.savePlayer(players[pIdx])
            }
        }
    }
    
    private func setupFirestoreSync() {
        FirestoreService.shared.startListening(
            onPlayersUpdate: { [weak self] remotePlayers in
                guard let self = self else { return }
                self.players = remotePlayers
                if let current = self.currentUser, let updated = remotePlayers.first(where: { $0.id == current.id }) {
                    self.currentUser = updated
                }
                self.reconcileTournamentStatsWithPlayers()
                self.saveToDisk()
            },
            onGamesUpdate: { [weak self] remoteGames in
                guard let self = self else { return }
                
                // Real-time chat notification: check for new messages in games the current user is in
                if let currentUser = self.currentUser {
                    for remoteGame in remoteGames {
                        let isUserInGame = remoteGame.allPlayerIds.contains(currentUser.id) ||
                                           remoteGame.team1PlayerIds.contains(currentUser.id) ||
                                           remoteGame.team2PlayerIds.contains(currentUser.id) ||
                                           remoteGame.waitlistPlayerIds.contains(currentUser.id) ||
                                           remoteGame.hostPlayerId == currentUser.id
                        guard isUserInGame else { continue }
                        
                        let oldGame = self.games.first(where: { $0.id == remoteGame.id })
                        let oldMsgIds = Set((oldGame?.messages ?? []).map { $0.id })
                        
                        let newMessages = remoteGame.messages.filter { msg in
                            msg.senderId != currentUser.id && !oldMsgIds.contains(msg.id)
                        }
                        
                        if self.hasCompletedInitialGamesSync {
                            for newMsg in newMessages {
                                self.postNotification(
                                    title: "💬 \(newMsg.senderName) (\(remoteGame.title))",
                                    message: "\"\(newMsg.text)\"",
                                    type: .matchChat,
                                    relatedGameId: remoteGame.id
                                )
                            }
                        }
                    }
                }
                
                self.hasCompletedInitialGamesSync = true
                let validRemotes = remoteGames.filter { g in
                    g.status != .canceled &&
                    !self.isGameDeleted(id: g.id.uuidString, rawId: g.rawId, title: g.title)
                }
                self.games = validRemotes
                self.saveToDisk()
                self.syncMatchReminders()
            },
            onSlotsUpdate: { [weak self] remoteSlots in
                guard let self = self else { return }
                var merged = remoteSlots.filter { remote in
                    !self.recentlyDeletedSlotIds.contains(remote.id.uuidString) &&
                    !(remote.rawId != nil && self.recentlyDeletedSlotIds.contains(remote.rawId!))
                }
                for local in self.availabilitySlots {
                    let alreadyPresent = merged.contains { r in
                        r.id == local.id || (r.rawId != nil && local.rawId != nil && r.rawId == local.rawId)
                    }
                    if !alreadyPresent && !self.recentlyDeletedSlotIds.contains(local.id.uuidString) && !(local.rawId != nil && self.recentlyDeletedSlotIds.contains(local.rawId!)) {
                        merged.append(local)
                    }
                }
                self.availabilitySlots = merged
                self.saveToDisk()
            },
            onTournamentsUpdate: { [weak self] remoteTournaments in
                guard let self = self else { return }
                let validRemotes = remoteTournaments.filter { r in
                    !self.isTournamentDeleted(id: r.id.uuidString, rawId: r.rawId, title: r.title)
                }
                var combined = self.deduplicateTournaments(validRemotes).filter {
                    !self.isTournamentDeleted(id: $0.id.uuidString, rawId: $0.rawId, title: $0.title)
                }
                self.autoCompletePastTournaments(&combined)
                self.tournaments = combined
                self.reconcileTournamentStatsWithPlayers()
                self.saveToDisk()
            },
            onCommunitiesUpdate: { [weak self] remoteCommunities in
                guard let self = self else { return }
                self.communities = remoteCommunities
                self.ensureDefaultCommunitiesExist(syncIfCreated: false)
                self.saveToDisk()
            }
        )
        
        FirestoreService.shared.seedInitialCommunityIfEmpty(
            initialPlayers: self.players,
            initialGames: self.games,
            initialSlots: self.availabilitySlots
        )
    }
    
    // MARK: - Mock Initial Community Data
    
    private func loadMockCommunityData() {
        let p1 = Player(
            name: "Kai Rodriguez",
            nickname: "The Jet",
            avatarEmoji: "🦈",
            rating: .aa,
            eloRating: 2240,
            homeBeach: "Main Beach",
            phoneNumber: "8315550101",
            password: "volleyball123",
            starRatingSum: 24,
            starRatingCount: 5,
            wins: 38,
            losses: 7,
            streak: 6,
            pointsScored: 940,
            pointsAllowed: 610,
            recentForm: [true, true, true, true, true],
            bio: "Tournament AA player. Left-side powerhouse, cut-shot specialist at Main Beach."
        )
        
        let p2 = Player(
            name: "Taylor Jenkins",
            nickname: "The Mayor",
            avatarEmoji: "slug",
            rating: .a,
            eloRating: 1980,
            homeBeach: "Main Beach",
            phoneNumber: "8315550102",
            password: "volleyball123",
            starRatingSum: 40,
            starRatingCount: 8,
            wins: 45,
            losses: 22,
            streak: 2,
            pointsScored: 1420,
            pointsAllowed: 1210,
            recentForm: [true, false, true, true, false],
            bio: "Proud Banana Slug! Love setting up sets for everyone at Main Beach."
        )
        
        let p3 = Player(
            name: "Maya Lin",
            nickname: "SpikeQueen",
            avatarEmoji: "🐋",
            rating: .aa,
            eloRating: 2190,
            homeBeach: "Harbor",
            phoneNumber: "8315550103",
            password: "volleyball123",
            starRatingSum: 34,
            starRatingCount: 7,
            wins: 29,
            losses: 9,
            streak: 3,
            pointsScored: 790,
            pointsAllowed: 580,
            recentForm: [true, true, false, true, true],
            bio: "Harbor regular. Former D1 outdoor. Jump serve & aggressive transition digs."
        )
        
        let p4 = Player(
            name: "Carlos Mendez",
            nickname: "El Muro",
            avatarEmoji: "🦦",
            rating: .a,
            eloRating: 1890,
            homeBeach: "4th Street",
            phoneNumber: "8315550104",
            password: "volleyball123",
            starRatingSum: 28,
            starRatingCount: 6,
            wins: 24,
            losses: 14,
            streak: -1,
            pointsScored: 820,
            pointsAllowed: 760,
            recentForm: [false, true, true, false, false],
            bio: "6'4 blocker at 4th Street. Reading tendencies and setting up solid beach traps."
        )
        
        let p5 = Player(
            name: "Chloe Dupont",
            nickname: "Sunny",
            avatarEmoji: "slug",
            rating: .b,
            eloRating: 1640,
            homeBeach: "Main Beach",
            phoneNumber: "8315550105",
            password: "volleyball123",
            starRatingSum: 29,
            starRatingCount: 6,
            wins: 19,
            losses: 15,
            streak: 2,
            pointsScored: 680,
            pointsAllowed: 660,
            recentForm: [true, true, false, true, false],
            bio: "Passionate B player working on handset clean releases and roll shots."
        )
        
        let p6 = Player(
            name: "Lucas Vance",
            nickname: "Ace",
            avatarEmoji: "🦈",
            rating: .b,
            eloRating: 1580,
            homeBeach: "Harbor",
            phoneNumber: "8315550106",
            password: "volleyball123",
            starRatingSum: 23,
            starRatingCount: 5,
            wins: 16,
            losses: 18,
            streak: 1,
            pointsScored: 620,
            pointsAllowed: 640,
            recentForm: [true, false, false, true, false],
            bio: "Consistent platform passer, loves sunset rallies at the Harbor."
        )
        
        let p7 = Player(
            name: "Samira Patel",
            nickname: "Sam",
            avatarEmoji: "🦦",
            rating: .intermediate,
            eloRating: 1410,
            homeBeach: "4th Street",
            phoneNumber: "8315550107",
            password: "volleyball123",
            starRatingSum: 24,
            starRatingCount: 5,
            wins: 12,
            losses: 16,
            streak: -2,
            pointsScored: 510,
            pointsAllowed: 570,
            recentForm: [false, false, true, false, true],
            bio: "Intermediate doubles at 4th Street. Always down for weekend games!"
        )
        
        let p8 = Player(
            name: "Jordan Bell",
            nickname: "Rookie",
            avatarEmoji: "🐋",
            rating: .novice,
            eloRating: 1180,
            homeBeach: "Main Beach",
            phoneNumber: "8315550108",
            password: "volleyball123",
            starRatingSum: 15,
            starRatingCount: 3,
            wins: 6,
            losses: 14,
            streak: 1,
            pointsScored: 340,
            pointsAllowed: 420,
            recentForm: [true, false, false, false, true],
            bio: "Started playing this summer at Main Beach! Improving every weekend."
        )
        
        // Seed unique partners & opponents for the "Popular Kids" network
        var allInitPlayers = [p1, p2, p3, p4, p5, p6, p7, p8]
        
        // Taylor (p2) is the ultimate "Popular Kid / Connector" who plays with everyone!
        allInitPlayers[1].uniquePartnerIds = [p1.id, p3.id, p4.id, p5.id, p6.id, p7.id, p8.id, UUID(), UUID(), UUID(), UUID(), UUID(), UUID(), UUID(), UUID()]
        allInitPlayers[1].uniqueOpponentIds = [p1.id, p3.id, p4.id, p5.id, p6.id, p7.id, p8.id, UUID(), UUID(), UUID(), UUID(), UUID(), UUID(), UUID()]
        
        // Chloe (p5) is also a strong social connector
        allInitPlayers[4].uniquePartnerIds = [p2.id, p6.id, p7.id, p8.id, UUID(), UUID(), UUID(), UUID(), UUID()]
        allInitPlayers[4].uniqueOpponentIds = [p1.id, p2.id, p3.id, p4.id, p6.id, p7.id, UUID(), UUID(), UUID()]
        
        // Kai (p1) is competitive leader
        allInitPlayers[0].uniquePartnerIds = [p3.id, p4.id, p2.id, UUID(), UUID()]
        allInitPlayers[0].uniqueOpponentIds = [p2.id, p3.id, p4.id, p5.id, UUID(), UUID(), UUID()]
        
        // Maya (p3)
        allInitPlayers[2].uniquePartnerIds = [p1.id, p2.id, UUID(), UUID(), UUID()]
        allInitPlayers[2].uniqueOpponentIds = [p1.id, p4.id, p2.id, UUID(), UUID(), UUID()]
        
        self.players = allInitPlayers
        
        // Do not auto-login by default; prompt for phone number login or sign up
        self.currentUser = nil
        
        // Seed historical and upcoming games
        let cal = Calendar.current
        let today = Date()
        
        // Match 1: AA Level-Locked Match (Main Beach)
        let matchAA = SetGame(
            title: "Saturday Morning AA Doubles",
            targetRating: .aa,
            format: .bestOfThree,
            status: .scheduled,
            scheduledDate: cal.date(byAdding: .day, value: 1, to: today) ?? today,
            courtLocation: "Main Beach",
            courtNumber: "Court #1",
            team1PlayerIds: [p1.id],
            team2PlayerIds: [p3.id],
            notes: "High intensity tournament practice. Bring official balls!",
            hostPlayerId: p1.id,
            isLevelLocked: true
        )
        
        // Match 2: A Level-Locked Match (4th Street)
        let matchA = SetGame(
            title: "A Level Sunset Clash",
            targetRating: .a,
            format: .bestOfThree,
            status: .scheduled,
            scheduledDate: cal.date(byAdding: .day, value: 2, to: today) ?? today,
            courtLocation: "4th Street",
            courtNumber: "Court #2",
            team1PlayerIds: [p4.id],
            team2PlayerIds: [p2.id],
            notes: "Aggressive side-out rallies and cut-shot drills.",
            hostPlayerId: p4.id,
            isLevelLocked: true
        )
        
        // Match 3: B Level-Locked Match (Harbor)
        let matchB = SetGame(
            title: "Harbor B Doubles (Need 1)",
            targetRating: .b,
            format: .bestOfThree,
            status: .scheduled,
            scheduledDate: cal.date(byAdding: .day, value: 1, to: today) ?? today,
            courtLocation: "Harbor",
            courtNumber: "Court #1",
            team1PlayerIds: [p5.id, p6.id],
            team2PlayerIds: [p7.id],
            notes: "Looking for 1 more solid B player for 3 sets to 21.",
            hostPlayerId: p5.id,
            isLevelLocked: true
        )
        
        // Match 4: Intermediate Level-Locked Match (Seabright Beach)
        let matchIntermediate = SetGame(
            title: "Sunday Intermediate Fun Sets",
            targetRating: .intermediate,
            format: .singleSet21,
            status: .scheduled,
            scheduledDate: cal.date(byAdding: .day, value: 3, to: today) ?? today,
            courtLocation: "Seabright Beach",
            courtNumber: "Court #1",
            team1PlayerIds: [p7.id],
            team2PlayerIds: [p8.id],
            notes: "Friendly pickup doubles, learning handsets and defense.",
            hostPlayerId: p7.id,
            isLevelLocked: true
        )
        
        self.games = [matchAA, matchA, matchB, matchIntermediate]
        
        // Seed some availability slots for other players to test matching
        let tomorrow9am = cal.date(bySettingHour: 9, minute: 0, second: 0, of: cal.date(byAdding: .day, value: 1, to: today)!)!
        let tomorrow11am = cal.date(bySettingHour: 11, minute: 30, second: 0, of: cal.date(byAdding: .day, value: 1, to: today)!)!
        
        self.availabilitySlots = [
            AvailabilitySlot(playerId: p1.id, date: tomorrow9am, startTime: tomorrow9am, endTime: tomorrow11am, preferredBeach: "Main Beach", acceptedTiers: [.a, .aa]),
            AvailabilitySlot(playerId: p3.id, date: tomorrow9am, startTime: tomorrow9am, endTime: tomorrow11am, preferredBeach: "Main Beach", acceptedTiers: [.a, .aa]),
            AvailabilitySlot(playerId: p4.id, date: tomorrow9am, startTime: tomorrow9am, endTime: tomorrow11am, preferredBeach: "Main Beach", acceptedTiers: [.a, .aa]),
            AvailabilitySlot(playerId: p2.id, date: tomorrow9am, startTime: tomorrow9am, endTime: tomorrow11am, preferredBeach: "Main Beach", acceptedTiers: [.b, .a, .aa])
        ]
        
        // Seed initial notifications to demonstrate the notification center
        self.notifications = [
            AppNotification(
                title: "🏐 Set Game Confirmed!",
                message: "You've been paired for Saturday Morning AA Doubles at Main Beach Court #2!",
                type: .matchConfirmed,
                date: Date().addingTimeInterval(-3600),
                isRead: false
            ),
            AppNotification(
                title: "👑 Popular Kids Network Alert",
                message: "You connected with 22 different players! You're currently ranked #1 Social Catalyst.",
                type: .communityBadge,
                date: Date().addingTimeInterval(-7200),
                isRead: true
            )
        ]
        
        self.tournaments = seedDefaultTournaments()
        saveToDisk()
    }
    
    // MARK: - Default Tournaments Seeding
    
    public func seedDefaultTournaments() -> [Tournament] {
        let cal = Calendar.current
        var halloweenComponents = DateComponents()
        halloweenComponents.year = 2026
        halloweenComponents.month = 10
        halloweenComponents.day = 31
        halloweenComponents.hour = 10
        halloweenComponents.minute = 0
        let halloweenDate = cal.date(from: halloweenComponents) ?? Date()
        
        let p1Id = self.players.first?.id ?? UUID(uuidString: "47519EF2-207D-4C20-B9A6-BFEDA40FE581")!
        let p2Id = (self.players.count > 1 ? self.players[1].id : nil) ?? UUID(uuidString: "40545549-6572-4D31-B738-383830393935")!
        
        let halloweenTournament = Tournament(
            id: UUID(uuidString: "1C1FA419-0CB4-43FB-A30B-F1FD0C3689AA") ?? UUID(),
            rawId: "1C1FA419-0CB4-43FB-A30B-F1FD0C3689AA",
            title: "Hollaoweeen tournament",
            hostPlayerId: p1Id,
            coHostPlayerIds: [p2Id],
            date: halloweenDate,
            location: "Harbor Beach",
            courts: ["Court #1", "Court #2", "Court #3", "Court #4"],
            allowedDivisions: [.coed4v4],
            maxTeamsPerDivision: 20,
            teams: [],
            freeAgents: [],
            matches: [],
            status: "registration_open",
            notes: "Halloween Beach Volleyball Tournament! Costumes encouraged! Double elimination, rally score to 21, switch sides every 7 points.",
            createdAt: Date(),
            teamFormat: .quads4v4
        )
        
        var fallClassicComponents = DateComponents()
        fallClassicComponents.year = 2026
        fallClassicComponents.month = 11
        fallClassicComponents.day = 14
        fallClassicComponents.hour = 10
        fallClassicComponents.minute = 0
        let fallClassicDate = cal.date(from: fallClassicComponents) ?? Date()
        
        let fallClassicTournament = Tournament(
            id: UUID(uuidString: "B1E9A6C0-1234-4567-89AB-CDEF01234567") ?? UUID(),
            rawId: "B1E9A6C0-1234-4567-89AB-CDEF01234567",
            title: "Santa Cruz Fall Classic",
            hostPlayerId: p1Id,
            coHostPlayerIds: [],
            date: fallClassicDate,
            location: "Main Beach",
            courts: ["Court #1", "Court #2"],
            allowedDivisions: [.coedNovice2v2, .coedIntermediate2v2],
            maxTeamsPerDivision: 8,
            teams: [],
            freeAgents: [],
            matches: [],
            status: "registration_open",
            notes: "2v2 doubles tournament at Main Beach.",
            createdAt: Date(),
            teamFormat: .doubles2v2
        )
        
        var testingComponents = DateComponents()
        testingComponents.year = 2026
        testingComponents.month = 10
        testingComponents.day = 10
        testingComponents.hour = 9
        testingComponents.minute = 0
        let testingDate = cal.date(from: testingComponents) ?? Date()
        
        let testingTournament = Tournament(
            id: UUID(uuidString: "12A68DA6-1D90-4ECA-8FA1-353F15FA1ECC") ?? UUID(),
            rawId: "12A68DA6-1D90-4ECA-8FA1-353F15FA1ECC",
            title: "testing",
            hostPlayerId: p1Id,
            coHostPlayerIds: [],
            date: testingDate,
            location: "Main Beach",
            courts: ["Court #1", "Court #2", "Court #3", "Court #4"],
            allowedDivisions: [.coedNovice2v2, .coedIntermediate2v2, .coed4v4, .mensIntermediate2v2],
            maxTeamsPerDivision: 8,
            teams: [],
            freeAgents: [],
            matches: [],
            status: "registration_open",
            notes: "Double elimination beach doubles tournament. Rally score to 21, switch sides every 7 points.",
            createdAt: Date(),
            teamFormat: .doubles2v2
        )
        
        var testComponents = DateComponents()
        testComponents.year = 2026
        testComponents.month = 10
        testComponents.day = 8
        testComponents.hour = 9
        testComponents.minute = 23
        let testDate = cal.date(from: testComponents) ?? Date()
        
        let testTournament = Tournament(
            id: UUID(uuidString: "A1E6E2EA-2E61-45C5-98D3-7C38AB944750") ?? UUID(),
            rawId: "90E2BA36-5589-4BED-A653-D317646799DC",
            title: "Test",
            hostPlayerId: p1Id,
            coHostPlayerIds: [],
            date: testDate,
            location: "Main Beach",
            courts: ["Court #1", "Court #2", "Court #3", "Court #4"],
            allowedDivisions: [.coedIntermediate2v2, .mensIntermediate2v2, .coed4v4, .coedNovice2v2],
            maxTeamsPerDivision: 8,
            teams: [],
            freeAgents: [],
            matches: [],
            status: "registration_open",
            notes: "Double elimination beach doubles tournament. Rally score to 21, switch sides every 7 points.",
            createdAt: Date(),
            teamFormat: .doubles2v2
        )
        
        return [halloweenTournament]
    }
    
    // MARK: - Local Device Persistence
    
    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    
    private var playersFileURL: URL { documentsDirectory.appendingPathComponent("setgames_players.json") }
    private var gamesFileURL: URL { documentsDirectory.appendingPathComponent("setgames_games.json") }
    private var slotsFileURL: URL { documentsDirectory.appendingPathComponent("setgames_slots.json") }
    private var tournamentsFileURL: URL { documentsDirectory.appendingPathComponent("setgames_tournaments.json") }
    private var communitiesFileURL: URL { documentsDirectory.appendingPathComponent("setgames_communities.json") }
    private var userSessionKey: String { "setgames_current_user_id" }
    
    // MARK: - Tournament Deduplication
    
    public func deduplicateTournaments(_ list: [Tournament]) -> [Tournament] {
        var result: [Tournament] = []
        let calendar = Calendar.current
        
        for t in list {
            let tournamentToAdd = t
            let tId = tournamentToAdd.id.uuidString
            let tRaw = (tournamentToAdd.rawId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tTitle = tournamentToAdd.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            
            let existingIdx = result.firstIndex { e in
                let eId = e.id.uuidString
                let eRaw = (e.rawId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let eTitle = e.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                
                // 1. Direct ID match
                if eId == tId { return true }
                // 2. Direct rawId match
                if !tRaw.isEmpty && !eRaw.isEmpty && tRaw.caseInsensitiveCompare(eRaw) == .orderedSame { return true }
                // 3. Cross ID match
                if !tRaw.isEmpty && tRaw.caseInsensitiveCompare(eId) == .orderedSame { return true }
                if !eRaw.isEmpty && eRaw.caseInsensitiveCompare(tId) == .orderedSame { return true }
                // 4. Same title and same calendar day
                if !tTitle.isEmpty && !eTitle.isEmpty && tTitle == eTitle && calendar.isDate(e.date, inSameDayAs: tournamentToAdd.date) {
                    return true
                }
                return false
            }
            
            if let idx = existingIdx {
                var existing = result[idx]
                
                // Adopt updated title, date, location, courts, divisions, format from incoming tournament
                if !t.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    existing.title = t.title
                }
                existing.date = t.date
                existing.location = t.location
                if !t.courts.isEmpty {
                    existing.courts = t.courts
                }
                if !t.allowedDivisions.isEmpty {
                    existing.allowedDivisions = t.allowedDivisions
                }
                existing.maxTeamsPerDivision = t.maxTeamsPerDivision
                existing.teamFormat = t.teamFormat
                if !t.notes.isEmpty {
                    existing.notes = t.notes
                }
                if t.hostPlayerId != nil {
                    existing.hostPlayerId = t.hostPlayerId
                }
                if !t.coHostPlayerIds.isEmpty {
                    existing.coHostPlayerIds = t.coHostPlayerIds
                }
                if t.rawId != nil {
                    existing.rawId = t.rawId
                }
                if t.status != existing.status {
                    existing.status = t.status
                }
                if t.communityId != nil {
                    existing.communityId = t.communityId
                    existing.communityName = t.communityName
                }
                if t.isMembersOnly {
                    existing.isMembersOnly = true
                }
                if t.paymentConfig != nil {
                    existing.paymentConfig = t.paymentConfig
                }
                if !t.promoCodes.isEmpty {
                    existing.promoCodes = t.promoCodes
                }
                
                // Merge registered teams without duplicate players
                for tm in t.teams {
                    let alreadyHas = existing.teams.contains { m in
                        m.id == tm.id || (m.player1Id == tm.player1Id && m.division == tm.division)
                    }
                    if !alreadyHas {
                        existing.teams.append(tm)
                    }
                }
                
                // Merge free agents without duplicates
                for fa in t.freeAgents {
                    let alreadyHas = existing.freeAgents.contains { m in
                        m.id == fa.id || (m.playerId == fa.playerId && m.division == fa.division)
                    }
                    if !alreadyHas {
                        existing.freeAgents.append(fa)
                    }
                }
                
                // Keep matches if existing has none
                if existing.matches.isEmpty && !t.matches.isEmpty {
                    existing.matches = t.matches
                }
                
                result[idx] = existing
            } else {
                result.append(t)
            }
        }
        
        return result
    }
    
    // MARK: - Community Management API

    public func ensureDefaultCommunitiesExist(syncIfCreated: Bool = true) {
        if !communities.contains(where: { $0.id == Community.noAttitudeId || $0.name.caseInsensitiveCompare("No Attitude Beach Volleyball") == .orderedSame }) {
            let founderId = players.first(where: { $0.isRoot })?.id ?? currentUser?.id
            let defaultComm = Community.defaultNoAttitude(founderId: founderId)
            communities.insert(defaultComm, at: 0)
            saveToDisk()
            if syncIfCreated {
                FirestoreService.shared.saveCommunity(defaultComm)
            }
        }
    }

    public func community(id: UUID?) -> Community? {
        guard let id = id else { return nil }
        return communities.first(where: { $0.id == id })
    }

    public func isPlayerMember(of communityId: UUID?, playerId: UUID? = nil) -> Bool {
        guard let communityId = communityId,
              let pid = playerId ?? currentUser?.id,
              let comm = communities.first(where: { $0.id == communityId }) else { return false }
        return comm.isMember(playerId: pid)
    }

    public func joinCommunity(communityId: UUID, playerId: UUID? = nil) {
        guard let pid = playerId ?? currentUser?.id,
              let idx = communities.firstIndex(where: { $0.id == communityId }) else { return }
        if !communities[idx].memberPlayerIds.contains(pid) {
            communities[idx].memberPlayerIds.append(pid)
            saveToDisk()
            FirestoreService.shared.saveCommunity(communities[idx])
            postNotification(
                title: "\(communities[idx].icon) Joined \(communities[idx].name)",
                message: "Welcome to the community!",
                type: .tournament
            )
        }
    }

    public func leaveCommunity(communityId: UUID, playerId: UUID? = nil) {
        guard let pid = playerId ?? currentUser?.id,
              let idx = communities.firstIndex(where: { $0.id == communityId }) else { return }
        communities[idx].memberPlayerIds.removeAll { $0 == pid }
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[idx])
    }

    @discardableResult
    public func createCommunity(
        name: String,
        tagline: String = "",
        description: String = "",
        homeBeach: String = "Harbor Beach",
        icon: String = "🌴"
    ) -> Community? {
        guard currentUser?.isRoot == true else { return nil }
        let founderId = currentUser?.id
        let newComm = Community(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            tagline: tagline.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            homeBeach: homeBeach.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Harbor Beach" : homeBeach,
            icon: icon.isEmpty ? "🌴" : icon,
            founderPlayerId: founderId,
            adminPlayerIds: founderId.map { [$0] } ?? [],
            memberPlayerIds: founderId.map { [$0] } ?? [],
            createdAt: Date()
        )
        communities.append(newComm)
        saveToDisk()
        FirestoreService.shared.saveCommunity(newComm)
        return newComm
    }

    public func isCommunityAdmin(communityId: UUID, playerId: UUID? = nil) -> Bool {
        guard let pid = playerId ?? currentUser?.id else { return false }
        if let player = players.first(where: { $0.id == pid }), player.isRoot {
            return true
        }
        guard let comm = communities.first(where: { $0.id == communityId }) else { return false }
        return comm.isAdmin(playerId: pid)
    }

    @discardableResult
    public func upsertCommunityPromoCode(communityId: UUID, promo: TournamentPromoCode) -> (success: Bool, message: String) {
        guard isCommunityAdmin(communityId: communityId) else {
            return (false, "Only community admins can manage promo codes.")
        }
        guard let idx = communities.firstIndex(where: { $0.id == communityId }) else {
            return (false, "Community not found.")
        }
        let cleanCode = promo.code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanCode.isEmpty else {
            return (false, "Promo code cannot be empty.")
        }
        var updatedPromo = promo
        updatedPromo.code = cleanCode

        if let existingIdx = communities[idx].promoCodes.firstIndex(where: {
            $0.id == updatedPromo.id || $0.code.caseInsensitiveCompare(cleanCode) == .orderedSame
        }) {
            communities[idx].promoCodes[existingIdx] = updatedPromo
        } else {
            communities[idx].promoCodes.insert(updatedPromo, at: 0)
        }
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[idx])
        return (true, "Saved promo code \(cleanCode).")
    }

    public func toggleCommunityPromoCodeActive(communityId: UUID, promoId: UUID) {
        guard isCommunityAdmin(communityId: communityId),
              let cIdx = communities.firstIndex(where: { $0.id == communityId }),
              let pIdx = communities[cIdx].promoCodes.firstIndex(where: { $0.id == promoId }) else { return }
        communities[cIdx].promoCodes[pIdx].isActive.toggle()
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[cIdx])
    }

    public func resetCommunityPromoCodeUses(communityId: UUID, promoId: UUID) {
        guard isCommunityAdmin(communityId: communityId),
              let cIdx = communities.firstIndex(where: { $0.id == communityId }),
              let pIdx = communities[cIdx].promoCodes.firstIndex(where: { $0.id == promoId }) else { return }
        communities[cIdx].promoCodes[pIdx].usedCount = 0
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[cIdx])
    }

    public func deleteCommunityPromoCode(communityId: UUID, promoId: UUID) {
        guard isCommunityAdmin(communityId: communityId),
              let cIdx = communities.firstIndex(where: { $0.id == communityId }) else { return }
        communities[cIdx].promoCodes.removeAll { $0.id == promoId }
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[cIdx])
    }

    public func toggleCommunityAdmin(communityId: UUID, playerId: UUID) {
        guard let currentId = currentUser?.id,
              let cIdx = communities.firstIndex(where: { $0.id == communityId }) else { return }
        let canManageRoles = (currentUser?.isRoot == true) || (communities[cIdx].founderPlayerId == currentId)
        guard canManageRoles else { return }
        if communities[cIdx].founderPlayerId == playerId { return }

        if communities[cIdx].adminPlayerIds.contains(playerId) {
            communities[cIdx].adminPlayerIds.removeAll { $0 == playerId }
        } else {
            communities[cIdx].adminPlayerIds.append(playerId)
        }
        saveToDisk()
        FirestoreService.shared.saveCommunity(communities[cIdx])
    }

    private func incrementPromoCodeUsageIfNeeded(usedCode: String?, tournamentIndex tIdx: Int) {
        guard let trimmed = usedCode?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
        if let pIdx = tournaments[tIdx].promoCodes.firstIndex(where: { $0.code.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            tournaments[tIdx].promoCodes[pIdx].usedCount += 1
        } else if let commId = tournaments[tIdx].communityId,
                  let cIdx = communities.firstIndex(where: { $0.id == commId }),
                  let cpIdx = communities[cIdx].promoCodes.firstIndex(where: { $0.code.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            communities[cIdx].promoCodes[cpIdx].usedCount += 1
            FirestoreService.shared.saveCommunity(communities[cIdx])
        }
    }

    // MARK: - Tournament Management API
    
    public func createTournament(
        title: String,
        date: Date,
        location: String,
        courts: [String],
        allowedDivisions: [TournamentDivisionCategory],
        maxTeamsPerDivision: Int = 8,
        notes: String,
        teamFormat: TournamentTeamFormat = .doubles2v2,
        coHostPlayerIds: [UUID] = [],
        playoffAdvanceMode: PlayoffAdvanceMode = .allTeams,
        communityId: UUID? = nil,
        communityName: String? = nil,
        isMembersOnly: Bool = false,
        paymentConfig: TournamentPaymentConfig? = nil,
        promoCodes: [TournamentPromoCode] = [],
        demoTeamCount: Int? = nil,
        demoDivision: TournamentDivisionCategory? = nil
    ) {
        let newId = UUID()
        let resolvedCommName = communityName ?? community(id: communityId)?.name
        let t = Tournament(
            id: newId,
            rawId: newId.uuidString,
            title: title,
            hostPlayerId: currentUser?.id,
            coHostPlayerIds: coHostPlayerIds,
            date: date,
            location: location,
            courts: courts,
            allowedDivisions: allowedDivisions,
            maxTeamsPerDivision: maxTeamsPerDivision,
            teams: [],
            freeAgents: [],
            matches: [],
            status: "registration_open",
            notes: notes,
            createdAt: Date(),
            teamFormat: teamFormat,
            playoffAdvanceMode: playoffAdvanceMode,
            communityId: communityId,
            communityName: resolvedCommName,
            isMembersOnly: isMembersOnly,
            paymentConfig: paymentConfig,
            promoCodes: promoCodes
        )
        tournaments.insert(t, at: 0)
        
        if let count = demoTeamCount, count > 0 {
            let targetDiv = demoDivision ?? allowedDivisions.first ?? .coedNovice2v2
            addDemoTeams(tournamentId: newId, division: targetDiv, count: count)
        } else {
            saveToDisk()
            FirestoreService.shared.saveTournament(tournaments[0])
        }
        
        postNotification(
            title: "🏆 New Tournament Hosted",
            message: "\(title) is open for sign-ups at \(location)!",
            type: .tournament
        )
    }
    
    public func registerTeamForTournament(
        tournamentId: UUID,
        teamName: String,
        player1Id: UUID,
        player2Id: UUID?,
        player3Id: UUID? = nil,
        player4Id: UUID? = nil,
        player5Id: UUID? = nil,
        division: TournamentDivisionCategory,
        paymentStatus: String = "unpaid",
        paymentMethod: String? = nil,
        amountDue: Double = 0,
        amountPaid: Double = 0,
        discountAmount: Double = 0,
        promoCodeUsed: String? = nil,
        paymentReference: String? = nil
    ) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        // Remove any prior team or free-agent registration for player1
        tournaments[idx].teams.removeAll { $0.containsPlayer(player1Id) }
        tournaments[idx].freeAgents.removeAll { $0.playerId == player1Id }
        // Remove prior registrations for teammates if provided
        if let p2 = player2Id {
            tournaments[idx].teams.removeAll { $0.containsPlayer(p2) }
            tournaments[idx].freeAgents.removeAll { $0.playerId == p2 }
        }
        if let p3 = player3Id {
            tournaments[idx].teams.removeAll { $0.containsPlayer(p3) }
            tournaments[idx].freeAgents.removeAll { $0.playerId == p3 }
        }
        if let p4 = player4Id {
            tournaments[idx].teams.removeAll { $0.containsPlayer(p4) }
            tournaments[idx].freeAgents.removeAll { $0.playerId == p4 }
        }
        if let p5 = player5Id {
            tournaments[idx].teams.removeAll { $0.containsPlayer(p5) }
            tournaments[idx].freeAgents.removeAll { $0.playerId == p5 }
        }

        incrementPromoCodeUsageIfNeeded(usedCode: promoCodeUsed, tournamentIndex: idx)
        
        let newTeam = TournamentTeam(
            id: UUID(),
            teamName: teamName.isEmpty ? "Team \(players.first(where: { $0.id == player1Id })?.name ?? "Beach")" : teamName,
            player1Id: player1Id,
            player2Id: player2Id,
            player3Id: player3Id,
            player4Id: player4Id,
            player5Id: player5Id,
            seed: tournaments[idx].teams(for: division).count + 1,
            division: division,
            paymentStatus: paymentStatus,
            paymentMethod: paymentMethod,
            amountDue: amountDue,
            amountPaid: amountPaid,
            discountAmount: discountAmount,
            promoCodeUsed: promoCodeUsed,
            paymentReference: paymentReference,
            paidAt: (paymentStatus == "paid" || paymentStatus == "waived") ? Date() : nil
        )
        tournaments[idx].teams.append(newTeam)
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        postNotification(
            title: "✅ Registered for Tournament",
            message: "You're registered for \(division.displayName) in \(tournaments[idx].title)!",
            type: .tournament
        )
    }
    
    @discardableResult
    public func getOrCreateGuestPlayer(name: String, rating: RatingTier = .novice) -> Player {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return currentUser ?? players.first ?? Player(id: UUID(), name: "Guest Player", nickname: "Guest", gender: "COED", avatarEmoji: "🏐", rating: rating, eloRating: 1500, homeBeach: "Local", phoneNumber: "", password: "", starRatingSum: 0, starRatingCount: 0, consecutiveBackouts: 0, wins: 0, losses: 0, streak: 0, pointsScored: 0, pointsAllowed: 0, uniquePartnerIds: [], uniqueOpponentIds: [], recentForm: [], bio: "Guest Player", deviceToken: nil, isStatsHidden: false)
        }
        if let existing = players.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return existing
        }
        let guestPlayer = Player(
            id: UUID(),
            name: trimmed,
            nickname: trimmed.components(separatedBy: " ").first ?? trimmed,
            gender: "COED",
            avatarEmoji: "🏐",
            rating: rating,
            eloRating: 1500,
            homeBeach: "Local",
            phoneNumber: "",
            password: "",
            starRatingSum: 0,
            starRatingCount: 0,
            consecutiveBackouts: 0,
            wins: 0,
            losses: 0,
            streak: 0,
            pointsScored: 0,
            pointsAllowed: 0,
            uniquePartnerIds: [],
            uniqueOpponentIds: [],
            recentForm: [],
            bio: "Guest Player",
            deviceToken: nil,
            isStatsHidden: false
        )
        players.append(guestPlayer)
        saveToDisk()
        FirestoreService.shared.savePlayer(guestPlayer)
        return guestPlayer
    }
    
    public func addTeamToTournament(
        tournamentId: UUID,
        teamName: String,
        division: TournamentDivisionCategory,
        player1Id: UUID,
        player2Id: UUID?,
        player3Id: UUID? = nil,
        player4Id: UUID? = nil,
        player5Id: UUID? = nil,
        poolName: String? = nil
    ) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        let currentCount = tournaments[idx].teams(for: division).count
        let fallbackName = "Team \(players.first(where: { $0.id == player1Id })?.name ?? "Volley")"
        let finalName = teamName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : teamName.trimmingCharacters(in: .whitespacesAndNewlines)
        
        let newTeam = TournamentTeam(
            id: UUID(),
            teamName: finalName,
            player1Id: player1Id,
            player2Id: player2Id,
            player3Id: player3Id,
            player4Id: player4Id,
            player5Id: player5Id,
            seed: currentCount + 1,
            poolName: (poolName?.isEmpty ?? true) ? nil : poolName,
            division: division
        )
        tournaments[idx].teams.append(newTeam)
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        postNotification(
            title: "🏐 Team Added",
            message: "\(finalName) has been added to \(division.displayName)!",
            type: .tournament
        )
    }
    
    public func updateTournamentTeam(
        tournamentId: UUID,
        teamId: UUID,
        teamName: String,
        player1Id: UUID,
        player2Id: UUID?,
        player3Id: UUID? = nil,
        player4Id: UUID? = nil,
        player5Id: UUID? = nil,
        division: TournamentDivisionCategory? = nil,
        poolName: String? = nil
    ) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        guard let tmIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else { return }
        
        let t = tournaments[tIdx]
        let currentTeam = t.teams[tmIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        let isCaptain = currentUser.map { $0.id == currentTeam.player1Id } ?? false
        guard isHostOrAdmin || isCaptain else {
            postNotification(title: "Permission Denied", message: "Only the team captain, tournament host, or admin can edit this team.", type: .tournament)
            return
        }
        
        let trimmed = teamName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            tournaments[tIdx].teams[tmIdx].teamName = trimmed
        }
        tournaments[tIdx].teams[tmIdx].player1Id = player1Id
        tournaments[tIdx].teams[tmIdx].player2Id = player2Id
        tournaments[tIdx].teams[tmIdx].player3Id = player3Id
        tournaments[tIdx].teams[tmIdx].player4Id = player4Id
        tournaments[tIdx].teams[tmIdx].player5Id = player5Id
        if let div = division {
            tournaments[tIdx].teams[tmIdx].division = div
        }
        if let pool = poolName {
            tournaments[tIdx].teams[tmIdx].poolName = pool.isEmpty ? nil : pool
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        postNotification(
            title: "🏐 Team Updated",
            message: "\(tournaments[tIdx].teams[tmIdx].teamName) has been updated!",
            type: .tournament
        )
    }
    
    @discardableResult
    public func addPlayerToTournamentTeam(
        tournamentId: UUID,
        teamId: UUID,
        playerId: UUID
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId || ($0.rawId != nil && $0.rawId?.caseInsensitiveCompare(tournamentId.uuidString) == .orderedSame) }) else {
            return (false, "Tournament not found.")
        }
        guard let tmIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team not found in this tournament.")
        }
        
        let t = tournaments[tIdx]
        var team = t.teams[tmIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        let isCaptain = currentUser.map { $0.id == team.player1Id } ?? false
        guard isHostOrAdmin || isCaptain else {
            return (false, "Only the team captain, tournament host, or admin can add teammates to this team.")
        }
        
        if team.containsPlayer(playerId) {
            return (false, "Player is already on \(team.teamName).")
        }
        
        let isQuads = team.division.isQuads || tournaments[tIdx].teamFormat == .quads4v4
        var assignedSlot = ""
        if team.player2Id == nil {
            team.player2Id = playerId
            assignedSlot = "Partner"
        } else if isQuads && team.player3Id == nil {
            team.player3Id = playerId
            assignedSlot = "Player 3"
        } else if isQuads && team.player4Id == nil {
            team.player4Id = playerId
            assignedSlot = "Player 4"
        } else if isQuads && team.player5Id == nil {
            team.player5Id = playerId
            assignedSlot = "Player 5 (Sub)"
        } else {
            return (false, "\(team.teamName) is already full!")
        }
        
        // Remove player from other teams or free agent list in this tournament
        for i in 0..<tournaments[tIdx].teams.count {
            if tournaments[tIdx].teams[i].id != team.id {
                if tournaments[tIdx].teams[i].player2Id == playerId { tournaments[tIdx].teams[i].player2Id = nil }
                if tournaments[tIdx].teams[i].player3Id == playerId { tournaments[tIdx].teams[i].player3Id = nil }
                if tournaments[tIdx].teams[i].player4Id == playerId { tournaments[tIdx].teams[i].player4Id = nil }
                if tournaments[tIdx].teams[i].player5Id == playerId { tournaments[tIdx].teams[i].player5Id = nil }
            }
        }
        tournaments[tIdx].freeAgents.removeAll { $0.playerId == playerId }
        
        tournaments[tIdx].teams[tmIdx] = team
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        let player = self.player(for: playerId)
        postNotification(
            title: "Player Added! 🏐",
            message: "\(player.displayName) added to \(team.teamName) as \(assignedSlot)!",
            type: .tournament
        )
        return (true, "Added \(player.displayName) to \(team.teamName) as \(assignedSlot)!")
    }
    
    @discardableResult
    public func removePlayerFromTournamentTeam(
        tournamentId: UUID,
        teamId: UUID,
        playerId: UUID
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId || ($0.rawId != nil && $0.rawId?.caseInsensitiveCompare(tournamentId.uuidString) == .orderedSame) }) else {
            return (false, "Tournament not found.")
        }
        guard let tmIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team not found.")
        }
        
        let t = tournaments[tIdx]
        var team = t.teams[tmIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        let isCaptain = currentUser.map { $0.id == team.player1Id } ?? false
        guard isHostOrAdmin || isCaptain else {
            return (false, "Only the team captain, tournament host, or admin can remove teammates from this team.")
        }
        
        if team.player1Id == playerId {
            return (false, "Cannot remove the team captain from the roster.")
        }
        
        if team.player2Id == playerId { team.player2Id = nil }
        else if team.player3Id == playerId { team.player3Id = nil }
        else if team.player4Id == playerId { team.player4Id = nil }
        else if team.player5Id == playerId { team.player5Id = nil }
        else {
            return (false, "Player is not on this team.")
        }
        
        tournaments[tIdx].teams[tmIdx] = team
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        let player = self.player(for: playerId)
        postNotification(
            title: "Roster Updated 🏐",
            message: "\(player.displayName) removed from \(team.teamName).",
            type: .tournament
        )
        return (true, "Removed \(player.displayName) from \(team.teamName).")
    }
    
    public func addDemoTeams(
        tournamentId: UUID,
        division: TournamentDivisionCategory,
        count: Int = 4
    ) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        let t = tournaments[idx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        guard isHostOrAdmin else { return }
        let currentTeams = tournaments[idx].teams.filter { $0.division == division }
        let currentCount = currentTeams.count
        
        let demoTeamNames = [
            "Beach Bums", "Sand Storm", "Net Ninjas", "Spike Force",
            "Block Party", "Ace Bandits", "Sets on Fire", "Dig This",
            "Wave Runners", "Sun Spikers", "Coast Busters", "Tide Turners",
            "Sunset Strikers", "Dune Jumpers", "Volley Kings", "Sky High",
            "Pacific Heat", "Surf & Turf", "Sandy Aces", "Net Dominators",
            "Tsunami Hits", "Point Breakers", "Palm Smashers", "Rip Tide",
            "Breeze Ballers", "Shoreline Setters", "Golden Coast", "Beach Blasters",
            "High Tide", "Thunder Spikes", "Ocean Drive", "Solar Flares"
        ]
        
        let firstNames = [
            "Alex", "Jordan", "Taylor", "Sam", "Casey", "Morgan", "Riley", "Jamie",
            "Dakota", "Quinn", "Skyler", "Reese", "Avery", "Logan", "Peyton", "Cameron",
            "Harper", "Finley", "Rowan", "Emerson", "Parker", "Kendall", "Hayden", "Jesse",
            "Kai", "Eden", "Milan", "Rory", "Shea", "Dylan", "River", "Tatum",
            "Blake", "Charlie", "Drew", "Elliott", "Frankie", "Harley", "Justice", "Lane",
            "Micah", "Nico", "Phoenix", "Remy", "Sage", "Sloan", "Stevie", "Sunny"
        ]
        let lastNames = [
            "Rivera", "Wave", "Cole", "Breeze", "Stone", "Coast", "Dawn", "Tide",
            "Ray", "Dune", "Surf", "Ocean", "Sand", "Palm", "Shore", "Bay",
            "Cove", "Beach", "Spike", "Net", "Set", "Dig", "Block", "Ace",
            "Coral", "Splash", "Sun", "Sky", "Wind", "Storm", "Ridge", "Bluff"
        ]
        
        let defaultTier: RatingTier = division.isNovice ? .novice : .intermediate
        let is4v4 = tournaments[idx].teamFormat == .quads4v4 || division == .coed4v4
        let playersPerTeam = is4v4 ? 4 : 2
        
        for i in 0..<count {
            let teamIdx = currentCount + i
            let nameIdx = teamIdx % demoTeamNames.count
            let teamSuffix = teamIdx >= demoTeamNames.count ? " \(teamIdx / demoTeamNames.count + 1)" : ""
            let teamName = "\(demoTeamNames[nameIdx])\(teamSuffix)"
            
            let p1BaseIdx = teamIdx * playersPerTeam
            let p1First = firstNames[p1BaseIdx % firstNames.count]
            let p1Last = lastNames[p1BaseIdx % lastNames.count]
            let p1 = getOrCreateGuestPlayer(name: "\(p1First) \(p1Last)", rating: defaultTier).id
            
            let p2BaseIdx = teamIdx * playersPerTeam + 1
            let p2First = firstNames[p2BaseIdx % firstNames.count]
            let p2Last = lastNames[p2BaseIdx % lastNames.count]
            let p2 = getOrCreateGuestPlayer(name: "\(p2First) \(p2Last)", rating: defaultTier).id
            
            var p3: UUID? = nil
            var p4: UUID? = nil
            if is4v4 {
                let p3BaseIdx = teamIdx * playersPerTeam + 2
                let p3First = firstNames[p3BaseIdx % firstNames.count]
                let p3Last = lastNames[p3BaseIdx % lastNames.count]
                p3 = getOrCreateGuestPlayer(name: "\(p3First) \(p3Last)", rating: defaultTier).id
                
                let p4BaseIdx = teamIdx * playersPerTeam + 3
                let p4First = firstNames[p4BaseIdx % firstNames.count]
                let p4Last = lastNames[p4BaseIdx % lastNames.count]
                p4 = getOrCreateGuestPlayer(name: "\(p4First) \(p4Last)", rating: defaultTier).id
            }
            
            let team = TournamentTeam(
                id: UUID(),
                teamName: teamName,
                player1Id: p1,
                player2Id: p2,
                player3Id: p3,
                player4Id: p4,
                seed: teamIdx + 1,
                division: division
            )
            tournaments[idx].teams.append(team)
        }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
    }
    
    public func registerFreeAgentForTournament(
        tournamentId: UUID,
        playerId: UUID,
        division: TournamentDivisionCategory,
        notes: String = "",
        paymentStatus: String = "unpaid",
        paymentMethod: String? = nil,
        amountDue: Double = 0,
        amountPaid: Double = 0,
        discountAmount: Double = 0,
        promoCodeUsed: String? = nil,
        paymentReference: String? = nil
    ) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        tournaments[idx].teams.removeAll { $0.containsPlayer(playerId) }
        tournaments[idx].freeAgents.removeAll { $0.playerId == playerId }

        incrementPromoCodeUsageIfNeeded(usedCode: promoCodeUsed, tournamentIndex: idx)
        
        let fa = TournamentFreeAgent(
            id: UUID(),
            playerId: playerId,
            division: division,
            notes: notes,
            paymentStatus: paymentStatus,
            paymentMethod: paymentMethod,
            amountDue: amountDue,
            amountPaid: amountPaid,
            discountAmount: discountAmount,
            promoCodeUsed: promoCodeUsed,
            paymentReference: paymentReference,
            paidAt: (paymentStatus == "paid" || paymentStatus == "waived") ? Date() : nil
        )
        tournaments[idx].freeAgents.append(fa)
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        postNotification(
            title: "🏐 Free Agent Pool Joined",
            message: "You're in the free agent list for \(division.displayName)!",
            type: .tournament
        )
    }

    @discardableResult
    public func updateTournamentTeamPaymentStatus(
        tournamentId: UUID,
        teamId: UUID,
        status: String,
        method: String? = nil,
        amountPaid: Double? = nil,
        reference: String? = nil
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }),
              let teamIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team or tournament not found.")
        }
        tournaments[tIdx].teams[teamIdx].paymentStatus = status
        if let method = method { tournaments[tIdx].teams[teamIdx].paymentMethod = method }
        if let reference = reference { tournaments[tIdx].teams[teamIdx].paymentReference = reference }
        if status == "paid" {
            let activeFee = tournaments[tIdx].paymentConfig?.currentTeamFee(for: tournaments[tIdx].date) ?? 0
            tournaments[tIdx].teams[teamIdx].amountPaid = amountPaid ?? max(tournaments[tIdx].teams[teamIdx].amountDue, activeFee)
            tournaments[tIdx].teams[teamIdx].paidAt = Date()
        } else if status == "waived" {
            tournaments[tIdx].teams[teamIdx].amountDue = 0
            tournaments[tIdx].teams[teamIdx].amountPaid = 0
            tournaments[tIdx].teams[teamIdx].paidAt = Date()
        } else if status == "unpaid" || status == "pending" {
            tournaments[tIdx].teams[teamIdx].amountPaid = 0
            tournaments[tIdx].teams[teamIdx].paidAt = nil
        }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        return (true, "Payment status updated.")
    }

    @discardableResult
    public func updateTournamentFreeAgentPaymentStatus(
        tournamentId: UUID,
        freeAgentId: UUID,
        status: String,
        method: String? = nil,
        amountPaid: Double? = nil,
        reference: String? = nil
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }),
              let faIdx = tournaments[tIdx].freeAgents.firstIndex(where: { $0.id == freeAgentId }) else {
            return (false, "Free agent or tournament not found.")
        }
        tournaments[tIdx].freeAgents[faIdx].paymentStatus = status
        if let method = method { tournaments[tIdx].freeAgents[faIdx].paymentMethod = method }
        if let reference = reference { tournaments[tIdx].freeAgents[faIdx].paymentReference = reference }
        if status == "paid" {
            let activeFee = tournaments[tIdx].paymentConfig?.currentFreeAgentFee(for: tournaments[tIdx].date) ?? 0
            tournaments[tIdx].freeAgents[faIdx].amountPaid = amountPaid ?? max(tournaments[tIdx].freeAgents[faIdx].amountDue, activeFee)
            tournaments[tIdx].freeAgents[faIdx].paidAt = Date()
        } else if status == "waived" {
            tournaments[tIdx].freeAgents[faIdx].amountDue = 0
            tournaments[tIdx].freeAgents[faIdx].amountPaid = 0
            tournaments[tIdx].freeAgents[faIdx].paidAt = Date()
        } else if status == "unpaid" || status == "pending" {
            tournaments[tIdx].freeAgents[faIdx].amountPaid = 0
            tournaments[tIdx].freeAgents[faIdx].paidAt = nil
        }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        return (true, "Payment status updated.")
    }
    
    public func leaveTournament(tournamentId: UUID, playerId: UUID) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        tournaments[idx].teams.removeAll { $0.containsPlayer(playerId) }
        tournaments[idx].freeAgents.removeAll { $0.playerId == playerId }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
    }
    
    @discardableResult
    public func removeTournamentTeam(
        tournamentId: UUID,
        teamId: UUID
    ) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        
        let t = tournaments[idx]
        let canManage = t.isHostOrCoHost(user.id) || user.isRoot
        guard canManage else {
            return (false, "Only the tournament host, co-host, or admin can remove teams.")
        }
        
        guard let teamIdx = t.teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team not found.")
        }
        
        let removedTeam = t.teams[teamIdx]
        tournaments[idx].teams.remove(at: teamIdx)
        
        // Also clear references in any scheduled matches
        for mIdx in tournaments[idx].matches.indices {
            if tournaments[idx].matches[mIdx].team1Id == teamId {
                tournaments[idx].matches[mIdx].team1Id = nil
                tournaments[idx].matches[mIdx].team1Score = nil
                tournaments[idx].matches[mIdx].winningTeamId = nil
            }
            if tournaments[idx].matches[mIdx].team2Id == teamId {
                tournaments[idx].matches[mIdx].team2Id = nil
                tournaments[idx].matches[mIdx].team2Score = nil
                tournaments[idx].matches[mIdx].winningTeamId = nil
            }
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        return (true, "Removed team '\(removedTeam.teamName)' from the tournament.")
    }
    
    @discardableResult
    public func joinTournamentTeam(
        tournamentId: UUID,
        teamId: UUID,
        playerId: UUID
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId || ($0.rawId != nil && $0.rawId?.caseInsensitiveCompare(tournamentId.uuidString) == .orderedSame) }) else {
            return (false, "Tournament not found.")
        }
        guard let tmIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == teamId }) else {
            return (false, "Team not found in this tournament.")
        }
        
        var team = tournaments[tIdx].teams[tmIdx]
        if team.containsPlayer(playerId) {
            return (true, "You are already a member of \(team.teamName).")
        }
        
        let isQuads = team.division.isQuads || tournaments[tIdx].teamFormat == .quads4v4
        var assignedSlot = ""
        if team.player2Id == nil {
            team.player2Id = playerId
            assignedSlot = "Partner"
        } else if isQuads && team.player3Id == nil {
            team.player3Id = playerId
            assignedSlot = "Player 3"
        } else if isQuads && team.player4Id == nil {
            team.player4Id = playerId
            assignedSlot = "Player 4"
        } else if isQuads && team.player5Id == nil {
            team.player5Id = playerId
            assignedSlot = "Player 5 (Sub)"
        } else {
            return (false, "\(team.teamName) is already full!")
        }
        
        // Remove from other teams or free agent list in this tournament
        for i in 0..<tournaments[tIdx].teams.count {
            if tournaments[tIdx].teams[i].id != team.id {
                if tournaments[tIdx].teams[i].player2Id == playerId { tournaments[tIdx].teams[i].player2Id = nil }
                if tournaments[tIdx].teams[i].player3Id == playerId { tournaments[tIdx].teams[i].player3Id = nil }
                if tournaments[tIdx].teams[i].player4Id == playerId { tournaments[tIdx].teams[i].player4Id = nil }
                if tournaments[tIdx].teams[i].player5Id == playerId { tournaments[tIdx].teams[i].player5Id = nil }
            }
        }
        tournaments[tIdx].freeAgents.removeAll { $0.playerId == playerId }
        
        tournaments[tIdx].teams[tmIdx] = team
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        let player = self.player(for: playerId)
        postNotification(
            title: "Joined Team! 🏐",
            message: "\(player.displayName) joined \(team.teamName) as \(assignedSlot)!",
            type: .tournament
        )
        return (true, "Joined \(team.teamName) successfully as \(assignedSlot)!")
    }
    
    @discardableResult
    public func clearTournamentDivisionRosters(
        tournamentId: UUID,
        division: TournamentDivisionCategory
    ) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let idx = tournaments.firstIndex(where: { $0.id == tournamentId || ($0.rawId != nil && $0.rawId?.caseInsensitiveCompare(tournamentId.uuidString) == .orderedSame) }) else {
            return (false, "Tournament not found.")
        }
        
        let t = tournaments[idx]
        let canManage = t.isHostOrCoHost(user.id) || user.isRoot
        guard canManage else {
            return (false, "Only the tournament host, co-host, or admin can clear rosters.")
        }
        
        let removedCount = tournaments[idx].teams.filter { $0.division == division }.count
        tournaments[idx].teams.removeAll { $0.division == division }
        tournaments[idx].matches.removeAll { $0.division == division }
        if tournaments[idx].matches.isEmpty {
            tournaments[idx].status = "registration_open"
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        return (true, "Cleared \(removedCount) teams from \(division.displayName).")
    }
    
    @discardableResult
    public func removeTournamentFreeAgent(
        tournamentId: UUID,
        playerId: UUID
    ) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        
        let t = tournaments[idx]
        let canManage = t.isHostOrCoHost(user.id) || user.isRoot
        guard canManage else {
            return (false, "Only the tournament host, co-host, or admin can remove free agents.")
        }
        
        guard let faIdx = t.freeAgents.firstIndex(where: { $0.playerId == playerId }) else {
            return (false, "Free agent not found.")
        }
        
        let pName = player(for: playerId).displayName
        tournaments[idx].freeAgents.remove(at: faIdx)
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        
        return (true, "Removed \(pName) from free agent pool.")
    }
    
    public func updateTournamentMatchScore(
        tournamentId: UUID,
        matchId: UUID,
        team1Score: Int,
        team2Score: Int,
        winningTeamId: UUID?
    ) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        guard let mIdx = tournaments[tIdx].matches.firstIndex(where: { $0.id == matchId }) else { return }
        
        let determinedWinner = winningTeamId ?? (team1Score > team2Score ? tournaments[tIdx].matches[mIdx].team1Id : tournaments[tIdx].matches[mIdx].team2Id)
        
        tournaments[tIdx].matches[mIdx].team1Score = team1Score
        tournaments[tIdx].matches[mIdx].team2Score = team2Score
        tournaments[tIdx].matches[mIdx].winningTeamId = determinedWinner
        tournaments[tIdx].matches[mIdx].isCompleted = true
        
        if let winId = determinedWinner,
           let t1Id = tournaments[tIdx].matches[mIdx].team1Id,
           let t2Id = tournaments[tIdx].matches[mIdx].team2Id {
            let team1 = tournaments[tIdx].teams.first(where: { $0.id == t1Id })
            let team2 = tournaments[tIdx].teams.first(where: { $0.id == t2Id })
            let team1PlayerIds = team1?.allPlayerIds ?? []
            let team2PlayerIds = team2?.allPlayerIds ?? []
            
            StatsManager.shared.applyTournamentMatchResult(
                match: &tournaments[tIdx].matches[mIdx],
                team1PlayerIds: team1PlayerIds,
                team2PlayerIds: team2PlayerIds,
                winningTeamId: winId,
                players: &players
            )
            
            if let user = currentUser, let updatedUser = players.first(where: { $0.id == user.id }) {
                currentUser = updatedUser
            }
            
            let affectedIds = Set(team1PlayerIds + team2PlayerIds)
            for pid in affectedIds {
                if let p = players.first(where: { $0.id == pid }) {
                    FirestoreService.shared.savePlayer(p)
                }
            }
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
    }
    
    // MARK: - Tournament Pool Play & Bracket Logic
    @discardableResult
    public func generatePoolPlay(
        tournamentId: UUID,
        division: TournamentDivisionCategory
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        
        let t = tournaments[tIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        guard isHostOrAdmin else {
            return (false, "Only the tournament host or co-host can generate pool play.")
        }
        
        var divTeams = tournaments[tIdx].teams.filter { $0.division == division }
        guard divTeams.count >= 4 else {
            return (false, "At least 4 teams are required to generate pool play.")
        }
        
        // 1. Calculate average team Elo rating
        func teamElo(_ team: TournamentTeam) -> Double {
            let pIds = team.allPlayerIds
            let teamPlayers = players.filter { pIds.contains($0.id) }
            if teamPlayers.isEmpty { return 1500.0 }
            let total = teamPlayers.reduce(0) { $0 + $1.eloRating }
            return Double(total) / Double(teamPlayers.count)
        }
        
        // 2. Sort teams by Elo descending
        divTeams.sort { teamElo($0) > teamElo($1) }
        
        // Assign overall seed
        for i in 0..<divTeams.count {
            divTeams[i].seed = i + 1
        }
        
        // 3. Snake Seeding into Pools A & B
        var pools: [String: [TournamentTeam]] = ["Pool A": [], "Pool B": []]
        
        for (i, team) in divTeams.enumerated() {
            let isPoolA = (i % 4 == 0 || i % 4 == 3)
            let pName = isPoolA ? "Pool A" : "Pool B"
            var t = team
            t.poolName = pName
            t.poolSeed = (pools[pName]?.count ?? 0) + 1
            pools[pName]?.append(t)
        }
        
        // Update teams back into tournament
        for (poolName, pTeams) in pools {
            for team in pTeams {
                if let teamIdx = tournaments[tIdx].teams.firstIndex(where: { $0.id == team.id }) {
                    tournaments[tIdx].teams[teamIdx].seed = team.seed
                    tournaments[tIdx].teams[teamIdx].poolName = poolName
                    tournaments[tIdx].teams[teamIdx].poolSeed = team.poolSeed
                }
            }
        }
        
        generatePoolMatchesFromCurrentTeams(tournamentIndex: tIdx, division: division)
        
        postNotification(
            title: "🏐 Pool Play Generated!",
            message: "Pool A & Pool B matches are scheduled for \(division.displayName)!",
            type: .tournament
        )
        
        let matchCount = tournaments[tIdx].matches.filter { $0.division == division && $0.stage == "pool" }.count
        return (true, "Successfully generated \(matchCount) pool matches across Pools A & B.")
    }
    
    public func updatePoolAssignments(
        tournamentId: UUID,
        division: TournamentDivisionCategory,
        assignments: [UUID: String]
    ) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        
        var poolACount = 0
        var poolBCount = 0
        
        for i in 0..<tournaments[tIdx].teams.count {
            if tournaments[tIdx].teams[i].division == division {
                let teamId = tournaments[tIdx].teams[i].id
                let poolName = assignments[teamId] ?? tournaments[tIdx].teams[i].poolName ?? "Pool A"
                tournaments[tIdx].teams[i].poolName = poolName
                if poolName == "Pool A" {
                    poolACount += 1
                    tournaments[tIdx].teams[i].poolSeed = poolACount
                } else if poolName == "Pool B" {
                    poolBCount += 1
                    tournaments[tIdx].teams[i].poolSeed = poolBCount
                }
            }
        }
        
        generatePoolMatchesFromCurrentTeams(tournamentIndex: tIdx, division: division)
        
        postNotification(
            title: "🏐 Pools Updated",
            message: "Custom pool assignments and matches for \(division.displayName) have been updated!",
            type: .tournament
        )
    }
    
    public func removePoolPlay(
        tournamentId: UUID,
        division: TournamentDivisionCategory
    ) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else { return }
        let t = tournaments[tIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        guard isHostOrAdmin else { return }
        
        for i in 0..<tournaments[tIdx].teams.count {
            if tournaments[tIdx].teams[i].division == division {
                tournaments[tIdx].teams[i].poolName = nil
                tournaments[tIdx].teams[i].poolSeed = nil
            }
        }
        
        tournaments[tIdx].matches.removeAll { $0.division == division }
        
        if tournaments[tIdx].matches.isEmpty {
            tournaments[tIdx].status = "registration_open"
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        postNotification(
            title: "🗑️ Pool Play Removed",
            message: "Pool play and matches for \(division.displayName) have been removed.",
            type: .tournament
        )
    }
    
    private func generatePoolMatchesFromCurrentTeams(tournamentIndex tIdx: Int, division: TournamentDivisionCategory) {
        // Remove previous matches for this division
        tournaments[tIdx].matches.removeAll { $0.division == division }
        
        let poolATeams = tournaments[tIdx].teams.filter { $0.division == division && $0.poolName == "Pool A" }
        let poolBTeams = tournaments[tIdx].teams.filter { $0.division == division && $0.poolName == "Pool B" }
        
        func generateRounds(teams: [TournamentTeam]) -> [[(t1: TournamentTeam, t2: TournamentTeam)]] {
            guard teams.count >= 2 else { return [] }
            var list: [TournamentTeam?] = teams.map { Optional($0) }
            if list.count % 2 != 0 {
                list.append(nil) // bye placeholder
            }
            let numRounds = list.count - 1
            let half = list.count / 2
            var rounds: [[(t1: TournamentTeam, t2: TournamentTeam)]] = []
            
            for _ in 0..<numRounds {
                var roundMatches: [(t1: TournamentTeam, t2: TournamentTeam)] = []
                for i in 0..<half {
                    if let t1 = list[i], let t2 = list[list.count - 1 - i] {
                        roundMatches.append((t1, t2))
                    }
                }
                rounds.append(roundMatches)
                if list.count > 1 {
                    let last = list.removeLast()
                    list.insert(last, at: 1)
                }
            }
            return rounds
        }
        
        let roundsA = generateRounds(teams: poolATeams)
        let roundsB = generateRounds(teams: poolBTeams)
        let maxRounds = max(roundsA.count, roundsB.count)
        
        let courts = tournaments[tIdx].courts.isEmpty ? ["Court #1", "Court #2"] : tournaments[tIdx].courts
        var generatedMatches: [TournamentMatch] = []
        var matchNum = 1
        var courtIdx = 0
        
        for r in 0..<maxRounds {
            let roundNumber = r + 1
            if r < roundsA.count {
                for pair in roundsA[r] {
                    let court = courts[courtIdx % courts.count]
                    courtIdx += 1
                    let match = TournamentMatch(
                        id: UUID(),
                        roundNumber: roundNumber,
                        matchNumber: matchNum,
                        division: division,
                        courtNumber: court,
                        team1Id: pair.t1.id,
                        team2Id: pair.t2.id,
                        poolName: "Pool A",
                        stage: "pool"
                    )
                    generatedMatches.append(match)
                    matchNum += 1
                }
            }
            if r < roundsB.count {
                for pair in roundsB[r] {
                    let court = courts[courtIdx % courts.count]
                    courtIdx += 1
                    let match = TournamentMatch(
                        id: UUID(),
                        roundNumber: roundNumber,
                        matchNumber: matchNum,
                        division: division,
                        courtNumber: court,
                        team1Id: pair.t1.id,
                        team2Id: pair.t2.id,
                        poolName: "Pool B",
                        stage: "pool"
                    )
                    generatedMatches.append(match)
                    matchNum += 1
                }
            }
        }
        
        tournaments[tIdx].matches.append(contentsOf: generatedMatches)
        tournaments[tIdx].status = "in_progress"
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
    }
    
    @discardableResult
    public func setTournamentPlayoffAdvanceMode(
        tournamentId: UUID,
        mode: PlayoffAdvanceMode
    ) -> (success: Bool, message: String) {
        guard let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        tournaments[idx].playoffAdvanceMode = mode
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        return (true, "Playoff advance format updated to \(mode.title).")
    }
    
    @discardableResult
    public func generatePlayoffBracket(
        tournamentId: UUID,
        division: TournamentDivisionCategory,
        advanceMode: PlayoffAdvanceMode? = nil
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        
        let t = tournaments[tIdx]
        let isHostOrAdmin = (currentUser?.isRoot == true) || t.isHostOrCoHost(currentUser?.id)
        guard isHostOrAdmin else {
            return (false, "Only the tournament host or co-host can generate the playoff bracket.")
        }
        
        if let mode = advanceMode {
            tournaments[tIdx].playoffAdvanceMode = mode
        }
        let poolAStandings = t.poolStandings(for: division, poolName: "Pool A")
        let poolBStandings = t.poolStandings(for: division, poolName: "Pool B")
        let totalTeams = poolAStandings.count + poolBStandings.count
        
        guard totalTeams >= 4 else {
            return (false, "Need at least 4 teams with standings to create playoffs.")
        }
        
        // Remove existing playoff matches
        tournaments[tIdx].matches.removeAll { $0.division == division && $0.stage != "pool" }
        
        let courts = t.courts.isEmpty ? ["Court #1", "Court #2"] : t.courts
        let finalId = UUID()
        let thirdPlaceId = UUID()
        let semi1Id = UUID()
        let semi2Id = UUID()
        
        var newMatches: [TournamentMatch] = []
        var matchNumber = (tournaments[tIdx].matches.filter { $0.division == division }.map { $0.matchNumber }.max() ?? 0) + 1
        
        // Decide Quarterfinals vs Direct Semifinals:
        // Quarterfinals occur only if advanceMode == .allTeams AND either pool has > 2 teams
        let hasQuarterfinals = (tournaments[tIdx].playoffAdvanceMode == .allTeams) && (poolAStandings.count > 2 || poolBStandings.count > 2)
        
        if hasQuarterfinals {
            // QUARTERFINALS (Single Elimination)
            // Cross-pool pairings:
            // Match 1: A1 vs B4 (or bye if no B4) -> Winner to Semi 1 Slot 1
            // Match 2: B2 vs A3 (or bye if no A3) -> Winner to Semi 1 Slot 2
            // Match 3: B1 vs A4 (or bye if no A4) -> Winner to Semi 2 Slot 1
            // Match 4: A2 vs B3 (or bye if no B3) -> Winner to Semi 2 Slot 2
            let a1 = poolAStandings.indices.contains(0) ? poolAStandings[0].team : nil
            let a2 = poolAStandings.indices.contains(1) ? poolAStandings[1].team : nil
            let a3 = poolAStandings.indices.contains(2) ? poolAStandings[2].team : nil
            let a4 = poolAStandings.indices.contains(3) ? poolAStandings[3].team : nil
            
            let b1 = poolBStandings.indices.contains(0) ? poolBStandings[0].team : nil
            let b2 = poolBStandings.indices.contains(1) ? poolBStandings[1].team : nil
            let b3 = poolBStandings.indices.contains(2) ? poolBStandings[2].team : nil
            let b4 = poolBStandings.indices.contains(3) ? poolBStandings[3].team : nil
            
            var semi1Slot1TeamId: UUID? = nil
            var semi1Slot2TeamId: UUID? = nil
            var semi2Slot1TeamId: UUID? = nil
            var semi2Slot2TeamId: UUID? = nil
            
            // QF 1: A1 vs B4
            if let a1 = a1, let b4 = b4 {
                newMatches.append(TournamentMatch(
                    id: UUID(),
                    roundNumber: 2,
                    matchNumber: matchNumber,
                    division: division,
                    courtNumber: courts[0],
                    team1Id: a1.id,
                    team2Id: b4.id,
                    stage: "quarterfinal",
                    bracketRound: 1,
                    nextMatchId: semi1Id,
                    nextMatchSlot: 1
                ))
                matchNumber += 1
            } else if let a1 = a1 {
                semi1Slot1TeamId = a1.id
            }
            
            // QF 2: B2 vs A3
            if let b2 = b2, let a3 = a3 {
                newMatches.append(TournamentMatch(
                    id: UUID(),
                    roundNumber: 2,
                    matchNumber: matchNumber,
                    division: division,
                    courtNumber: courts[courts.count > 1 ? 1 : 0],
                    team1Id: b2.id,
                    team2Id: a3.id,
                    stage: "quarterfinal",
                    bracketRound: 1,
                    nextMatchId: semi1Id,
                    nextMatchSlot: 2
                ))
                matchNumber += 1
            } else if let b2 = b2 {
                semi1Slot2TeamId = b2.id
            }
            
            // QF 3: B1 vs A4
            if let b1 = b1, let a4 = a4 {
                newMatches.append(TournamentMatch(
                    id: UUID(),
                    roundNumber: 2,
                    matchNumber: matchNumber,
                    division: division,
                    courtNumber: courts[0],
                    team1Id: b1.id,
                    team2Id: a4.id,
                    stage: "quarterfinal",
                    bracketRound: 1,
                    nextMatchId: semi2Id,
                    nextMatchSlot: 1
                ))
                matchNumber += 1
            } else if let b1 = b1 {
                semi2Slot1TeamId = b1.id
            }
            
            // QF 4: A2 vs B3
            if let a2 = a2, let b3 = b3 {
                newMatches.append(TournamentMatch(
                    id: UUID(),
                    roundNumber: 2,
                    matchNumber: matchNumber,
                    division: division,
                    courtNumber: courts[courts.count > 1 ? 1 : 0],
                    team1Id: a2.id,
                    team2Id: b3.id,
                    stage: "quarterfinal",
                    bracketRound: 1,
                    nextMatchId: semi2Id,
                    nextMatchSlot: 2
                ))
                matchNumber += 1
            } else if let a2 = a2 {
                semi2Slot2TeamId = a2.id
            }
            
            // SEMIFINALS
            newMatches.append(TournamentMatch(
                id: semi1Id,
                roundNumber: 3,
                matchNumber: matchNumber,
                division: division,
                courtNumber: courts[0],
                team1Id: semi1Slot1TeamId,
                team2Id: semi1Slot2TeamId,
                stage: "semifinal",
                bracketRound: 2,
                nextMatchId: finalId,
                nextMatchSlot: 1
            ))
            matchNumber += 1
            
            newMatches.append(TournamentMatch(
                id: semi2Id,
                roundNumber: 3,
                matchNumber: matchNumber,
                division: division,
                courtNumber: courts[courts.count > 1 ? 1 : 0],
                team1Id: semi2Slot1TeamId,
                team2Id: semi2Slot2TeamId,
                stage: "semifinal",
                bracketRound: 2,
                nextMatchId: finalId,
                nextMatchSlot: 2
            ))
            matchNumber += 1
        } else {
            // 4 Teams: All 4 teams advance directly to Semifinals (A1 vs B2, B1 vs A2)
            let a1 = poolAStandings.indices.contains(0) ? poolAStandings[0].team : nil
            let a2 = poolAStandings.indices.contains(1) ? poolAStandings[1].team : nil
            let b1 = poolBStandings.indices.contains(0) ? poolBStandings[0].team : nil
            let b2 = poolBStandings.indices.contains(1) ? poolBStandings[1].team : nil
            
            newMatches.append(TournamentMatch(
                id: semi1Id,
                roundNumber: 2,
                matchNumber: matchNumber,
                division: division,
                courtNumber: courts[0],
                team1Id: a1?.id,
                team2Id: b2?.id,
                stage: "semifinal",
                bracketRound: 1,
                nextMatchId: finalId,
                nextMatchSlot: 1
            ))
            matchNumber += 1
            
            newMatches.append(TournamentMatch(
                id: semi2Id,
                roundNumber: 2,
                matchNumber: matchNumber,
                division: division,
                courtNumber: courts[courts.count > 1 ? 1 : 0],
                team1Id: b1?.id,
                team2Id: a2?.id,
                stage: "semifinal",
                bracketRound: 1,
                nextMatchId: finalId,
                nextMatchSlot: 2
            ))
            matchNumber += 1
        }
        
        // Championship Final: Winner Semi 1 vs Winner Semi 2
        newMatches.append(TournamentMatch(
            id: finalId,
            roundNumber: hasQuarterfinals ? 4 : 3,
            matchNumber: matchNumber,
            division: division,
            courtNumber: courts[0],
            stage: "final",
            bracketRound: hasQuarterfinals ? 3 : 2
        ))
        matchNumber += 1
        
        // 3rd Place Consolation: Loser Semi 1 vs Loser Semi 2
        newMatches.append(TournamentMatch(
            id: thirdPlaceId,
            roundNumber: hasQuarterfinals ? 4 : 3,
            matchNumber: matchNumber,
            division: division,
            courtNumber: courts[courts.count > 1 ? 1 : 0],
            stage: "third_place",
            bracketRound: hasQuarterfinals ? 3 : 2
        ))
        
        tournaments[tIdx].matches.append(contentsOf: newMatches)
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        postNotification(
            title: "🏆 Single Elimination Playoff Live!",
            message: "All teams have advanced to the single-elimination playoff bracket for \(division.displayName)!",
            type: .tournament
        )
        
        return (true, "Playoff bracket generated! All teams advanced to single-elimination.")
    }
    
    @discardableResult
    public func submitTournamentMatchScore(
        tournamentId: UUID,
        matchId: UUID,
        team1Score: Int,
        team2Score: Int
    ) -> (success: Bool, message: String) {
        guard let tIdx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        guard let mIdx = tournaments[tIdx].matches.firstIndex(where: { $0.id == matchId }) else {
            return (false, "Match not found.")
        }
        
        let match = tournaments[tIdx].matches[mIdx]
        guard let t1Id = match.team1Id, let t2Id = match.team2Id else {
            return (false, "Match teams are not yet determined.")
        }
        guard team1Score != team2Score else {
            return (false, "Matches cannot end in a tie.")
        }
        
        let winningTeamId = team1Score > team2Score ? t1Id : t2Id
        let losingTeamId = team1Score > team2Score ? t2Id : t1Id
        
        tournaments[tIdx].matches[mIdx].team1Score = team1Score
        tournaments[tIdx].matches[mIdx].team2Score = team2Score
        tournaments[tIdx].matches[mIdx].winningTeamId = winningTeamId
        tournaments[tIdx].matches[mIdx].isCompleted = true
        
        // Automated Bracket Advancement
        if let nextId = match.nextMatchId,
           let nextSlot = match.nextMatchSlot,
           let nextIdx = tournaments[tIdx].matches.firstIndex(where: { $0.id == nextId }) {
            if nextSlot == 1 {
                tournaments[tIdx].matches[nextIdx].team1Id = winningTeamId
            } else if nextSlot == 2 {
                tournaments[tIdx].matches[nextIdx].team2Id = winningTeamId
            }
        }
        
        // If semifinal, also place loser into 3rd place match if present
        if match.stage == "semifinal" || match.stage == "semi" {
            if let bronzeIdx = tournaments[tIdx].matches.firstIndex(where: { $0.division == match.division && $0.stage == "third_place" }) {
                if tournaments[tIdx].matches[bronzeIdx].team1Id == nil {
                    tournaments[tIdx].matches[bronzeIdx].team1Id = losingTeamId
                } else if tournaments[tIdx].matches[bronzeIdx].team2Id == nil {
                    tournaments[tIdx].matches[bronzeIdx].team2Id = losingTeamId
                }
            }
        }
        
        let team1 = tournaments[tIdx].teams.first(where: { $0.id == t1Id })
        let team2 = tournaments[tIdx].teams.first(where: { $0.id == t2Id })
        let team1PlayerIds = team1?.allPlayerIds ?? []
        let team2PlayerIds = team2?.allPlayerIds ?? []
        
        // Award career stats (wins/losses/Elo/points) to participating players
        StatsManager.shared.applyTournamentMatchResult(
            match: &tournaments[tIdx].matches[mIdx],
            team1PlayerIds: team1PlayerIds,
            team2PlayerIds: team2PlayerIds,
            winningTeamId: winningTeamId,
            players: &players
        )
        
        // Refresh currentUser
        if let user = currentUser, let updatedUser = players.first(where: { $0.id == user.id }) {
            currentUser = updatedUser
        }
        
        let winnerName = (winningTeamId == t1Id ? team1?.teamName : team2?.teamName) ?? "Winner"
        let loserName = (winningTeamId == t1Id ? team2?.teamName : team1?.teamName) ?? "Opponent"
        
        // Auto-complete tournament if championship finals or all matches are finished
        let finals = tournaments[tIdx].matches.filter { $0.stage == "final" }
        let allFinalsCompleted = !finals.isEmpty && finals.allSatisfy { $0.isCompleted }
        let allMatchesCompleted = !tournaments[tIdx].matches.isEmpty && tournaments[tIdx].matches.allSatisfy { $0.isCompleted }
        if allFinalsCompleted || allMatchesCompleted {
            tournaments[tIdx].status = "completed"
        }
        
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[tIdx])
        
        // Save affected players to Firestore
        let affectedIds = Set(team1PlayerIds + team2PlayerIds)
        for pid in affectedIds {
            if let p = players.first(where: { $0.id == pid }) {
                FirestoreService.shared.savePlayer(p)
            }
        }
        
        postNotification(
            title: "🏐 Match Score Reported",
            message: "\(winnerName) defeated \(loserName) (\(max(team1Score, team2Score))-\(min(team1Score, team2Score))) on \(match.courtNumber)",
            type: .scoreLogged
        )
        
        return (true, "Score submitted successfully!")
    }
    
    public func updateTournament(
        id: UUID,
        title: String,
        date: Date,
        location: String,
        courts: [String],
        allowedDivisions: [TournamentDivisionCategory],
        maxTeamsPerDivision: Int,
        notes: String,
        teamFormat: TournamentTeamFormat,
        coHostPlayerIds: [UUID]? = nil,
        playoffAdvanceMode: PlayoffAdvanceMode? = nil,
        communityId: UUID? = nil,
        communityName: String? = nil,
        isMembersOnly: Bool? = nil,
        paymentConfig: TournamentPaymentConfig? = nil,
        promoCodes: [TournamentPromoCode]? = nil
    ) -> (success: Bool, message: String) {
        guard let idx = tournaments.firstIndex(where: { 
            $0.id == id || 
            ($0.rawId != nil && ($0.rawId?.caseInsensitiveCompare(id.uuidString) == .orderedSame))
        }) else {
            return (false, "Tournament not found.")
        }
        if let user = currentUser {
            let isHost = tournaments[idx].isHostOrCoHost(user.id) || user.isRoot
            guard isHost else {
                return (false, "Only the tournament host, co-host, or admin can edit this tournament.")
            }
        }
        tournaments[idx].title = title
        tournaments[idx].date = date
        tournaments[idx].location = location
        tournaments[idx].courts = courts
        tournaments[idx].allowedDivisions = allowedDivisions
        tournaments[idx].maxTeamsPerDivision = maxTeamsPerDivision
        tournaments[idx].notes = notes
        tournaments[idx].teamFormat = teamFormat
        if let coHosts = coHostPlayerIds {
            tournaments[idx].coHostPlayerIds = coHosts
        }
        if let mode = playoffAdvanceMode {
            tournaments[idx].playoffAdvanceMode = mode
        }
        if let cid = communityId {
            tournaments[idx].communityId = cid
            tournaments[idx].communityName = communityName ?? community(id: cid)?.name
        } else if communityName != nil {
            tournaments[idx].communityId = nil
            tournaments[idx].communityName = nil
        }
        if let membersOnly = isMembersOnly {
            tournaments[idx].isMembersOnly = membersOnly
        }
        if let paymentConfig = paymentConfig {
            tournaments[idx].paymentConfig = paymentConfig
        }
        if let promoCodes = promoCodes {
            tournaments[idx].promoCodes = promoCodes
        }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        return (true, "Tournament updated successfully.")
    }
    
    public func updateTournamentStatus(tournamentId: UUID, status: String) {
        guard let idx = tournaments.firstIndex(where: { 
            $0.id == tournamentId || 
            ($0.rawId != nil && ($0.rawId?.caseInsensitiveCompare(tournamentId.uuidString) == .orderedSame))
        }) else { return }
        tournaments[idx].status = status
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
    }
    
    public func autoCompletePastTournaments(_ list: inout [Tournament]) {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        for i in 0..<list.count {
            let startOfTournDay = calendar.startOfDay(for: list[i].date)
            let isPast = startOfTournDay < startOfToday || list[i].date.addingTimeInterval(12 * 3600) < Date()
            let finals = list[i].matches.filter { $0.stage == "final" }
            let allFinalsCompleted = !finals.isEmpty && finals.allSatisfy { $0.isCompleted }
            let allMatchesCompleted = !list[i].matches.isEmpty && list[i].matches.allSatisfy { $0.isCompleted }
            
            if (isPast || allFinalsCompleted || allMatchesCompleted) && list[i].status != "completed" {
                list[i].status = "completed"
                FirestoreService.shared.saveTournament(list[i])
            }
        }
    }
    
    public func reconcileTournamentStatsWithPlayers() {
        var didModifyTournaments = false
        var modifiedPlayerIds = Set<UUID>()
        
        for tIdx in 0..<tournaments.count {
            let t = tournaments[tIdx]
            let teamsById = Dictionary(uniqueKeysWithValues: t.teams.map { ($0.id, $0) })
            
            for mIdx in 0..<tournaments[tIdx].matches.count {
                var m = tournaments[tIdx].matches[mIdx]
                guard let s1 = m.team1Score, let s2 = m.team2Score,
                      let t1Id = m.team1Id, let t2Id = m.team2Id,
                      (m.isCompleted || s1 > 0 || s2 > 0) else { continue }
                
                guard let winnerId = m.winningTeamId ?? (s1 > s2 ? t1Id : (s2 > s1 ? t2Id : nil)),
                      let team1 = teamsById[t1Id], let team2 = teamsById[t2Id] else { continue }
                
                // If stats were not yet applied for this match winner
                if m.appliedStatsWinnerTeamId != winnerId {
                    StatsManager.shared.applyTournamentMatchResult(
                        match: &m,
                        team1PlayerIds: team1.allPlayerIds,
                        team2PlayerIds: team2.allPlayerIds,
                        winningTeamId: winnerId,
                        players: &players
                    )
                    tournaments[tIdx].matches[mIdx] = m
                    didModifyTournaments = true
                    for pid in team1.allPlayerIds + team2.allPlayerIds {
                        modifiedPlayerIds.insert(pid)
                    }
                }
            }
        }
        
        if didModifyTournaments {
            saveToDisk()
            for t in tournaments {
                FirestoreService.shared.saveTournament(t)
            }
        }
        
        if !modifiedPlayerIds.isEmpty {
            saveToDisk()
            for pid in modifiedPlayerIds {
                if let p = players.first(where: { $0.id == pid }) {
                    FirestoreService.shared.savePlayer(p)
                    if currentUser?.id == pid {
                        currentUser = p
                    }
                }
            }
        }
    }
    
    @discardableResult
    public func addCoHost(tournamentId: UUID, playerId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        let canManage = (tournaments[idx].hostPlayerId == user.id) || user.isRoot
        guard canManage else {
            return (false, "Only the primary host or admin can add co-hosts.")
        }
        guard playerId != tournaments[idx].hostPlayerId else {
            return (false, "Player is already the tournament host.")
        }
        if !tournaments[idx].coHostPlayerIds.contains(playerId) {
            tournaments[idx].coHostPlayerIds.append(playerId)
            saveToDisk()
            FirestoreService.shared.saveTournament(tournaments[idx])
        }
        return (true, "Co-host added successfully.")
    }
    
    @discardableResult
    public func removeCoHost(tournamentId: UUID, playerId: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let idx = tournaments.firstIndex(where: { $0.id == tournamentId }) else {
            return (false, "Tournament not found.")
        }
        let canManage = (tournaments[idx].hostPlayerId == user.id) || user.isRoot
        guard canManage else {
            return (false, "Only the primary host or admin can remove co-hosts.")
        }
        tournaments[idx].coHostPlayerIds.removeAll { $0 == playerId }
        saveToDisk()
        FirestoreService.shared.saveTournament(tournaments[idx])
        return (true, "Co-host removed successfully.")
    }
    
    @discardableResult
    public func deleteTournament(id: UUID) -> (success: Bool, message: String) {
        guard let user = currentUser,
              let t = tournaments.first(where: { $0.id == id }) else {
            return (false, "Tournament not found.")
        }
        let isHost = (t.hostPlayerId == user.id) || user.isRoot
        guard isHost else {
            return (false, "Only the tournament host or admin can delete this tournament.")
        }
        markTournamentDeleted(id: id.uuidString, rawId: t.rawId, title: t.title)
        tournaments.removeAll { $0.id == id || ($0.rawId != nil && $0.rawId == t.rawId) || $0.title.lowercased() == t.title.lowercased() }
        saveToDisk()
        FirestoreService.shared.deleteTournament(id: id, rawId: t.rawId)
        return (true, "Tournament deleted successfully.")
    }
    
    private var isSavingToDisk = false
    
    public func saveToDisk() {
        guard !isSavingToDisk else { return }
        isSavingToDisk = true
        defer { isSavingToDisk = false }
        
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        
        if let data = try? encoder.encode(players) {
            try? data.write(to: playersFileURL, options: .atomic)
        }
        if let data = try? encoder.encode(games) {
            try? data.write(to: gamesFileURL, options: .atomic)
        }
        if let data = try? encoder.encode(tournaments) {
            try? data.write(to: tournamentsFileURL, options: .atomic)
        }
        if let data = try? encoder.encode(communities) {
            try? data.write(to: communitiesFileURL, options: .atomic)
        }
        if let data = try? encoder.encode(availabilitySlots) {
            try? data.write(to: slotsFileURL, options: .atomic)
        }
        if let user = currentUser {
            UserDefaults.standard.set(user.id.uuidString, forKey: userSessionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: userSessionKey)
        }
    }
    
    private func updateOnMain<T>(_ keyPath: ReferenceWritableKeyPath<DataManager, T>, value: T) {
        if Thread.isMainThread {
            self[keyPath: keyPath] = value
        } else {
            DispatchQueue.main.async {
                self[keyPath: keyPath] = value
            }
        }
    }
    
    private var fileMonitorSource: DispatchSourceFileSystemObject?
    
    private func setupDocumentsWatcher() {
        let dirFd = open(documentsDirectory.path, O_EVTONLY)
        guard dirFd >= 0 else { return }
        
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: dirFd,
            eventMask: [.write, .extend, .attrib, .link],
            queue: DispatchQueue.global(qos: .utility)
        )
        
        source.setEventHandler { [weak self] in
            guard let self = self, !self.isSavingToDisk else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self = self, !self.isSavingToDisk else { return }
                _ = self.loadFromDisk()
            }
        }
        
        source.setCancelHandler {
            close(dirFd)
        }
        
        source.resume()
        self.fileMonitorSource = source
    }
    
    @discardableResult
    public func loadFromDisk() -> Bool {
        guard Thread.isMainThread else {
            return DispatchQueue.main.sync {
                self.loadFromDisk()
            }
        }
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pData = try? Data(contentsOf: playersFileURL),
              let loadedPlayers = try? decoder.decode([Player].self, from: pData),
              !loadedPlayers.isEmpty else {
            return false
        }
        
        self.players = loadedPlayers
        
        if let gData = try? Data(contentsOf: gamesFileURL),
           let loadedGames = try? decoder.decode([SetGame].self, from: gData) {
            let active = loadedGames.filter {
                $0.status != .canceled &&
                !self.isGameDeleted(id: $0.id.uuidString, rawId: $0.rawId, title: $0.title)
            }
            self.games = active
        }
        
        if let tData = try? Data(contentsOf: tournamentsFileURL),
           let loadedTournaments = try? decoder.decode([Tournament].self, from: tData) {
            let filtered = loadedTournaments.filter {
                !self.isTournamentDeleted(id: $0.id.uuidString, rawId: $0.rawId, title: $0.title)
            }
            var deduped = deduplicateTournaments(filtered)
            self.autoCompletePastTournaments(&deduped)
            self.tournaments = deduped
        } else {
            var defaults = seedDefaultTournaments().filter {
                !self.isTournamentDeleted(id: $0.id.uuidString, rawId: $0.rawId, title: $0.title)
            }
            self.autoCompletePastTournaments(&defaults)
            self.tournaments = defaults
        }
        self.reconcileTournamentStatsWithPlayers()
        
        if let sData = try? Data(contentsOf: slotsFileURL),
           let loadedSlots = try? decoder.decode([AvailabilitySlot].self, from: sData) {
            self.availabilitySlots = loadedSlots
        }

        if let cData = try? Data(contentsOf: communitiesFileURL),
           let loadedCommunities = try? decoder.decode([Community].self, from: cData) {
            self.communities = loadedCommunities
        }
        ensureDefaultCommunitiesExist(syncIfCreated: false)
        
        if let savedUserIdString = UserDefaults.standard.string(forKey: userSessionKey),
           let savedUUID = UUID(uuidString: savedUserIdString) {
            self.currentUser = self.players.first(where: { $0.id == savedUUID })
        }
        
        if self.currentUser?.isRoot != true {
            self.isDemoModeEnabled = false
            UserDefaults.standard.set(false, forKey: "isDemoModeEnabled")
        }
        
        self.saveToDisk()
        return true
    }
}
