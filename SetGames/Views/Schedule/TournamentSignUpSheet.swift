import SwiftUI
import UIKit

public struct TournamentSignUpSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject var dataManager: DataManager
    let tournament: Tournament
    let preselectedDivision: TournamentDivisionCategory?
    
    @State private var selectedDivision: TournamentDivisionCategory
    public enum ActivePartnerPickerSlot: Identifiable {
        case teammate2
        case teammate3
        case teammate4
        
        public var id: String {
            switch self {
            case .teammate2: return "teammate2"
            case .teammate3: return "teammate3"
            case .teammate4: return "teammate4"
            }
        }
    }
    
    @State private var registrationType: RegistrationType = .team
    @State private var teamName: String = ""
    @State private var selectedPartner: Player? = nil
    @State private var selectedPartner2: Player? = nil
    @State private var selectedPartner3: Player? = nil
    @State private var partner2ManualName: String = ""
    @State private var partner3ManualName: String = ""
    @State private var partner4ManualName: String = ""
    @State private var freeAgentNotes: String = ""
    @State private var activePartnerPickerSlot: ActivePartnerPickerSlot? = nil
    @State private var partnerSearchQuery: String = ""
    @State private var showAlert: Bool = false
    @State private var alertMessage: String = ""

    // Community opt-in / gate
    @State private var joinCommunityOptIn: Bool = true

    // Payment & Promo checkout state
    @State private var promoInput: String = ""
    @State private var appliedPromo: TournamentPromoCode? = nil
    @State private var promoDiscount: Double = 0
    @State private var promoStatusMessage: String? = nil
    @State private var promoStatusIsError: Bool = false
    @State private var selectedPaymentMethod: String = "venmo"
    @State private var paymentReference: String = ""
    @State private var copiedZelleFeedback: Bool = false
    
    public enum RegistrationType: String, CaseIterable {
        case team = "2-Player Team"
        case team4 = "4-Player Team"
        case freeAgent = "Solo Free Agent"
    }
    
    public init(dataManager: DataManager, tournament: Tournament, preselectedDivision: TournamentDivisionCategory? = nil) {
        self.dataManager = dataManager
        self.tournament = tournament
        self.preselectedDivision = preselectedDivision
        
        let initialDiv: TournamentDivisionCategory
        if let pre = preselectedDivision, tournament.allowedDivisions.contains(pre) {
            initialDiv = pre
        } else if let firstAllowed = tournament.allowedDivisions.first {
            initialDiv = firstAllowed
        } else {
            initialDiv = .coedNovice2v2
        }
        _selectedDivision = State(initialValue: initialDiv)
        _registrationType = State(initialValue: initialDiv.isQuads ? .team4 : .team)
    }
    
    private var currentDivision: TournamentDivisionCategory? {
        selectedDivision
    }
    
    private var isDivisionAllowed: Bool {
        tournament.allowedDivisions.contains(selectedDivision)
    }

    private var communityObj: Community? {
        dataManager.community(id: tournament.communityId)
    }

    private var isUserCommunityMember: Bool {
        guard let cid = tournament.communityId else { return true }
        return dataManager.isPlayerMember(of: cid)
    }

    private var isBlockedByMembersOnly: Bool {
        tournament.communityId != nil && tournament.isMembersOnly && !isUserCommunityMember
    }

    private var baseEntryFee: Double {
        guard let cfg = tournament.paymentConfig, cfg.isPaid else { return 0 }
        return registrationType == .freeAgent
            ? cfg.currentFreeAgentFee(for: tournament.date)
            : cfg.currentTeamFee(for: tournament.date)
    }

    private var regularEntryFee: Double {
        guard let cfg = tournament.paymentConfig, cfg.isPaid else { return 0 }
        return registrationType == .freeAgent ? cfg.freeAgentFee : cfg.teamFee
    }

    private var finalEntryFee: Double {
        max(0, ((baseEntryFee - promoDiscount) * 100).rounded() / 100.0)
    }

    private var defaultPaymentMethodForTournament: String {
        guard let cfg = tournament.paymentConfig else { return "cash" }
        if cfg.cleanVenmoHandle != nil { return "venmo" }
        if cfg.normalizedCardURL != nil { return "card" }
        if !(cfg.zelleContact?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) { return "zelle" }
        return "cash"
    }
    
    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    
                    // Tournament Header Banner
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("TOURNAMENT REGISTRATION")
                                .font(.system(size: 11, weight: .black))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.orange.opacity(0.2)))
                                .foregroundColor(.orange)
                            Spacer()
                            Text(tournament.formattedDate)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Text(tournament.title)
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                        
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.caption)
                                .foregroundColor(.cyan)
                            Text(tournament.location)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                    .padding(16)
                    .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                    .cornerRadius(18)
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    .padding(.horizontal)

                    // COMMUNITY CARD (Opt-in or Members-Only Gate)
                    if let cid = tournament.communityId {
                        let commDisplayName = communityObj?.name ?? tournament.communityName ?? "No Attitude Beach Volleyball"
                        let commIcon = communityObj?.icon ?? "🌴"
                        VStack(alignment: .leading, spacing: 10) {
                            if isUserCommunityMember {
                                HStack(spacing: 8) {
                                    Text(commIcon)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(commDisplayName)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                        Text("✅ Verified Community Member")
                                            .font(.caption2.bold())
                                            .foregroundColor(.green)
                                    }
                                    Spacer()
                                }
                            } else if tournament.isMembersOnly {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        Text("🔒")
                                            .font(.title3)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Members-Only: \(commDisplayName)")
                                                .font(.subheadline.bold())
                                                .foregroundColor(.white)
                                            Text("Join this community with 1 tap to unlock tournament registration.")
                                                .font(.caption2)
                                                .foregroundColor(.white.opacity(0.75))
                                        }
                                    }
                                    Button {
                                        dataManager.joinCommunity(communityId: cid)
                                    } label: {
                                        Text("Join \(commDisplayName)")
                                            .font(.caption.bold())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                            .background(Color.teal)
                                            .foregroundColor(.white)
                                            .cornerRadius(10)
                                    }
                                }
                            } else {
                                Toggle(isOn: $joinCommunityOptIn) {
                                    HStack(spacing: 8) {
                                        Text(commIcon)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Join \(commDisplayName)")
                                                .font(.subheadline.bold())
                                                .foregroundColor(.white)
                                            Text("Become a member when submitting signup")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                                .tint(.teal)
                            }
                        }
                        .padding(14)
                        .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                        .cornerRadius(16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isBlockedByMembersOnly ? Color.purple.opacity(0.6) : Color.teal.opacity(0.35), lineWidth: 1)
                        )
                        .padding(.horizontal)
                    }
                    
                    // SECTION 1: DIVISION SELECTION
                    VStack(alignment: .leading, spacing: 14) {
                        Text("1. SELECT DIVISION")
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.orange)
                            .padding(.horizontal)
                        
                        // Division Options Grid/List
                        VStack(spacing: 10) {
                            let availableDivs = tournament.allowedDivisions.isEmpty ? TournamentDivisionCategory.allCases : tournament.allowedDivisions
                            ForEach(availableDivs) { div in
                                let isOffered = tournament.allowedDivisions.isEmpty || tournament.allowedDivisions.contains(div)
                                let isSelected = selectedDivision == div
                                
                                Button {
                                    if isOffered {
                                        selectedDivision = div
                                        if div.isQuads {
                                            if registrationType != .freeAgent {
                                                registrationType = .team4
                                            }
                                        } else {
                                            if registrationType != .freeAgent {
                                                registrationType = .team
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(div.icon)
                                            .font(.title2)
                                        
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(div.displayName)
                                                    .font(.subheadline)
                                                    .fontWeight(.bold)
                                                    .foregroundColor(isSelected ? .white : (isOffered ? .white.opacity(0.9) : .white.opacity(0.4)))
                                                
                                                if div.isNovice {
                                                    Text("NO SANDBAGGING")
                                                        .font(.system(size: 8, weight: .black))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(Color.green.opacity(0.25)))
                                                        .foregroundColor(.green)
                                                }
                                            }
                                            
                                            Text(div.isQuads ? "4-Player Quads • Coed" : (div.genderCategory == .male ? "2-Player Doubles • Men's" : "2-Player Doubles • Coed"))
                                                .font(.caption2)
                                                .foregroundColor(isSelected ? .orange.opacity(0.9) : .secondary)
                                        }
                                        
                                        Spacer()
                                        
                                        if isOffered {
                                            Text(tournament.registrationStatus(for: div))
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Capsule().fill(Color.blue.opacity(0.2)))
                                                .foregroundColor(.cyan)
                                            
                                            if isSelected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundColor(.orange)
                                                    .font(.title3)
                                            }
                                        } else {
                                            Text("Not Offered")
                                                .font(.system(size: 10, weight: .bold))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 3)
                                                .background(Capsule().fill(Color.red.opacity(0.15)))
                                                .foregroundColor(.red.opacity(0.7))
                                        }
                                    }
                                    .padding(14)
                                    .background(isSelected ? Color.orange.opacity(0.2) : Color(red: 0.12, green: 0.14, blue: 0.19))
                                    .cornerRadius(14)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14)
                                            .stroke(isSelected ? Color.orange : Color.white.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(!isOffered)
                                .opacity(isOffered ? 1.0 : 0.45)
                            }
                        }
                        .padding(.horizontal)
                    }
                    
                    Divider().background(Color.white.opacity(0.1))
                    
                    // SECTION 2: REGISTRATION TYPE (Team vs Free Agent)
                    VStack(alignment: .leading, spacing: 14) {
                        Text("2. REGISTRATION TYPE")
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.orange)
                            .padding(.horizontal)
                        
                        if selectedDivision.isQuads {
                            Picker("Registration Type", selection: $registrationType) {
                                Text("4-Player Team").tag(RegistrationType.team4)
                                Text("Solo Free Agent").tag(RegistrationType.freeAgent)
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal)
                            .onAppear { registrationType = .team4 }
                        } else {
                            Picker("Registration Type", selection: $registrationType) {
                                Text("2-Player Team").tag(RegistrationType.team)
                                Text("Solo Free Agent").tag(RegistrationType.freeAgent)
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal)
                            .onAppear { registrationType = .team }
                        }
                        
                        if registrationType == .team || registrationType == .team4 {
                            // Team Name Input
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Team Name (Optional)")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)
                                
                                TextField("e.g. Setting Ducks, Sand Storm", text: $teamName)
                                    .padding(12)
                                    .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                                    .foregroundColor(.white)
                                    .cornerRadius(12)
                            }
                            .padding(.horizontal)
                            
                            // Partner Selection (Teammate 2)
                            PartnerSlotCard(
                                title: "Your Partner (Teammate 2)",
                                selectedPlayer: $selectedPartner,
                                manualName: $partner2ManualName,
                                onOpenDirectory: { activePartnerPickerSlot = .teammate2 },
                                defaultRating: selectedDivision.isNovice ? .novice : .intermediate,
                                dataManager: dataManager
                            )
                            .padding(.horizontal)
                            
                            // Additional teammates for 4v4 Quads
                            if selectedDivision.isQuads {
                                PartnerSlotCard(
                                    title: "Teammate 3",
                                    selectedPlayer: $selectedPartner2,
                                    manualName: $partner3ManualName,
                                    onOpenDirectory: { activePartnerPickerSlot = .teammate3 },
                                    defaultRating: selectedDivision.isNovice ? .novice : .intermediate,
                                    dataManager: dataManager
                                )
                                .padding(.horizontal)
                                
                                PartnerSlotCard(
                                    title: "Teammate 4",
                                    selectedPlayer: $selectedPartner3,
                                    manualName: $partner4ManualName,
                                    onOpenDirectory: { activePartnerPickerSlot = .teammate4 },
                                    defaultRating: selectedDivision.isNovice ? .novice : .intermediate,
                                    dataManager: dataManager
                                )
                                .padding(.horizontal)
                            }
                            
                        } else {
                            // Free Agent Notes
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Free Agent Bio & Availability")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)
                                
                                TextField("e.g. Left-side hitter, solid blocker, ready to play!", text: $freeAgentNotes)
                                    .padding(12)
                                    .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                                    .foregroundColor(.white)
                                    .cornerRadius(12)
                                
                                Text("You will be placed in the Free Agent pool and paired by the tournament organizer or available solo players.")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal)
                        }
                    }

                    // SECTION 3: ENTRY FEE, PROMO CODE & PAYMENT
                    if let cfg = tournament.paymentConfig, cfg.isPaid, baseEntryFee > 0 {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("3. ENTRY FEE & PAYMENT")
                                .font(.system(size: 12, weight: .black))
                                .foregroundColor(.orange)

                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(registrationType == .freeAgent ? "Free Agent Entry Fee" : "Team Entry Fee")
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                        if cfg.isEarlyBirdActive(for: tournament.date),
                                           let cutoff = cfg.effectiveEarlyBirdDeadline(for: tournament.date) {
                                            Text("🐦 Early Bird until \(cutoff.formatted(date: .abbreviated, time: .shortened)) (Reg $\(Int(regularEntryFee)))")
                                                .font(.caption2.bold())
                                                .foregroundColor(.green)
                                        }
                                    }
                                    Spacer()
                                    if promoDiscount > 0 || (cfg.isEarlyBirdActive(for: tournament.date) && regularEntryFee > baseEntryFee) {
                                        Text("$\(String(format: "%.2f", promoDiscount > 0 ? baseEntryFee : regularEntryFee))")
                                            .font(.caption)
                                            .strikethrough()
                                            .foregroundColor(.secondary)
                                    }
                                    Text("$\(String(format: "%.2f", finalEntryFee))")
                                        .font(.title3.weight(.black))
                                        .foregroundColor(finalEntryFee == 0 ? .green : .orange)
                                }

                                // Promo Code Input
                                HStack(spacing: 8) {
                                    TextField("Promo Code", text: $promoInput)
                                        .textInputAutocapitalization(.characters)
                                        .autocorrectionDisabled()
                                        .padding(10)
                                        .background(Color.white.opacity(0.06))
                                        .foregroundColor(.white)
                                        .cornerRadius(10)

                                    Button("Apply") {
                                        applyPromoCode()
                                    }
                                    .font(.caption.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(Color.orange.opacity(0.25))
                                    .foregroundColor(.orange)
                                    .cornerRadius(10)
                                }

                                if let msg = promoStatusMessage {
                                    Text(msg)
                                        .font(.caption.bold())
                                        .foregroundColor(promoStatusIsError ? .red : .green)
                                }

                                if finalEntryFee > 0 {
                                    Divider().background(Color.white.opacity(0.1))

                                    Text("Select Payment Method")
                                        .font(.caption.bold())
                                        .foregroundColor(.secondary)

                                    HStack(spacing: 8) {
                                        if cfg.cleanVenmoHandle != nil {
                                            paymentMethodChip(id: "venmo", title: "Venmo", icon: "dollarsign.circle.fill")
                                        }
                                        if cfg.normalizedCardURL != nil {
                                            paymentMethodChip(id: "card", title: "Card", icon: "creditcard.fill")
                                        }
                                        if !(cfg.zelleContact?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                                            paymentMethodChip(id: "zelle", title: "Zelle", icon: "bolt.fill")
                                        }
                                        paymentMethodChip(id: "cash", title: "Beach/Cash", icon: "banknote.fill")
                                    }

                                    // Interactive Method Action Box
                                    if selectedPaymentMethod == "venmo", let cleanHandle = cfg.cleanVenmoHandle {
                                        Button {
                                            let note = "\(tournament.title) - \(teamName.isEmpty ? (dataManager.currentUser?.name ?? "Entry") : teamName)"
                                            if let appURL = cfg.venmoPayURL(amount: finalEntryFee, note: note) {
                                                openURL(appURL) { accepted in
                                                    if !accepted, let webURL = cfg.venmoWebURL(amount: finalEntryFee, note: note) {
                                                        openURL(webURL)
                                                    }
                                                }
                                            }
                                        } label: {
                                            HStack {
                                                Image(systemName: "arrow.up.right.square.fill")
                                                Text("Pay $\(String(format: "%.2f", finalEntryFee)) on Venmo (@\(cleanHandle))")
                                                    .fontWeight(.bold)
                                            }
                                            .font(.caption)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(Color.blue)
                                            .foregroundColor(.white)
                                            .cornerRadius(10)
                                        }
                                    } else if selectedPaymentMethod == "card", let cardURL = cfg.normalizedCardURL {
                                        Button {
                                            openURL(cardURL)
                                        } label: {
                                            HStack {
                                                Image(systemName: "creditcard.fill")
                                                Text("Pay $\(String(format: "%.2f", finalEntryFee)) via Credit Card Link")
                                                    .fontWeight(.bold)
                                            }
                                            .font(.caption)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(Color.indigo)
                                            .foregroundColor(.white)
                                            .cornerRadius(10)
                                        }
                                    } else if selectedPaymentMethod == "zelle", let zelle = cfg.zelleContact {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("Send $\(String(format: "%.2f", finalEntryFee)) via Zelle to:")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                Text(zelle)
                                                    .font(.subheadline.bold())
                                                    .foregroundColor(.white)
                                            }
                                            Spacer()
                                            Button(copiedZelleFeedback ? "Copied ✓" : "Copy") {
                                                UIPasteboard.general.string = zelle
                                                copiedZelleFeedback = true
                                            }
                                            .font(.caption.bold())
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(Color.purple.opacity(0.25))
                                            .foregroundColor(.purple)
                                            .cornerRadius(8)
                                        }
                                        .padding(10)
                                        .background(Color.white.opacity(0.05))
                                        .cornerRadius(10)
                                    }

                                    if let instr = cfg.paymentInstructions, !instr.isEmpty {
                                        Text("Organizer Note: \(instr)")
                                            .font(.caption2)
                                            .foregroundColor(.white.opacity(0.75))
                                    }

                                    TextField("Payment ref / Venmo @ or last 4 digits (optional)", text: $paymentReference)
                                        .padding(10)
                                        .background(Color.white.opacity(0.06))
                                        .foregroundColor(.white)
                                        .cornerRadius(10)
                                        .font(.caption)

                                    Text("Registration submits as Pending Payment until the organizer verifies your payment.")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                } else {
                                    Text("🎟️ 100% Covered by Promo Code — Registration will be marked Waived!")
                                        .font(.caption.bold())
                                        .foregroundColor(.green)
                                }
                            }
                            .padding(14)
                            .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.orange.opacity(0.25), lineWidth: 1))
                        }
                        .padding(.horizontal)
                    }
                    
                    // SUBMIT BUTTON
                    Button {
                        submitRegistration()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                            Text(isBlockedByMembersOnly ? "Join Community Above First" : "Confirm Registration")
                                .fontWeight(.heavy)
                        }
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background((isDivisionAllowed && !isBlockedByMembersOnly) ? Color.orange : Color.gray)
                        .cornerRadius(16)
                        .shadow(color: (isDivisionAllowed && !isBlockedByMembersOnly) ? Color.orange.opacity(0.4) : Color.clear, radius: 8, y: 4)
                    }
                    .disabled(!isDivisionAllowed || isBlockedByMembersOnly)
                    .padding(.horizontal)
                    .padding(.top, 10)
                }
                .padding(.vertical, 20)
            }
            .background(Color(red: 0.08, green: 0.09, blue: 0.12).ignoresSafeArea())
            .navigationTitle("Tournament Sign-Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.secondary)
                }
            }
            .sheet(item: $activePartnerPickerSlot) { slot in
                switch slot {
                case .teammate2:
                    PartnerPickerView(
                        dataManager: dataManager,
                        selectedGender: selectedDivision.genderCategory,
                        maxAllowedRating: selectedDivision.maxAllowedRating,
                        onSelect: { partner in
                            selectedPartner = partner
                            activePartnerPickerSlot = nil
                        }
                    )
                case .teammate3:
                    PartnerPickerView(
                        dataManager: dataManager,
                        selectedGender: selectedDivision.genderCategory,
                        maxAllowedRating: selectedDivision.maxAllowedRating,
                        onSelect: { partner in
                            selectedPartner2 = partner
                            activePartnerPickerSlot = nil
                        }
                    )
                case .teammate4:
                    PartnerPickerView(
                        dataManager: dataManager,
                        selectedGender: selectedDivision.genderCategory,
                        maxAllowedRating: selectedDivision.maxAllowedRating,
                        onSelect: { partner in
                            selectedPartner3 = partner
                            activePartnerPickerSlot = nil
                        }
                    )
                }
            }
            .alert("Registration Notice", isPresented: $showAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(alertMessage)
            }
            .onAppear {
                selectedPaymentMethod = defaultPaymentMethodForTournament
            }
            .onChange(of: registrationType) { _ in
                if let promo = appliedPromo {
                    promoDiscount = promo.discountAmount(for: baseEntryFee)
                }
            }
        }
    }

    @ViewBuilder
    private func paymentMethodChip(id: String, title: String, icon: String) -> some View {
        let isSelected = selectedPaymentMethod == id
        Button {
            selectedPaymentMethod = id
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.caption2.bold())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isSelected ? Color.orange : Color.white.opacity(0.08))
            .foregroundColor(isSelected ? .white : .white.opacity(0.8))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }

    private func applyPromoCode() {
        let trimmed = promoInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            appliedPromo = nil
            promoDiscount = 0
            promoStatusMessage = nil
            return
        }
        let result = tournament.evaluatePromoCode(
            trimmed,
            baseAmount: baseEntryFee,
            communityPromoCodes: communityObj?.promoCodes ?? []
        )
        if let promo = result.promo {
            appliedPromo = promo
            promoDiscount = result.discount
            promoStatusIsError = false
            promoStatusMessage = "✅ Applied \(promo.code): Saved $\(String(format: "%.2f", result.discount))!"
        } else {
            appliedPromo = nil
            promoDiscount = 0
            promoStatusIsError = true
            promoStatusMessage = result.errorMessage ?? "Invalid, expired, or maxed-out promo code."
        }
    }
    
    private func submitRegistration() {
        guard let user = dataManager.currentUser else {
            alertMessage = "Please log in to sign up for tournaments."
            showAlert = true
            return
        }

        if let cid = tournament.communityId {
            if tournament.isMembersOnly && !isUserCommunityMember {
                alertMessage = "This is a members-only tournament. Please join the community first."
                showAlert = true
                return
            } else if !isUserCommunityMember && joinCommunityOptIn {
                dataManager.joinCommunity(communityId: cid, playerId: user.id)
            }
        }
        
        guard let div = currentDivision, isDivisionAllowed else {
            alertMessage = "Please select an available division for this tournament."
            showAlert = true
            return
        }
        
        // Anti-sandbagging check for registering user
        if let maxRating = div.maxAllowedRating {
            if user.rating.levelScore > maxRating.levelScore {
                alertMessage = "Anti-Sandbagging Rule: Your rating (\(user.rating.rawValue)) exceeds the maximum allowed for \(div.displayName). You cannot play in Novice divisions."
                showAlert = true
                return
            }
        }
        
        // Gender check on registering user
        let userGender = user.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if div.genderCategory == .male && userGender != "male" {
            alertMessage = "Men's division is restricted to Male players. Please check your profile gender."
            showAlert = true
            return
        }
        
        if registrationType == .team || registrationType == .team4 {
            let defaultTier: RatingTier = div.isNovice ? .novice : .intermediate
            if selectedPartner == nil && !partner2ManualName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                selectedPartner = dataManager.getOrCreateGuestPlayer(name: partner2ManualName, rating: defaultTier)
            }
            if selectedPartner2 == nil && !partner3ManualName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                selectedPartner2 = dataManager.getOrCreateGuestPlayer(name: partner3ManualName, rating: defaultTier)
            }
            if selectedPartner3 == nil && !partner4ManualName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                selectedPartner3 = dataManager.getOrCreateGuestPlayer(name: partner4ManualName, rating: defaultTier)
            }
            
            // Anti-sandbagging check on teammates
            let teammates = [selectedPartner, selectedPartner2, selectedPartner3].compactMap { $0 }
            if let maxRating = div.maxAllowedRating {
                for teammate in teammates {
                    if teammate.rating.levelScore > maxRating.levelScore {
                        alertMessage = "Anti-Sandbagging Rule: Teammate \(teammate.name) is rated \(teammate.rating.rawValue), which exceeds Novice. No sandbagging is permitted."
                        showAlert = true
                        return
                    }
                }
            }
            
            if let partner = selectedPartner {
                let pGender = partner.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if div.genderCategory == .coed && !div.isQuads {
                    if (userGender == "male" && pGender != "female") || (userGender == "female" && pGender != "male") {
                        alertMessage = "2v2 Coed teams require 1 Male and 1 Female player."
                        showAlert = true
                        return
                    }
                } else if div.genderCategory == .male && pGender != "male" {
                    alertMessage = "Men's division partner must also be Male."
                    showAlert = true
                    return
                }
            }
            
            // If 4v4 Coed, ensure at least one male and one female player if multiple players selected
            if div.isQuads {
                var allGenders = [userGender]
                for tm in teammates {
                    allGenders.append(tm.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                }
                let hasMale = allGenders.contains("male")
                let hasFemale = allGenders.contains("female")
                if allGenders.count >= 2 && (!hasMale || !hasFemale) {
                    alertMessage = "4v4 Coed requires a mixed-gender team (at least 1 Male and 1 Female player)."
                    showAlert = true
                    return
                }
            }
            
            let computedStatus: String = {
                guard tournament.isPaidTournament && baseEntryFee > 0 else { return "unpaid" }
                if finalEntryFee <= 0 { return "waived" }
                return "pending"
            }()
            let computedMethod: String? = {
                guard tournament.isPaidTournament && baseEntryFee > 0 else { return nil }
                return finalEntryFee <= 0 ? "promo" : selectedPaymentMethod
            }()

            dataManager.registerTeamForTournament(
                tournamentId: tournament.id,
                teamName: teamName,
                player1Id: user.id,
                player2Id: selectedPartner?.id,
                player3Id: selectedPartner2?.id,
                player4Id: selectedPartner3?.id,
                division: div,
                paymentStatus: computedStatus,
                paymentMethod: computedMethod,
                amountDue: finalEntryFee,
                amountPaid: 0,
                discountAmount: promoDiscount,
                promoCodeUsed: appliedPromo?.code,
                paymentReference: paymentReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : paymentReference.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } else {
            let computedStatus: String = {
                guard tournament.isPaidTournament && baseEntryFee > 0 else { return "unpaid" }
                if finalEntryFee <= 0 { return "waived" }
                return "pending"
            }()
            let computedMethod: String? = {
                guard tournament.isPaidTournament && baseEntryFee > 0 else { return nil }
                return finalEntryFee <= 0 ? "promo" : selectedPaymentMethod
            }()

            dataManager.registerFreeAgentForTournament(
                tournamentId: tournament.id,
                playerId: user.id,
                division: div,
                notes: freeAgentNotes,
                paymentStatus: computedStatus,
                paymentMethod: computedMethod,
                amountDue: finalEntryFee,
                amountPaid: 0,
                discountAmount: promoDiscount,
                promoCodeUsed: appliedPromo?.code,
                paymentReference: paymentReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : paymentReference.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        
        dismiss()
    }
}

// Gender Option Button
struct GenderOptionButton: View {
    let title: String
    let icon: String
    let subtitle: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(icon)
                    .font(.title2)
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundColor(isSelected ? .white : .white.opacity(0.8))
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundColor(isSelected ? .orange : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
            .background(isSelected ? Color.orange.opacity(0.25) : Color(red: 0.12, green: 0.14, blue: 0.19))
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.orange : Color.white.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// Skill Option Button
struct SkillOptionButton: View {
    let title: String
    let badge: String
    let description: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.headline)
                        .fontWeight(.bold)
                        .foregroundColor(isSelected ? .white : .white.opacity(0.85))
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.orange)
                    }
                }
                Text(badge)
                    .font(.system(size: 10, weight: .black))
                    .foregroundColor(title == "Novice" ? .green : .orange)
                Text(description)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(isSelected ? Color.orange.opacity(0.25) : Color(red: 0.12, green: 0.14, blue: 0.19))
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.orange : Color.white.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Partner Slot Card (Type Name or Pick from Directory)
struct PartnerSlotCard: View {
    let title: String
    @Binding var selectedPlayer: Player?
    @Binding var manualName: String
    let onOpenDirectory: () -> Void
    let defaultRating: RatingTier
    let dataManager: DataManager
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.secondary)
            
            if let player = selectedPlayer {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.displayName)
                            .font(.headline)
                            .foregroundColor(.white)
                        Text("\(player.gender.capitalized) • Rating: \(player.rating.rawValue)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Change") {
                        onOpenDirectory()
                    }
                    .font(.caption)
                    .foregroundColor(.orange)
                    
                    Button {
                        selectedPlayer = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(Color(red: 0.12, green: 0.14, blue: 0.19))
                .cornerRadius(14)
            } else {
                VStack(spacing: 10) {
                    // Option A: Type in player's name directly
                    HStack(spacing: 8) {
                        Image(systemName: "pencil")
                            .foregroundColor(.orange)
                            .font(.system(size: 13))
                        TextField("Type player's full name...", text: $manualName)
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .submitLabel(.done)
                            .onSubmit {
                                setManualPlayer()
                            }
                        
                        if !manualName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("Set") {
                                setManualPlayer()
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                    }
                    .padding(10)
                    .background(Color(red: 0.14, green: 0.16, blue: 0.22))
                    .cornerRadius(10)
                    
                    // Divider
                    HStack {
                        Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                        Text("OR").font(.system(size: 9, weight: .bold)).foregroundColor(.secondary)
                        Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
                    }
                    
                    // Option B: Select from Beach Directory
                    Button(action: onOpenDirectory) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.plus")
                                .font(.subheadline)
                            Text("Select from Beach Directory")
                                .fontWeight(.bold)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                        }
                        .font(.footnote)
                        .foregroundColor(.cyan)
                        .padding(11)
                        .frame(maxWidth: .infinity)
                        .background(Color.cyan.opacity(0.12))
                        .cornerRadius(10)
                    }
                }
                .padding(12)
                .background(Color(red: 0.11, green: 0.13, blue: 0.18))
                .cornerRadius(14)
            }
        }
    }
    
    private func setManualPlayer() {
        let trimmed = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selectedPlayer = dataManager.getOrCreateGuestPlayer(name: trimmed, rating: defaultRating)
        manualName = ""
    }
}

