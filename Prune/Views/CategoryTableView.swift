import SwiftUI

struct CategoryTableView: View {
    @Bindable var model: AppModel
    let category: ItemCategory
    @Environment(\.colorScheme) private var scheme
    private var oppositeScheme: ColorScheme { scheme == .dark ? .light : .dark }
    @State private var sortOrder = [KeyPathComparator(\Item.size, order: .reverse)]

    /// Show only one level of risk; `nil` shows everything.
    @State private var filter: Risk?

    private var rows: [Item] {
        model.visibleItems(in: category)
            .filter { filter == nil || ($0.isRemovable && $0.risk == filter) }
            .sorted(using: sortOrder)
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
            if !rows.isEmpty || filter != nil {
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
                Button("Scan Again") { model.scan([category]) }.buttonStyle(QuietButtonStyle())
                    .disabled(model.isScanning)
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
                Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    .help(item.path?.path ?? item.title)
            }
            .width(min: 110, ideal: 240)

            TableColumn(category.contextColumnTitle, value: \.subtitle) { item in
                Text(item.subtitle).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 150)

            TableColumn("Status", value: \.sortStatus) { item in
                StatusLabel(item: item)
            }
            .width(min: 108, ideal: 145)

            TableColumn("Age", value: \.sortDate) { item in
                Text(item.ageText).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 52, ideal: 84, max: 110)

            TableColumn("Size", value: \.size) { item in
                Text(item.size.byteText)
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 62, ideal: 90, max: 130)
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
        .environment(\.defaultMinListRowHeight, 34)
        .overlay {
            if rows.isEmpty, let filter {
                EmptyState(symbol: "line.3.horizontal.decrease", title: "Nothing marked \(filter.title)",
                           message: "No items here are at that level.") {
                    Button("Show All") { self.filter = nil }.buttonStyle(QuietButtonStyle())
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if category != .largeFolders { filterBar } }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    /// All, Safe, Review and Has work, each with how many there are. Doubles as the key to the dots.
    private var filterBar: some View {
        let all = model.visibleItems(in: category)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                chip(nil, title: "All", count: all.count)
                ForEach([Risk.safe, .review, .hasWork], id: \.self) { risk in
                    chip(risk, title: risk.title, count: all.filter { $0.isRemovable && $0.risk == risk }.count)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
        }
        .background(.bar)
    }

    private func chip(_ risk: Risk?, title: String, count: Int) -> some View {
        let isOn = filter == risk
        return Button {
            filter = risk
        } label: {
            HStack(spacing: 6) {
                if let risk {
                    RiskDot(risk: risk, size: 8).environment(\.colorScheme, isOn ? oppositeScheme : scheme)
                }
                Text(title).fontWeight(.medium)
                Text(count, format: .number).monospacedDigit().opacity(0.6)
            }
            .foregroundStyle(isOn ? Color.onInk : Color.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isOn ? Color.ink : Color.ink.opacity(0.08), in: Capsule())
            .hoverHighlight(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// What is ticked here, the ways to tick more, and the one primary action.
    private var footer: some View {
        let all = model.items[category] ?? []
        let selected = all.filter { model.checked.contains($0.id) }
        let safe = rows.filter { $0.isRemovable && $0.risk == .safe }
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if category == .largeFolders {
                    Text("View only · \(all.count) folders · \(all.dedupedSize.byteText)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.isEmpty ? "Nothing selected" : "\(selected.dedupedSize.byteText) selected")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .motion(value: selected.count)
                        // The button removes everything ticked, in every category.
                        Text("\(selected.count) of \(all.count) items here"
                             + (model.checked.count > selected.count ? " · \(model.checkedSize.byteText) across Prune" : ""))
                            .font(.callout)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !selected.isEmpty {
                        Button("Deselect All") { model.setChecked(false, ids: all.map(\.id)) }
                    }
                    Button("Select All Safe") { model.setChecked(true, ids: safe.map(\.id)) }
                        .disabled(safe.isEmpty)
                        .help(safe.isEmpty ? "Nothing here is marked Safe" : "Tick every item marked Safe")
                    Button(model.checked.isEmpty ? "Free Up Space…" : "Free Up \(model.checkedSize.byteText)…") {
                        model.requestClean()
                    }
                    .buttonStyle(SolidButtonStyle())
                    .disabled(!model.canClean)
                    .help("Review what you’ve selected before removing it (⌘⌫)")
                }
            }
            .buttonStyle(QuietButtonStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }
}

/// A risk dot plus a word; nothing depends on colour.
struct StatusLabel: View {
    let item: Item

    var body: some View {
        HStack(spacing: 8) {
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
