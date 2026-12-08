import SwiftUI

struct HistoryPanel: View {
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var shortcuts: ShortcutBindings

    @State private var query: String = ""
    @State private var filter: String = "All"
    @State private var selectedID: UUID?
    @State private var confirmClear = false

    private var pttSymbol: String {
        let keys = shortcuts.pushToTalk.displayKeys
        return keys.isEmpty ? "?" : keys.joined()
    }

    // Language chips carry the code; only languages that occur in the history get one.
    private var filters: [String] {
        ["All", "Today", "This week"] + HistoryStore.topLanguages(history.records)
    }

    var body: some View {
        let chips = filters
        let active = chips.contains(filter) ? filter : "All"
        let groups = HistoryStore.grouped(history.filtered(query: query, chip: active))
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("History")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.dsText)
                    Text("Search and revisit past transcriptions. Click any row for the full text.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.dsText2)
                }
                Spacer()
                if !history.records.isEmpty {
                    Button("Clear all…") { confirmClear = true }
                        .buttonStyle(.darkBordered)
                }
            }
            .confirmationDialog("Delete all transcriptions?", isPresented: $confirmClear) {
                Button("Delete \(history.records.count) transcriptions", role: .destructive) {
                    selectedID = nil
                    history.clearAll()
                }
            } message: {
                Text("This cannot be undone.")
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

                // A language chip disappears when its last record is deleted; its filter must not linger unseen.
                ForEach(chips, id: \.self) { f in
                    DSChip(label: Defaults.languageName(f) ?? f, active: active == f) { filter = f }
                }
            }

            if history.records.isEmpty {
                emptyState
            } else if groups.isEmpty {
                Text("No transcriptions match the current filters.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else {
                // Sections keep rows lazy too; a VStack per group would build all of its rows.
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.records) { row in
                                HistoryRow(row: row, selected: selectedID == row.id) {
                                    selectedID = (selectedID == row.id) ? nil : row.id
                                } onDelete: {
                                    if selectedID == row.id { selectedID = nil }
                                    history.delete(row)
                                }
                            }
                        } header: {
                            Text(group.name)
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(1.2)
                                .textCase(.uppercase)
                                .foregroundStyle(Color.dsText3)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                                .padding(.top, group.id == groups.first?.id ? 0 : 14)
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
                        IconButton(symbol: "doc.on.doc", label: "Copy transcript") { copy(row.displayText) }
                        IconButton(symbol: "trash", label: "Delete transcript", danger: true) { onDelete() }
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
