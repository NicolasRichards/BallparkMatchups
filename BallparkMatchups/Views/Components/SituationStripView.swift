import SwiftUI

struct SituationStripView: View {
    let situation: SituationStrip

    var body: some View {
        // Extra innings with a runner on are too wide at full size for a phone
        // on the Larger Text display setting, which is 320 points across. Step
        // the whole strip down together rather than wrap or cut one part.
        ViewThatFits(in: .horizontal) {
            strip(fontSize: 15, itemPadding: 6)
            strip(fontSize: 13, itemPadding: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.situationBackground)
    }

    private func strip(fontSize: CGFloat, itemPadding: CGFloat) -> some View {
        let separator = Text("·")
            .font(.system(size: fontSize))
            .foregroundColor(Theme.secondaryText)

        func group(_ text: String) -> some View {
            Text(text)
                .font(.system(size: fontSize, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.primaryText)
                .lineLimit(1)
                .padding(.horizontal, itemPadding)
        }

        return HStack(spacing: 0) {
            group(situation.displayInning)
            separator
            group(situation.outsDisplay)
            separator
            group(situation.runnersDisplay)
            separator
            group("\(situation.balls)-\(situation.strikes)")
        }
    }
}
