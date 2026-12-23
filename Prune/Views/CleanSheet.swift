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
        return VStack(alignment: .leading, spacing: Space.card) {
            VStack(alignment: .leading, spacing: Space.tight) {
                Text(plan.title).font(.sectionTitle).monospacedDigit().accessibilityAddTraits(.isHeader)
                Text(plan.consequence)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Short lists show whole; long ones scroll inside the card.
            ViewThatFits(in: .vertical) {
                items(plan)
                ScrollView { items(plan) }
            }
            .frame(maxHeight: 400)
            .padding(.horizontal, Space.card)
            .padding(.vertical, Space.small)
            .background(Color.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !plan.hasWork.isEmpty {
                Toggle("Also delete the \(plan.hasWork.count) with your work. You can’t get that work back.",
                       isOn: $includeHasWork)
            }

            HStack(spacing: Space.small) {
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
        .padding(Space.sheet)
        .onExitCommand { model.dismissCleanSheet() }
    }

    private func items(_ plan: CleanConfirmation) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !plan.regular.isEmpty {
                header(.safe, "Will be deleted", trailing: plan.regular.dedupedSize.byteText)
                ForEach(plan.regular) { item in
                    row(item, detail: "\(item.category.title) · \(item.subtitle). \(item.cost)")
                }
            }
            if !plan.hasWork.isEmpty {
                header(.hasWork, includeHasWork ? "Your work, will be deleted" : "Your work, kept unless you add it",
                       trailing: plan.hasWork.dedupedSize.byteText)
                ForEach(plan.hasWork) { item in
                    row(item, detail: "\(item.subtitle) · \(item.reason)")
                }
            }
        }
    }

    private func header(_ risk: Risk, _ title: String, trailing: String) -> some View {
        HStack(spacing: Space.tight) {
            RiskDot(risk: risk)
            Text(title).fontWeight(.semibold)
            Spacer()
            Text(trailing).monospacedDigit().fontWeight(.semibold)
        }
        .font(.callout)
        .padding(.vertical, Space.small)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: Item, detail: String) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.hairline).frame(height: 1)
            HStack(alignment: .top, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(item.size.byteText).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.vertical, Space.small)
        }
        .help(item.path?.path ?? item.title)
        .accessibilityElement(children: .combine)
    }
}
