import SwiftUI

struct CategoryTableView: View {
    @Bindable var model: AppModel
    let category: ItemCategory
    @State private var sortOrder = [KeyPathComparator(\Item.size, order: .reverse)]

    private var rows: [Item] {
        model.visibleItems(in: category).sorted(using: sortOrder)
    }

    var body: some View {
        content
            .navigationTitle(category.title)
            .navigationSubtitle(subtitle)
    }

    private var subtitle: String {
        guard model.states[category] == .done else { return "" }
        var parts = [model.reclaimable(in: category).byteText, "\(model.items[category]?.count ?? 0) found"]
        if let note = model.notes[category] { parts.append(note) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var content: some View {
        switch model.states[category] {
        case .scanning:
            ProgressView("Looking through \(category.title)…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable(let problem):
            unavailable(problem)
        case .done:
            if !rows.isEmpty {
                table
            } else if model.searchText.isEmpty {
                EmptyState(symbol: "checkmark", title: "All tidy here",
                           message: "Prune found nothing to remove in \(category.title).")
            } else {
                EmptyState(symbol: "magnifyingglass", title: "No matches",
                           message: "Nothing matches “\(model.searchText)”. Try another word.")
            }
        default:
            if model.settings.disabledCategories.contains(category) {
                EmptyState(symbol: category.symbol, title: "\(category.title) is turned off",
                           message: "You can turn it back on in Settings.")
            } else {
                EmptyState(symbol: category.symbol, title: "Ready when you are",
                           message: "Scan to see what you can free up here.") {
                    PrimaryButton(title: "Scan") { model.scan() }
                        .disabled(model.isScanning)
                }
            }
        }
    }

    @ViewBuilder private func unavailable(_ problem: ScanUnavailable) -> some View {
        if problem.kind == .daemonStopped {
            EmptyState(symbol: category.symbol, title: "Docker isn’t running",
                       message: "Open Docker, give it a moment to start, then scan again.") {
                PrimaryButton(title: "Open Docker") { ItemActions.openDocker() }
                Button("Scan Again") { model.scan([category]) }.disabled(model.isScanning)
            }
        } else {
            EmptyState(symbol: category.symbol, title: "Couldn’t check \(category.title)",
                       message: problem.message) {
                PrimaryButton(title: "Scan Again") { model.scan([category]) }
                    .disabled(model.isScanning)
            }
        }
    }

    private var table: some View {
        Table(rows, selection: $model.highlighted, sortOrder: $sortOrder) {
            TableColumn("") { item in
                Toggle("Select \(item.title)", isOn: Binding(
                    get: { model.checked.contains(item.id) },
                    set: { model.setChecked($0, ids: [item.id]) }))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .disabled(!item.isRemovable)
            }
            .width(24)

            TableColumn("Name", value: \.title) { item in
                Text(item.title).lineLimit(1).truncationMode(.middle).help(item.path?.path ?? item.title)
            }
            .width(min: 140, ideal: 240)

            TableColumn(category.contextColumnTitle, value: \.subtitle) { item in
                Text(item.subtitle).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 150)

            TableColumn("Status", value: \.sortStatus) { item in
                StatusLabel(item: item)
            }
            .width(min: 125, ideal: 145)

            TableColumn("Age", value: \.sortDate) { item in
                Text(item.ageText).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 40, ideal: 50, max: 80)

            TableColumn("Size", value: \.size) { item in
                Text(item.size.byteText)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90, max: 130)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let items = rows.filter { ids.contains($0.id) }
            if !items.isEmpty {
                Button("Select") { model.setChecked(true, ids: ids) }
                    .disabled(!items.contains(where: \.isRemovable))
                Button("Deselect") { model.setChecked(false, ids: ids) }
                    .disabled(!items.contains(where: \.isRemovable))
                Divider()
                Button("Reveal in Finder") { ItemActions.reveal(items) }
                    .disabled(!items.contains { $0.path != nil })
                Button("Copy Path") { ItemActions.copyPaths(items) }
                    .disabled(!items.contains { $0.path != nil })
                Button("Open in Terminal") { ItemActions.openInTerminal(items) }
                    .disabled(!items.contains { $0.path != nil })
            }
        } primaryAction: { _ in
            model.showInspector = true
        }
        .onKeyPress(.space) {
            guard !model.highlighted.isEmpty else { return .ignored }
            model.toggleHighlighted()
            return .handled
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    /// Persistent summary of what is ticked in this category.
    private var footer: some View {
        let all = model.items[category] ?? []
        let selected = all.filter { model.checked.contains($0.id) }
        return VStack(spacing: 0) {
            Divider()
            HStack {
                Text(category == .largeFolders
                     ? "View only · \(all.count) folders · \(all.dedupedSize.byteText)"
                     : "\(selected.count) of \(all.count) selected · \(selected.dedupedSize.byteText)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if category != .largeFolders {
                    ForEach([Risk.safe, .review, .hasWork], id: \.self) { risk in
                        HStack(spacing: 5) {
                            RiskDot(risk: risk, size: 8)
                            Text(risk.title)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.leading, 10)
                        .accessibilityHidden(true)
                    }
                }
                Spacer()
                if category != .largeFolders {
                    Button("Select All Safe") {
                        model.setChecked(true, ids: rows.filter { $0.risk == .safe }.map(\.id))
                    }
                    Button("Deselect All") { model.setChecked(false, ids: rows.map(\.id)) }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }
}

/// A risk dot plus a word; nothing depends on colour.
struct StatusLabel: View {
    let item: Item

    var body: some View {
        HStack(spacing: 7) {
            if item.isRemovable {
                RiskDot(risk: item.risk)
            } else {
                Image(systemName: "eye").font(.caption).foregroundStyle(.secondary)
            }
            Text(item.status)
        }
        .lineLimit(1)
        .help(item.reason)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.isRemovable ? "\(item.risk.title): \(item.status)" : item.status)
    }
}
