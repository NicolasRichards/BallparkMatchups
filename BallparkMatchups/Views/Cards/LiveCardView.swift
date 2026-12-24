import SwiftUI

struct LiveCardView: View {
    let card: MatchupCard

    /// The matchup beside its splits where there is width for both, so it all
    /// shows without scrolling on a short, wide screen; else one column.
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SituationStripView(situation: card.situation)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    column { matchup }
                    column { splits }
                }
                VStack(alignment: .leading, spacing: 20) {
                    matchup
                    splits
                }
            }

            if let event = card.lastEvent {
                LastEventView(text: event)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: card.situation.displayInning)
    }

    /// One of two equal columns. The ideal width is what ViewThatFits goes by:
    /// enough for a long name, or a slash line with its sample size beside it.
    private func column(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 20, content: content)
            .frame(minWidth: 380, idealWidth: 380, maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var matchup: some View {
        MatchupBlockView(
            batter: card.batter,
            pitcher: card.pitcher,
            batterGame: card.batterGame,
            pitcherGame: card.pitcherGame
        )

        if let bvp = card.bvp {
            BvPCardView(bvp: bvp)
        }
    }

    @ViewBuilder
    private var splits: some View {
        if !card.batterSplits.isEmpty {
            BatterSplitsGroupView(splits: card.batterSplits)
        }

        if let pitcherSplit = card.pitcherSplit {
            SplitCardView(split: pitcherSplit)
        }
    }
}

struct LastEventView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle()
                .fill(Color(hex: "#2A3A2A"))
                .frame(height: 1)

            HStack(alignment: .top, spacing: 6) {
                Text("LAST PLAY")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.secondaryText)
                    .kerning(1.2)
                    .padding(.top, 1)

                Text(text)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(Theme.primaryText.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
