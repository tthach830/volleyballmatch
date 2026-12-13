import SwiftUI

public struct PopularKidsLadderView: View {
    @ObservedObject var dataManager: DataManager
    var timeframe: StatsManager.LadderTimeframe = .allTime
    var communityId: UUID? = nil
    var communityName: String? = nil
    
    public init(
        dataManager: DataManager,
        timeframe: StatsManager.LadderTimeframe = .allTime,
        communityId: UUID? = nil,
        communityName: String? = nil
    ) {
        self.dataManager = dataManager
        self.timeframe = timeframe
        self.communityId = communityId
        self.communityName = communityName
    }
    
    public var body: some View {
        VStack(spacing: 16) {
            // Explain the ladder
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("👑 THE POPULAR KIDS LADDER")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(.purple)
                    
                    Spacer()
                    
                    Image(systemName: "person.3.fill")
                        .foregroundColor(.purple)
                }
                
                Text("Who plays with the most different people?")
                    .font(.system(size: 16, weight: .bold))
                
                Text("Ranked by the number of unique teammates and opponents played with. These are the community connectors who make beach volleyball fun and welcoming for everyone!")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color.purple.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)
            
            let popularKids = StatsManager.shared.popularKidsLadder(
                from: dataManager.players,
                games: dataManager.games,
                tournaments: dataManager.tournaments,
                timeframe: timeframe,
                communityId: communityId
            )
            
            if popularKids.isEmpty {
                VStack(spacing: 8) {
                    Text("👑")
                        .font(.system(size: 38))
                    Text(communityId != nil ? "No ladder rankings for \(communityName ?? "this community") yet." : "No player network rankings yet.")
                        .font(.subheadline.bold())
                        .multilineTextAlignment(.center)
                    if communityId != nil {
                        Text("Play a community tournament or switch the dropdown above to All Communities.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(40)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(Array(popularKids.enumerated()), id: \.element.id) { index, player in
                        HStack(spacing: 12) {
                            // Rank
                            ZStack {
                                if index == 0 {
                                    Text("👑")
                                        .font(.system(size: 24))
                                } else if index == 1 {
                                    Text("🌟")
                                        .font(.system(size: 22))
                                } else if index == 2 {
                                    Text("🤝")
                                        .font(.system(size: 20))
                                } else {
                                    Text("#\(index + 1)")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .frame(width: 32)
                            
                            PlayerAvatarView(player: player, dimension: 44)
                            
                            // Name & Community Title
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(player.ladderDisplayName)
                                        .font(.system(size: 15, weight: .bold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    
                                    if player.id == dataManager.currentUser?.id {
                                        Text("YOU")
                                            .font(.system(size: 9, weight: .black))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Color.purple.opacity(0.2))
                                            .foregroundColor(.purple)
                                            .clipShape(Capsule())
                                            .fixedSize()
                                    }
                                }
                                .lineLimit(1)
                                
                                HStack(spacing: 6) {
                                    Text(player.popularKidsTitle)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.purple)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.purple.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                
                                HStack(spacing: 6) {
                                    Text("\(player.uniquePartnerIds.count) Partners • \(player.uniqueOpponentIds.count) Opponents")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            
                            Spacer()
                            
                            // Unique Connections Count
                            VStack(alignment: .trailing, spacing: 2) {
                                HStack(spacing: 3) {
                                    Image(systemName: "person.2.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(.purple)
                                    Text("\(player.uniqueConnectionsCount)")
                                        .font(.system(size: 20, weight: .black, design: .rounded))
                                        .foregroundColor(.primary)
                                }
                                
                                Text("different players")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(index == 0 ? Color.purple.opacity(0.08) : Color(UIColor.secondarySystemGroupedBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(index == 0 ? Color.purple.opacity(0.3) : Color.clear, lineWidth: 1.5)
                        )
                        .padding(.horizontal)
                    }
                }
            }
        }
    }
}
