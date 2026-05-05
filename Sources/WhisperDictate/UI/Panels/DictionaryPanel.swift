import SwiftUI

@MainActor
final class DictionaryStore: ObservableObject {
    @Published var rules: [MockDictRule] = []

    init() { rules = Defaults.loadDictionaryRules() ?? MockData.defaultDictionary }

    func add(trigger: String, replacement: String) {
        let t = trigger.trimmingCharacters(in: .whitespaces)
        let r = replacement.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !r.isEmpty else { return }
        rules.insert(MockDictRule(trigger: t, replacement: r), at: 0)
        persist()
    }

    func remove(_ rule: MockDictRule) {
        rules.removeAll { $0.id == rule.id }
        persist()
    }

    private func persist() {
        Defaults.saveDictionaryRules(rules)
    }
}

struct DictionaryPanel: View {
    @StateObject private var store = DictionaryStore()
    @State private var trigger: String = ""
    @State private var replacement: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dictionary")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("Replacement rules applied after every transcription. Triggers are case-insensitive.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText2)
            }

            HStack(alignment: .top, spacing: 14) {
                rulesList
                    .frame(maxWidth: .infinity)
                addRule
                    .frame(width: 280)
            }
        }
    }

    private var rulesList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Replacement rules")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.dsText)
                Text("\(store.rules.count)")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.dsText3)
                Spacer()
                Text("Import…")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.dsText2)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(store.rules) { rule in
                DSHairline()
                ruleRow(rule)
            }
        }
        .panelStyle()
    }

    @State private var hoverRule: UUID?

    private func ruleRow(_ rule: MockDictRule) -> some View {
        HStack(spacing: 10) {
            Text(rule.trigger)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.dsText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            Image(systemName: "arrow.right")
                .font(.system(size: 10))
                .foregroundStyle(Color.dsText3)
            Text(rule.replacement)
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                IconButton(symbol: "pencil") { }
                IconButton(symbol: "trash", danger: true) { store.remove(rule) }
            }
            .opacity(hoverRule == rule.id ? 1 : 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { hover in hoverRule = hover ? rule.id : nil }
    }

    private var addRule: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add rule")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.dsText)

            VStack(alignment: .leading, spacing: 6) {
                Text("Trigger").dsSmallCaps()
                TextField("e.g. tee el dee r", text: $trigger)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.dsText)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.dsHairline, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Replacement").dsSmallCaps()
                TextField("e.g. TL;DR", text: $replacement)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.dsText)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.dsHairline, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Live preview").dsSmallCaps()
                Group {
                    if !trigger.isEmpty, !replacement.isEmpty {
                        (Text("\"") +
                         Text(trigger).foregroundColor(Color.dsText3).strikethrough() +
                         Text("\" → \"") +
                         Text(replacement).foregroundColor(Color.dsText) +
                         Text("\""))
                    } else {
                        Text("Enter both fields to preview.")
                            .foregroundStyle(Color.dsText3)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Color.dsText2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .frame(minHeight: 38)
                .background(Color.white.opacity(0.02))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.dsHairline, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Button {
                store.add(trigger: trigger, replacement: replacement)
                trigger = ""
                replacement = ""
            } label: {
                Text("Save rule").frame(maxWidth: .infinity)
            }
            .buttonStyle(.brand)
            .padding(.top, 4)
        }
        .padding(14)
        .panelStyle()
    }
}
