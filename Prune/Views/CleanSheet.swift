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
        let plan = CleanConfirmation(selected: model.pendingItems, includeHasWork: includeHasWork,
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
            .padding(.vertical, Space.tight)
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
            // With nothing but ordinary items the title already says it all, so no heading.
            if !plan.regular.isEmpty {
                if !plan.hasWork.isEmpty {
                    header(.safe, "Will be deleted", trailing: plan.regular.dedupedSize.byteText)
                }
                ForEach(Array(plan.regular.enumerated()), id: \.element.id) { index, item in
                    row(item, place: "\(item.category.title) · \(item.subtitle)", note: item.cost,
                        divided: index > 0 || !plan.hasWork.isEmpty)
                }
            }
            if !plan.hasWork.isEmpty {
                header(.hasWork, includeHasWork ? "Your work, will be deleted" : "Your work, kept unless you add it",
                       trailing: plan.hasWork.dedupedSize.byteText)
                    .padding(.top, plan.regular.isEmpty ? 0 : Space.small)
                ForEach(plan.hasWork) { item in
                    row(item, place: "\(item.category.title) · \(item.subtitle)", note: item.reason, divided: true)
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

    /// Icon, then name over where it is over what removing it costs, with the size opposite the name.
    private func row(_ item: Item, place: String, note: String, divided: Bool) -> some View {
        VStack(spacing: 0) {
            if divided { Rectangle().fill(Color.hairline).frame(height: 1) }
            HStack(alignment: .top, spacing: Space.medium) {
                Image(systemName: item.category.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(Color.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                        Text(item.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text(item.size.byteText).fontWeight(.semibold).monospacedDigit()
                    }
                    Text(place)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !note.isEmpty {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
            }
            .padding(.vertical, Space.medium)
        }
        .help(item.path?.path ?? item.title)
        .accessibilityElement(children: .combine)
    }
}
