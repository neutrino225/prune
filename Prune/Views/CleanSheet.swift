import SwiftUI

/// Confirmation, then progress and summary.
struct CleanSheet: View {
    let model: AppModel
    @State private var includeHasWork = false

    var body: some View {
        Group {
            if let run = model.cleanRun {
                CleanProgressView(run: run) { model.dismissCleanSheet() }
            } else {
                confirmation
            }
        }
        .frame(width: 520)
        .interactiveDismissDisabled(model.isCleaning)
    }

    private var confirmation: some View {
        let plan = CleanConfirmation(selected: model.checkedItems, includeHasWork: includeHasWork,
                                     moveToTrash: model.settings.moveToTrash)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.title).font(.sectionTitle).monospacedDigit().accessibilityAddTraits(.isHeader)
                Text(plan.consequence)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            List {
                if !plan.regular.isEmpty {
                    Section {
                        ForEach(plan.regular) { item in
                            row(item, detail: "\(item.category.title) · \(item.subtitle). \(item.cost)")
                        }
                    } header: {
                        HStack(spacing: 6) {
                            RiskDot(risk: .safe)
                            Text("These items will be deleted · \(plan.regular.dedupedSize.byteText)")
                        }
                    }
                }
                if !plan.hasWork.isEmpty {
                    Section {
                        ForEach(plan.hasWork) { item in
                            row(item, detail: "\(item.subtitle) · \(item.reason)")
                        }
                    } header: {
                        HStack(spacing: 6) {
                            RiskDot(risk: .hasWork)
                            Text(includeHasWork ? "Your work · will be deleted" : "Your work · Prune keeps these unless you add them")
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .frame(height: 260)
            .card()

            if !plan.hasWork.isEmpty {
                Toggle("Also delete the \(plan.hasWork.count) with your work. You can’t get that work back.",
                       isOn: $includeHasWork)
            }

            HStack {
                Text("\(plan.size.byteText) selected")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                // Cancel is the default button; the destructive one never is.
                Button("Cancel", role: .cancel) { model.dismissCleanSheet() }
                    .buttonStyle(SolidButtonStyle())
                    .keyboardShortcut(.defaultAction)
                Button(plan.button, role: .destructive) {
                    model.clean(confirmed: includeHasWork ? Set(plan.hasWork.map(\.id)) : [])
                }
                .buttonStyle(OutlineButtonStyle())
                .disabled(plan.cleaning.isEmpty)
            }
        }
        .padding(20)
        .onExitCommand { model.dismissCleanSheet() }
    }

    private func row(_ item: Item, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: item.category.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Text(item.size.byteText).monospacedDigit().foregroundStyle(.secondary)
        }
        .help(item.path?.path ?? item.title)
        .accessibilityElement(children: .combine)
    }
}
