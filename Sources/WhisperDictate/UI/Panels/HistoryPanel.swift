import SwiftUI

struct HistoryPanel: View {
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var shortcuts: ShortcutBindings

    @State private var query: String = ""
    @State private var filter: String = "All"
    @State private var selectedID: UUID?

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }

    private let filters = ["All", "Today", "This week", "Polish", "English"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("History")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Search and revisit past transcriptions. Click any row for the full text.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.dsText3)
                        .padding(.leading, 11)
                    TextField("Search transcriptions…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.dsText)
                        .padding(.leading, 32)
                        .padding(.trailing, 12)
                }
                .frame(height: 34)
                .background(Color.dsPanel)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                ForEach(filters, id: \.self) { f in
                    DSChip(label: f, active: filter == f) { filter = f }
                }
            }

            if history.records.isEmpty {
                emptyState
            } else if filteredGroups.isEmpty {
                Text("No transcriptions match the current filters.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else {
                ForEach(filteredGroups) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(group.name)
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.2)
                            .textCase(.uppercase)
                            .foregroundStyle(Color.dsText3)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 4)

                        ForEach(group.records) { row in
                            HistoryRow(row: row, selected: selectedID == row.id) {
                                selectedID = (selectedID == row.id) ? nil : row.id
                            } onDelete: {
                                if selectedID == row.id { selectedID = nil }
                                history.delete(row)
                            }
                        }
                    }
                }
            }

            if let id = selectedID,
               let detail = history.records.first(where: { $0.id == id }) {
                HistoryDetail(row: detail)
            }
        }
    }

    private var filteredGroups: [HistoryGroupReal] {
        let kept = history.filtered(query: query, chip: filter)
        let calendar = Calendar.current
        let monthDay = DateFormatter()
        monthDay.dateFormat = "MMM d"

        var order: [String] = []
        var buckets: [String: [HistoryRecord]] = [:]
        for r in kept {
            let name: String
            if calendar.isDateInToday(r.timestamp) { name = "Today" }
            else if calendar.isDateInYesterday(r.timestamp) { name = "Yesterday" }
            else { name = monthDay.string(from: r.timestamp) }
            if buckets[name] == nil { buckets[name] = []; order.append(name) }
            buckets[name]?.append(r)
        }
        return order.map { HistoryGroupReal(name: $0, records: buckets[$0] ?? []) }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.dsText3)
            Text("No transcriptions yet")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.dsText)
            Text("Press \(pttSymbol) anywhere to dictate. Sessions land here automatically.")
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText3)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .panelStyle()
    }
}

private struct HistoryRow: View {
    let row: HistoryRecord
    let selected: Bool
    let onTap: () -> Void
    let onDelete: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 14) {
                Text(row.hhmm)
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText3)
                    .frame(width: 56, alignment: .leading)

                Text(row.displayText)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text("\(row.words) words")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText3)
                    .frame(width: 70, alignment: .trailing)

                Text(row.mmss)
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(Color.dsText3)
                    .frame(width: 50, alignment: .trailing)

                if hover || selected {
                    HStack(spacing: 4) {
                        IconButton(symbol: "doc.on.doc") { copy(row.displayText) }
                        IconButton(symbol: "trash", danger: true) { onDelete() }
                    }
                } else {
                    HStack(spacing: 4) { Color.clear.frame(width: 64, height: 24) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                ZStack {
                    if selected {
                        Color.dsViolet.opacity(0.06)
                    } else if hover {
                        Color.white.opacity(0.02)
                    } else {
                        Color.clear
                    }
                }
            )
            .overlay(
                Rectangle()
                    .fill(Color.dsHairlineSoft)
                    .frame(height: 1),
                alignment: .bottom
            )
            .overlay(alignment: .leading) {
                if selected {
                    Rectangle()
                        .fill(LinearGradient.brand)
                        .frame(width: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private func copy(_ s: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(s, forType: .string)
    }
}

private struct HistoryDetail: View {
    let row: HistoryRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Full transcript · \(row.hhmm)")
                .dsSmallCaps()
            Text(row.displayText)
                .font(.system(size: 13))
                .foregroundStyle(Color.dsText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            DSHairline().padding(.vertical, 4)
            HStack(spacing: 16) {
                metaItem("Model", row.modelName.isEmpty ? "—" : row.modelName)
                metaItem("Language", row.language.uppercased())
                metaItem("Words", "\(row.words)")
                metaItem("Duration", row.mmss)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelStyle()
    }

    private func metaItem(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text("\(label) ·")
                .foregroundStyle(Color.dsText2)
            Text(value)
                .foregroundStyle(Color.dsText)
                .fontWeight(.medium)
        }
        .font(.system(size: 11))
        .monospacedDigit()
    }
}