// Partner Picker Sub-view
struct PartnerPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var dataManager: DataManager
    let selectedGender: GameGenderCategory
    var maxAllowedRating: RatingTier? = nil
    let onSelect: (Player) -> Void
    
    @State private var searchQuery: String = ""
    @State private var customPlayerName: String = ""
    
    private var eligiblePlayers: [Player] {
        let currentUserId = dataManager.currentUser?.id
        return dataManager.players.filter { p in
            guard p.id != currentUserId else { return false }
            if !searchQuery.isEmpty {
                let matchesSearch = p.name.localizedCaseInsensitiveContains(searchQuery) ||
                                    p.nickname.localizedCaseInsensitiveContains(searchQuery)
                if !matchesSearch { return false }
            }
            let pGender = p.gender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if selectedGender == .male && pGender != "male" { return false }
            if selectedGender == .female && pGender != "female" { return false }
            
            // Anti-sandbagging check
            if let maxRating = maxAllowedRating {
                if p.rating.levelScore > maxRating.levelScore {
                    return false
                }
            }
            return true
        }
    }
    
    var body: some View {
        NavigationStack {
            List {
                Section("Type Player's Name Directly") {
                    HStack(spacing: 8) {
                        Image(systemName: "pencil")
                            .foregroundColor(.orange)
                        TextField("Enter teammate's full name...", text: $customPlayerName)
                            .submitLabel(.done)
                            .onSubmit {
                                addAndSelectCustom(customPlayerName)
                            }
                        if !customPlayerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("Use") {
                                addAndSelectCustom(customPlayerName)
                            }
                            .font(.caption.bold())
                            .foregroundColor(.orange)
                        }
                    }
                }
                
                if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !eligiblePlayers.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                        Section("Add as Unregistered Player") {
                            Button {
                                addAndSelectCustom(trimmed)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.badge.plus")
                                        .font(.title3)
                                        .foregroundColor(.orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Use \"\(trimmed)\"")
                                            .font(.headline)
                                            .foregroundColor(.orange)
                                        Text("Add as unregistered / guest player")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundColor(.orange)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                
                Section("Beach Directory (\(eligiblePlayers.count))") {
                    ForEach(eligiblePlayers) { player in
                        Button {
                            onSelect(player)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(player.displayName)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text("\(player.gender.capitalized) • \(player.homeBeach) • Elo: \(player.eloRating)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                RatingBadge(rating: player.rating)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .searchable(text: $searchQuery, prompt: "Search beach players...")
            .navigationTitle("Select Partner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
    
    private func addAndSelectCustom(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let guest = dataManager.getOrCreateGuestPlayer(name: trimmed, rating: maxAllowedRating ?? .novice)
        onSelect(guest)
        dismiss()
    }
}
