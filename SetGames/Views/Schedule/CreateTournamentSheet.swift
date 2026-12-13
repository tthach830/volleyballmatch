import SwiftUI

public struct CreateTournamentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var dataManager: DataManager
    let tournamentToEdit: Tournament?
    let defaultCommunityId: UUID?
    
    @State private var title: String
    @State private var location: String
    @State private var selectedDate: Date
    @State private var courtsString: String
    @State private var maxTeamsPerDivision: Int
    @State private var selectedDivisions: Set<TournamentDivisionCategory>
    @State private var notes: String
    @State private var selectedTeamFormat: TournamentTeamFormat
    @State private var selectedCoHostIds: [UUID]
    @State private var playoffAdvanceMode: PlayoffAdvanceMode
    @State private var showCoHostPicker: Bool = false
    @State private var showAlert: Bool = false
    @State private var alertMessage: String = ""

    // Community & Membership Options
    @State private var selectedCommunityId: UUID?
    @State private var isMembersOnly: Bool

    // Payment & Promo Code Options
    @State private var isPaid: Bool
    @State private var teamFeeText: String
    @State private var freeAgentFeeText: String
    @State private var hasEarlyBird: Bool
    @State private var earlyBirdTeamFeeText: String
    @State private var earlyBirdFreeAgentFeeText: String
    @State private var earlyBirdDeadline: Date
    @State private var didCustomizeEarlyBirdDeadline: Bool = false
    @State private var venmoHandle: String
    @State private var zelleContact: String
    @State private var cardPaymentUrl: String
    @State private var paymentInstructions: String
    @State private var promoCodes: [TournamentPromoCode]
    @State private var newPromoCode: String = ""
    @State private var newPromoDiscountType: String = "percent"
    @State private var newPromoValueText: String = "20"
    @State private var newPromoMaxUsesText: String = ""
    @State private var newPromoHasExpiry: Bool = false
    @State private var newPromoExpiresAt: Date = Date().addingTimeInterval(86400 * 30)
    
    // Sample / Demo Tournament Options
    @State private var isDemoTournament: Bool = false
    @State private var demoTeamCount: Int = 4
    @State private var demoDivision: TournamentDivisionCategory = .coedNovice2v2
    
    public init(dataManager: DataManager, tournamentToEdit: Tournament? = nil, defaultCommunityId: UUID? = nil) {
        self.dataManager = dataManager
        self.tournamentToEdit = tournamentToEdit
        self.defaultCommunityId = defaultCommunityId
        
        if let t = tournamentToEdit {
            _title = State(initialValue: t.title)
            _location = State(initialValue: t.location)
            _selectedDate = State(initialValue: t.date)
            _courtsString = State(initialValue: t.courts.joined(separator: ", "))
            _maxTeamsPerDivision = State(initialValue: t.maxTeamsPerDivision)
            _selectedDivisions = State(initialValue: Set(t.allowedDivisions))
            _notes = State(initialValue: t.notes)
            _selectedTeamFormat = State(initialValue: t.teamFormat)
            _selectedCoHostIds = State(initialValue: t.coHostPlayerIds)
            _playoffAdvanceMode = State(initialValue: t.playoffAdvanceMode)
            _selectedCommunityId = State(initialValue: t.communityId)
            _isMembersOnly = State(initialValue: t.isMembersOnly)
            _isPaid = State(initialValue: t.paymentConfig?.isPaid ?? false)
            _teamFeeText = State(initialValue: (t.paymentConfig?.teamFee ?? 0) > 0 ? String(format: "%.0f", t.paymentConfig?.teamFee ?? 0) : "80")
            _freeAgentFeeText = State(initialValue: (t.paymentConfig?.freeAgentFee ?? 0) > 0 ? String(format: "%.0f", t.paymentConfig?.freeAgentFee ?? 0) : "35")
            let ebTeam = t.paymentConfig?.earlyBirdTeamFee ?? 0
            let ebFA = t.paymentConfig?.earlyBirdFreeAgentFee ?? 0
            let hasEB = ebTeam > 0 || ebFA > 0 || t.paymentConfig?.earlyBirdDeadline != nil
            _hasEarlyBird = State(initialValue: hasEB)
            _earlyBirdTeamFeeText = State(initialValue: ebTeam > 0 ? String(format: "%.0f", ebTeam) : "70")
            _earlyBirdFreeAgentFeeText = State(initialValue: ebFA > 0 ? String(format: "%.0f", ebFA) : "25")
            let defaultEbDate = Calendar.current.date(byAdding: .day, value: -14, to: t.date) ?? t.date.addingTimeInterval(-86400 * 14)
            _earlyBirdDeadline = State(initialValue: t.paymentConfig?.earlyBirdDeadline ?? defaultEbDate)
            _didCustomizeEarlyBirdDeadline = State(initialValue: t.paymentConfig?.earlyBirdDeadline != nil)
            _venmoHandle = State(initialValue: t.paymentConfig?.venmoHandle ?? "")
            _zelleContact = State(initialValue: t.paymentConfig?.zelleContact ?? "")
            _cardPaymentUrl = State(initialValue: t.paymentConfig?.cardPaymentUrl ?? "")
            _paymentInstructions = State(initialValue: t.paymentConfig?.paymentInstructions ?? "")
            _promoCodes = State(initialValue: t.promoCodes)
        } else {
            _title = State(initialValue: "")
            _location = State(initialValue: "Main Beach")
            _selectedDate = State(initialValue: Date().addingTimeInterval(86400 * 3))
            _courtsString = State(initialValue: "Court #1, Court #2, Court #3, Court #4")
            _maxTeamsPerDivision = State(initialValue: 8)
            _selectedDivisions = State(initialValue: Set(TournamentDivisionCategory.allCases))
            _notes = State(initialValue: "Double elimination beach doubles tournament. Rally score to 21, switch sides every 7 points.")
            _selectedTeamFormat = State(initialValue: .doubles2v2)
            _selectedCoHostIds = State(initialValue: [])
            _playoffAdvanceMode = State(initialValue: .allTeams)
            _selectedCommunityId = State(initialValue: defaultCommunityId)
            _isMembersOnly = State(initialValue: false)
            _isPaid = State(initialValue: false)
            _teamFeeText = State(initialValue: "80")
            _freeAgentFeeText = State(initialValue: "35")
            let initDate = Date().addingTimeInterval(86400 * 21)
            _selectedDate = State(initialValue: initDate)
            _hasEarlyBird = State(initialValue: false)
            _earlyBirdTeamFeeText = State(initialValue: "70")
            _earlyBirdFreeAgentFeeText = State(initialValue: "25")
            let defaultEbDate = Calendar.current.date(byAdding: .day, value: -14, to: initDate) ?? Date().addingTimeInterval(86400 * 7)
            _earlyBirdDeadline = State(initialValue: defaultEbDate)
            _venmoHandle = State(initialValue: "")
            _zelleContact = State(initialValue: "")
            _cardPaymentUrl = State(initialValue: "")
            _paymentInstructions = State(initialValue: "")
            _promoCodes = State(initialValue: [])
        }
    }
    
    private var excludedPickerIds: Set<UUID> {
        var excluded = Set(selectedCoHostIds)
        if let uid = dataManager.currentUser?.id {
            _ = excluded.insert(uid)
        }
        if let hostId = tournamentToEdit?.hostPlayerId {
            _ = excluded.insert(hostId)
        }
        return excluded
    }
    
    public var body: some View {
        NavigationStack {
            Form {
                Section("Tournament Info") {
                    TextField("Tournament Title (e.g. Santa Cruz Beach Open)", text: $title)
                    
                    Picker("Beach Location", selection: $location) {
                        Text("Main Beach (Santa Cruz)").tag("Main Beach")
                        Text("Dream Inn (Santa Cruz)").tag("Dream Inn")
                        Text("Harbor Beach (Santa Cruz)").tag("Harbor Beach")
                        Text("Capitola Beach").tag("Capitola Beach")
                        Text("Twin Lakes Beach").tag("Twin Lakes Beach")
                        Text("Manhattan Beach Pier").tag("Manhattan Beach Pier")
                        Text("Hermosa Beach 22nd St").tag("Hermosa Beach 22nd St")
                    }
                    
                    DatePicker("Date & Start Time", selection: $selectedDate, in: Date()...)
                        .onChange(of: selectedDate) { newDate in
                            if !didCustomizeEarlyBirdDeadline {
                                earlyBirdDeadline = Calendar.current.date(byAdding: .day, value: -14, to: newDate) ?? newDate.addingTimeInterval(-86400 * 14)
                            }
                        }
                    
                    TextField("Courts (comma-separated)", text: $courtsString)
                    
                    Stepper("Max Teams per Division: \(maxTeamsPerDivision)", value: $maxTeamsPerDivision, in: 4...32, step: 4)
                }
                
                Section("Playoffs Qualification") {
                    Picker("Playoff Format", selection: $playoffAdvanceMode) {
                        ForEach(PlayoffAdvanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    Text(playoffAdvanceMode.description)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }
                
                Section("Co-Hosts (Optional)") {
                    if selectedCoHostIds.isEmpty {
                        Text("No co-hosts added. Co-hosts have permission to generate pools, enter match scores, and run the tournament.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(selectedCoHostIds, id: \.self) { coHostId in
                            if let player = dataManager.players.first(where: { $0.id == coHostId }) {
                                HStack(spacing: 10) {
                                    PlayerAvatarView(player: player, dimension: 32)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(player.displayName)
                                            .font(.subheadline)
                                            .fontWeight(.semibold)
                                        Text("\(player.gender.capitalized) • \(player.homeBeach)")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        selectedCoHostIds.removeAll { $0 == coHostId }
                                    } label: {
                                        Image(systemName: "minus.circle.fill")
                                            .foregroundColor(.red)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    
                    Button {
                        showCoHostPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.badge.plus")
                            Text("Add Co-Host")
                                .fontWeight(.medium)
                        }
                        .font(.subheadline)
                        .foregroundColor(.cyan)
                    }
                }

                Section("Divisions Offered") {
                    ForEach(TournamentDivisionCategory.allCases) { div in
                        Toggle(isOn: Binding(
                            get: { selectedDivisions.contains(div) },
                            set: { isSelected in
                                if isSelected {
                                    selectedDivisions.insert(div)
                                } else {
                                    selectedDivisions.remove(div)
                                }
                            }
                        )) {
                            HStack {
                                Text(div.icon)
                                Text(div.displayName)
                                    .fontWeight(.medium)
                            }
                        }
                    }
                }
                
                Section("Community & Access") {
                    Picker("Host Community", selection: $selectedCommunityId) {
                        Text("Open / No Community").tag(Optional<UUID>.none)
                        ForEach(dataManager.communities) { comm in
                            Text("\(comm.icon) \(comm.name)").tag(Optional(comm.id))
                        }
                    }

                    if selectedCommunityId != nil {
                        Toggle(isOn: $isMembersOnly) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Require Community Membership")
                                    .font(.subheadline.weight(.semibold))
                                Text("Non-members must tap Join Community to register")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section("Entry Fee & Payments") {
                    Toggle("Charge Entry Fee", isOn: $isPaid)
                    if isPaid {
                        HStack {
                            Text("Team Fee ($)")
                            Spacer()
                            TextField("60", text: $teamFeeText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                        HStack {
                            Text("Free Agent Fee ($)")
                            Spacer()
                            TextField("35", text: $freeAgentFeeText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                        Toggle("🐦 Early Bird Pricing (2 wks before)", isOn: $hasEarlyBird)
                        if hasEarlyBird {
                            HStack {
                                Text("Early Bird Team ($)")
                                Spacer()
                                TextField("70", text: $earlyBirdTeamFeeText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 90)
                            }
                            HStack {
                                Text("Early Bird Free Agent ($)")
                                Spacer()
                                TextField("25", text: $earlyBirdFreeAgentFeeText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 90)
                            }
                            DatePicker(
                                "Early Bird Cutoff",
                                selection: Binding(
                                    get: { earlyBirdDeadline },
                                    set: {
                                        earlyBirdDeadline = $0
                                        didCustomizeEarlyBirdDeadline = true
                                    }
                                ),
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            Text("Switches to regular fee ($\(teamFeeText)/team) after this deadline.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        TextField("Venmo @Handle (optional)", text: $venmoHandle)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Zelle Phone or Email (optional)", text: $zelleContact)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Credit Card Link (Stripe URL, optional)", text: $cardPaymentUrl)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Payment Note / Instructions (optional)", text: $paymentInstructions)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("PROMO CODES")
                                .font(.caption2.bold())
                                .foregroundColor(.orange)

                            ForEach(promoCodes) { promo in
                                HStack {
                                    Text(promo.code)
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.orange.opacity(0.15))
                                        .foregroundColor(.orange)
                                        .cornerRadius(6)
                                    Text(promo.discountBadgeText)
                                        .font(.caption)
                                    if let maxU = promo.maxUses, maxU > 0 {
                                        Text("(\(promo.usedCount)/\(maxU))")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if let exp = promo.expiresAt {
                                        Text("Exp \(exp.formatted(date: .numeric, time: .omitted))")
                                            .font(.caption2)
                                            .foregroundColor(promo.isExpired ? .red : .secondary)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        promoCodes.removeAll { $0.id == promo.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack(spacing: 6) {
                                TextField("Code (e.g. NOATTITUDE)", text: $newPromoCode)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(.roundedBorder)
                                Picker("", selection: $newPromoDiscountType) {
                                    Text("%").tag("percent")
                                    Text("$").tag("fixed")
                                    Text("Free").tag("free")
                                }
                                .labelsHidden()
                                .frame(width: 72)

                                if newPromoDiscountType != "free" {
                                    TextField("Amt", text: $newPromoValueText)
                                        .keyboardType(.decimalPad)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 55)
                                }

                                Button("Add") {
                                    let code = newPromoCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                    guard !code.isEmpty else { return }
                                    let val = Double(newPromoValueText) ?? 0
                                    let maxU = Int(newPromoMaxUsesText)
                                    promoCodes.removeAll { $0.code == code }
                                    promoCodes.append(
                                        TournamentPromoCode(
                                            code: code,
                                            discountType: newPromoDiscountType,
                                            discountValue: newPromoDiscountType == "free" ? 100 : val,
                                            maxUses: maxU,
                                            expiresAt: newPromoHasExpiry ? newPromoExpiresAt : nil
                                        )
                                    )
                                    newPromoCode = ""
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .disabled(newPromoCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }

                            TextField("Optional Max Uses (blank = unlimited)", text: $newPromoMaxUsesText)
                                .keyboardType(.numberPad)
                                .font(.caption)

                            Toggle("Set Expiration Date", isOn: $newPromoHasExpiry)
                                .font(.caption)
                            if newPromoHasExpiry {
                                DatePicker("Expires", selection: $newPromoExpiresAt, displayedComponents: [.date, .hourAndMinute])
                                    .font(.caption)
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Section("Format & Notes") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                }
                
                if tournamentToEdit == nil {
                    Section("Demo & Testing Mode") {
                        Toggle(isOn: $isDemoTournament) {
                            HStack(spacing: 8) {
                                Image(systemName: "flask.fill")
                                    .foregroundColor(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Create Sample / Demo Tournament")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                    Text("Pre-fill with X sample teams for instant testing")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        
                        if isDemoTournament {
                            Stepper("Number of Demo Teams (X): \(demoTeamCount)", value: $demoTeamCount, in: 2...32, step: 1)
                            
                            if selectedDivisions.count > 1 {
                                Picker("Division for Demo Teams", selection: $demoDivision) {
                                    ForEach(Array(selectedDivisions)) { div in
                                        Text(div.displayName).tag(div)
                                    }
                                }
                            }
                            
                            Text("Automatically populates this tournament with \(demoTeamCount) demo teams and players in \(selectedDivisions.contains(demoDivision) ? demoDivision.displayName : (selectedDivisions.first?.displayName ?? "the selected division")) so you can immediately test pool play, brackets, scorekeeping, and standings.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(tournamentToEdit != nil ? "Edit Tournament" : "Host New Tournament")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tournamentToEdit != nil ? "Save" : "Create") {
                        saveTournament()
                    }
                    .fontWeight(.bold)
                    .foregroundColor(.orange)
                }
            }
            .sheet(isPresented: $showCoHostPicker) {
                CoHostPickerSheet(
                    dataManager: dataManager,
                    excludedIds: excludedPickerIds,
                    onSelect: { player in
                        if !selectedCoHostIds.contains(player.id) {
                            selectedCoHostIds.append(player.id)
                        }
                        showCoHostPicker = false
                    }
                )
            }
            .alert("Notice", isPresented: $showAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
        }
    }
    
    private func saveTournament() {
        var trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTitle.isEmpty && isDemoTournament {
            trimmedTitle = "Sample Beach Open (\(demoTeamCount) Teams)"
        }
        if trimmedTitle.isEmpty {
            alertMessage = "Please enter a title for the tournament."
            showAlert = true
            return
        }
        
        if selectedDivisions.isEmpty {
            alertMessage = "Please select at least one division."
            showAlert = true
            return
        }
        
        let courts = courtsString.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let resolvedCommName: String = {
            if let cid = selectedCommunityId {
                return dataManager.community(id: cid)?.name ?? "No Attitude Beach Volleyball"
            }
            return ""
        }()

        let paymentConfig = TournamentPaymentConfig(
            isPaid: isPaid,
            teamFee: isPaid ? (Double(teamFeeText) ?? 0) : 0,
            freeAgentFee: isPaid ? (Double(freeAgentFeeText) ?? 0) : 0,
            earlyBirdTeamFee: (isPaid && hasEarlyBird) ? Double(earlyBirdTeamFeeText) : nil,
            earlyBirdFreeAgentFee: (isPaid && hasEarlyBird) ? Double(earlyBirdFreeAgentFeeText) : nil,
            earlyBirdDeadline: (isPaid && hasEarlyBird) ? earlyBirdDeadline : nil,
            venmoHandle: venmoHandle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : venmoHandle.trimmingCharacters(in: .whitespacesAndNewlines),
            zelleContact: zelleContact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : zelleContact.trimmingCharacters(in: .whitespacesAndNewlines),
            cardPaymentUrl: cardPaymentUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : cardPaymentUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            paymentInstructions: paymentInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : paymentInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        
        if let existing = tournamentToEdit {
            let result = dataManager.updateTournament(
                id: existing.id,
                title: trimmedTitle,
                date: selectedDate,
                location: location,
                courts: courts.isEmpty ? ["Court #1", "Court #2"] : courts,
                allowedDivisions: Array(selectedDivisions),
                maxTeamsPerDivision: maxTeamsPerDivision,
                notes: notes,
                teamFormat: selectedTeamFormat,
                coHostPlayerIds: selectedCoHostIds,
                playoffAdvanceMode: playoffAdvanceMode,
                communityId: selectedCommunityId,
                communityName: resolvedCommName,
                isMembersOnly: selectedCommunityId != nil ? isMembersOnly : false,
                paymentConfig: paymentConfig,
                promoCodes: isPaid ? promoCodes : []
            )
            if !result.success {
                alertMessage = result.message
                showAlert = true
                return
            }
        } else {
            let chosenDiv = selectedDivisions.contains(demoDivision) ? demoDivision : (selectedDivisions.first ?? .coedNovice2v2)
            dataManager.createTournament(
                title: trimmedTitle,
                date: selectedDate,
                location: location,
                courts: courts.isEmpty ? ["Court #1", "Court #2"] : courts,
                allowedDivisions: Array(selectedDivisions),
                maxTeamsPerDivision: maxTeamsPerDivision,
                notes: notes,
                teamFormat: selectedTeamFormat,
                coHostPlayerIds: selectedCoHostIds,
                playoffAdvanceMode: playoffAdvanceMode,
                communityId: selectedCommunityId,
                communityName: resolvedCommName.isEmpty ? nil : resolvedCommName,
                isMembersOnly: selectedCommunityId != nil ? isMembersOnly : false,
                paymentConfig: paymentConfig,
                promoCodes: isPaid ? promoCodes : [],
                demoTeamCount: isDemoTournament ? demoTeamCount : nil,
                demoDivision: isDemoTournament ? chosenDiv : nil
            )
        }
        
        dismiss()
    }
}

// MARK: - Co-Host Picker Sheet
public struct CoHostPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var dataManager: DataManager
    let excludedIds: Set<UUID>
    let onSelect: (Player) -> Void
    
    @State private var searchQuery: String = ""
    
    private var eligiblePlayers: [Player] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryDigits = trimmed.filter { $0.isNumber }
        
        return dataManager.players.filter { player in
            guard !excludedIds.contains(player.id) else { return false }
            if trimmed.isEmpty { return true }
            
            // 1. Phone number match (digit substring or exact text)
            let playerDigits = player.phoneNumber.filter { $0.isNumber }
            if !queryDigits.isEmpty && playerDigits.contains(queryDigits) {
                return true
            }
            if player.phoneNumber.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            
            // 2. Nickname match
            if !player.nickname.isEmpty && player.nickname.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            
            // 3. First name or full name match
            if player.firstName.localizedCaseInsensitiveContains(trimmed) ||
               player.name.localizedCaseInsensitiveContains(trimmed) ||
               player.displayName.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            
            // 4. Home beach match
            if player.homeBeach.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            
            return false
        }
    }
    
    public var body: some View {
        NavigationStack {
            List(eligiblePlayers) { player in
                Button {
                    onSelect(player)
                } label: {
                    HStack(spacing: 12) {
                        PlayerAvatarView(player: player, dimension: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(player.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                if !player.nickname.isEmpty && player.nickname.lowercased() != "player" && player.nickname.lowercased() != player.firstName.lowercased() {
                                    Text("\"\(player.nickname)\"")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.orange)
                                }
                            }
                            HStack(spacing: 8) {
                                if !player.phoneNumber.isEmpty {
                                    HStack(spacing: 3) {
                                        Image(systemName: "phone.fill")
                                            .font(.system(size: 9))
                                        Text(player.formattedPhoneNumber)
                                    }
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                }
                                Text("\(player.gender.capitalized) • \(player.homeBeach)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        RatingBadge(rating: player.rating)
                    }
                    .padding(.vertical, 4)
                }
            }
            .searchable(text: $searchQuery, prompt: "Search by phone #, first name, or nickname...")
            .navigationTitle("Select Co-Host")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
