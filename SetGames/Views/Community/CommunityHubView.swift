import SwiftUI

public struct CommunityHubView: View {
    @ObservedObject public var dataManager: DataManager
    @Environment(\.dismiss) var dismiss
    @State private var selectedCommunity: Community?
    @State private var showingCreateCommunity = false

    public init(dataManager: DataManager) {
        self.dataManager = dataManager
    }

    private var sortedCommunities: [Community] {
        dataManager.communities.sorted { lhs, rhs in
            if lhs.id == Community.noAttitudeId { return true }
            if rhs.id == Community.noAttitudeId { return false }
            return lhs.memberPlayerIds.count > rhs.memberPlayerIds.count
        }
    }

    public var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if sortedCommunities.isEmpty {
                        VStack(spacing: 12) {
                            Text("🌴")
                                .font(.system(size: 48))
                            Text("No Communities Yet")
                                .font(.headline)
                            Text("Create or join a beach volleyball community to unlock community tournaments and vibes.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                    } else {
                        ForEach(sortedCommunities) { community in
                            CommunityCardView(
                                community: community,
                                dataManager: dataManager,
                                onTap: { selectedCommunity = community },
                                onToggleJoin: {
                                    if dataManager.isPlayerMember(of: community.id) {
                                        dataManager.leaveCommunity(communityId: community.id)
                                    } else {
                                        dataManager.joinCommunity(communityId: community.id)
                                    }
                                }
                            )
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Communities")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreateCommunity = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("New")
                        }
                        .font(.subheadline.bold())
                        .foregroundColor(.teal)
                    }
                }
            }
            .sheet(item: $selectedCommunity) { comm in
                CommunityDetailView(communityId: comm.id, dataManager: dataManager)
            }
            .sheet(isPresented: $showingCreateCommunity) {
                CreateCommunitySheet(dataManager: dataManager)
            }
        }
    }
}

struct CommunityCardView: View {
    let community: Community
    @ObservedObject var dataManager: DataManager
    let onTap: () -> Void
    let onToggleJoin: () -> Void

    private var isMember: Bool {
        dataManager.isPlayerMember(of: community.id)
    }

    private var communityTournamentsCount: Int {
        dataManager.tournaments.filter { $0.communityId == community.id }.count
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Text(community.icon)
                        .font(.system(size: 32))
                        .frame(width: 54, height: 54)
                        .background(
                            LinearGradient(
                                colors: [Color.teal.opacity(0.25), Color.orange.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(community.name)
                                .font(.headline)
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.leading)
                            if community.id == Community.noAttitudeId {
                                Text("FEATURED")
                                    .font(.system(size: 9, weight: .black))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.orange.opacity(0.2)))
                                    .foregroundColor(.orange)
                            }
                        }

