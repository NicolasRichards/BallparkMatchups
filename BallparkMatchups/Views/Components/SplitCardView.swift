import SwiftUI

// MARK: - Grouped batter splits (rounded rectangle with year header)

struct BatterSplitsGroupView: View {
    let splits: [SplitLine]

    // Rows can mix career and season splits; only show a scope in the header
    // when it applies to every row, otherwise label each row individually.
    private var uniformScope: String? {
        let scopes = Set(splits.map(\.scope))
        return scopes.count == 1 ? scopes.first : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header row: label + scope (when uniform)
            HStack {
                Text("BATTER SPLITS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.secondaryText)
                    .kerning(1.2)
                Spacer()
                Text(uniformScope ?? "")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().background(Color(hex: "#2A3A2A"))

            ForEach(splits.indices, id: \.self) { i in
                splitRow(splits[i])
                if i < splits.count - 1 {
                    Rectangle()
                        .fill(Color(hex: "#222222"))
                        .frame(height: 1)
                        .padding(.horizontal, 14)
                }
            }
        }
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func splitRow(_ split: SplitLine) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(split.label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.secondaryText)
                .kerning(1.2)

            SlashLineRow(
                split: split,
                color: Color(hex: "#E8B84B"),
                note: uniformScope == nil ? "(\(split.pa) PA · \(split.scope))" : "(\(split.pa) PA)"
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

// MARK: - Pitcher split card (matches batter splits style)

struct SplitCardView: View {
    let split: SplitLine

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("PITCHER SPLIT")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.secondaryText)
                    .kerning(1.2)
                Spacer()
                Text(split.scope)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().background(Color(hex: "#2A3A2A"))

            VStack(alignment: .leading, spacing: 5) {
                Text(split.label.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.secondaryText)
                    .kerning(1.2)

                SlashLineRow(split: split, color: Theme.primaryText, note: "(\(split.pa) PA)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Slash line with its sample size

/// The sample size sits beside the slash line where there is room and under it
/// where there isn't: "(142 PA · High-A career)" is too wide for a small phone.
/// Neither is ever shrunk or cut, since a clipped slugging is a wrong one.
private struct SlashLineRow: View {
    let split: SplitLine
    let color: Color
    /// Not a String, so a large sample keeps its separator: "1,042 PA"
    let note: LocalizedStringKey

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                slashLine
                Spacer(minLength: 8)
                noteText
            }
            VStack(alignment: .leading, spacing: 3) {
                slashLine
                noteText
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var slashLine: some View {
        Text("\(split.avg) / \(split.obp) / \(split.slg)")
            .font(.system(size: 18, weight: .bold, design: .monospaced))
            .foregroundColor(color)
            .monospacedDigit()
            .lineLimit(1)
    }

    private var noteText: some View {
        Text(note)
            .labelFont(size: 12)
            .lineLimit(1)
    }
}