                        if !community.tagline.isEmpty {
                            Text(community.tagline)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.leading)
                        }

                        HStack(spacing: 12) {
                            Label(community.homeBeach, systemImage: "mappin.and.ellipse")
                            Label("\(community.memberPlayerIds.count) members", systemImage: "person.2.fill")
                            if communityTournamentsCount > 0 {
                                Label("\(communityTournamentsCount) tourneys", systemImage: "trophy.fill")
                                    .foregroundColor(.orange)
                            }
                        }
                        .font(.caption2.bold())
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                    }

                    Spacer()
                }

                HStack {
                    if isMember {
                        Label("Member", systemImage: "checkmark.seal.fill")
                            .font(.caption.bold())
                            .foregroundColor(.green)
                    } else {
                        Text("Open Community")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    Button(action: onToggleJoin) {
                        Text(isMember ? "Joined ✓" : "Join Community")
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isMember ? Color(.tertiarySystemFill) : Color.teal)
                            .foregroundColor(isMember ? .primary : .white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isMember ? Color.teal.opacity(0.4) : Color.secondary.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

public struct CommunityDetailView: View {
    public let communityId: UUID
    @ObservedObject public var dataManager: DataManager
    @Environment(\.dismiss) var dismiss
    @State private var selectedTournament: Tournament?
    @State private var showingCreateTournament = false

    private var community: Community? {
        dataManager.communities.first(where: { $0.id == communityId })
    }

    private var isMember: Bool {
        dataManager.isPlayerMember(of: communityId)
    }

    private var communityTournaments: [Tournament] {
        dataManager.tournaments
            .filter { $0.communityId == communityId }
            .sorted { $0.date > $1.date }
    }

    private var members: [Player] {
        guard let comm = community else { return [] }
        let ids = Set(comm.memberPlayerIds)
        return dataManager.players.filter { ids.contains($0.id) }.sorted { $0.name < $1.name }
    }

    public var body: some View {
        NavigationView {
            ScrollView {
                if let comm = community {
                    VStack(alignment: .leading, spacing: 20) {
                        headerSection(comm: comm)
                        tournamentsSection()
                        membersSection(comm: comm)
                    }
                    .padding()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(community?.name ?? "Community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedTournament) { t in
                TournamentDetailView(dataManager: dataManager, tournamentId: t.id)
            }
            .sheet(isPresented: $showingCreateTournament) {
                CreateTournamentSheet(dataManager: dataManager, defaultCommunityId: communityId)
            }
        }
    }

    @ViewBuilder
    private func headerSection(comm: Community) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(comm.icon)
                    .font(.system(size: 40))
                    .frame(width: 68, height: 68)
                    .background(Color.teal.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                VStack(alignment: .leading, spacing: 4) {
                    Text(comm.name)
                        .font(.title3.bold())
                    Text("📍 \(comm.homeBeach) • \(comm.memberPlayerIds.count) Members")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    if !comm.tagline.isEmpty {
                        Text(comm.tagline)
                            .font(.caption)
                            .foregroundColor(.teal)
                    }
                }
            }

            if !comm.description.isEmpty {
                Text(comm.description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    if isMember {
                        dataManager.leaveCommunity(communityId: comm.id)
                    } else {
                        dataManager.joinCommunity(communityId: comm.id)
                    }
                } label: {
                    HStack {
                        Image(systemName: isMember ? "checkmark.circle.fill" : "person.badge.plus")
                        Text(isMember ? "Member (Tap to Leave)" : "Join \(comm.name)")
                    }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(isMember ? Color(.tertiarySystemFill) : Color.teal)
                    .foregroundColor(isMember ? .primary : .white)
                    .cornerRadius(12)
                }

                Button {
                    showingCreateTournament = true
                } label: {
                    HStack {
                        Image(systemName: "trophy.fill")
                        Text("Host Tourney")
                    }
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.orange)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }

    @ViewBuilder
    private func tournamentsSection() -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("🏆 COMMUNITY TOURNAMENTS (\(communityTournaments.count))")
                .font(.caption.bold())
                .foregroundColor(.secondary)

            if communityTournaments.isEmpty {
                Text("No tournaments linked to this community yet. Tap Host Tourney above to create one!")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
            } else {
                ForEach(communityTournaments) { t in
                    communityTournamentRow(t: t)
                }
            }
        }
    }

    @ViewBuilder
    private func communityTournamentRow(t: Tournament) -> some View {
        Button {
            selectedTournament = t
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.title)
                        .font(.subheadline.bold())
                        .foregroundColor(.primary)
                    Text("\(t.date.formatted(date: .abbreviated, time: .shortened)) • \(t.location)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack(spacing: 6) {
                        if t.isMembersOnly {
                            Text("Members Only")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.purple.opacity(0.2)))
                                .foregroundColor(.purple)
                        }
                        if let cfg = t.paymentConfig, cfg.isPaid, cfg.teamFee > 0 {
                            let feeInt = Int(cfg.teamFee)
                            Text("$\(feeInt) Team Fee")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green.opacity(0.2)))
                                .foregroundColor(.green)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func membersSection(comm: Community) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("👥 MEMBERS (\(members.count))")
                .font(.caption.bold())
                .foregroundColor(.secondary)

            if members.isEmpty {
                Text("No members yet — be the first to join!")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
            } else {
                VStack(spacing: 8) {
                    ForEach(members) { player in
                        communityMemberRow(player: player, comm: comm)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func communityMemberRow(player: Player, comm: Community) -> some View {
        HStack(spacing: 12) {
            PlayerAvatarView(player: player, dimension: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(player.name)
                        .font(.subheadline.bold())
                    if comm.isAdmin(playerId: player.id) {
                        Text("ORGANIZER")
                            .font(.system(size: 9, weight: .black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.2)))
                            .foregroundColor(.orange)
                    }
                }
                Text("\(player.homeBeach) • \(player.rating.rawValue)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            RatingBadge(rating: player.rating)
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(12)
    }
}

public struct CreateCommunitySheet: View {
    @ObservedObject public var dataManager: DataManager
    @Environment(\.dismiss) var dismiss

    @State private var name = ""
    @State private var tagline = ""
    @State private var homeBeach = "Harbor Beach"
    @State private var icon = "🌴"
    @State private var description = ""

    private let iconOptions = ["🌴", "🏐", "☀️", "🌊", "🔥", "🏆", "🤙", "⛱️"]

    public var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Community Details")) {
                    TextField("Community Name", text: $name)
                    TextField("Tagline (e.g. Good vibes only)", text: $tagline)
                    TextField("Home Beach", text: $homeBeach)
                    Picker("Icon", selection: $icon) {
                        ForEach(iconOptions, id: \.self) { emoji in
                            Text(emoji).tag(emoji)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(header: Text("About")) {
                    TextEditor(text: $description)
                        .frame(minHeight: 80)
                }
            }
            .navigationTitle("New Community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Create") {
                        dataManager.createCommunity(
                            name: name,
                            tagline: tagline,
                            description: description,
                            homeBeach: homeBeach,
                            icon: icon
                        )
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
