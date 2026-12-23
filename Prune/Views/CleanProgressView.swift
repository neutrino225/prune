import SwiftUI

struct CleanProgressView: View {
    let run: CleanRun
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if run.finished {
                Text(headline).font(.sectionTitle).monospacedDigit().accessibilityAddTraits(.isHeader)
                if run.trashed > 0 {
                    Text("Empty the Trash when you’re ready to get back \(run.trashed.byteText).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Making room…").font(.sectionTitle)
                ProgressView(value: Double(run.outcomes.count), total: Double(max(run.total, 1))) {
                    Text("\(run.outcomes.count) of \(run.total)").monospacedDigit()
                }
            }

            List(run.outcomes) { outcome in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: outcome.succeeded ? "checkmark.circle" : "xmark.circle.fill")
                        .foregroundStyle(Color.ink)
                        .accessibilityLabel(outcome.succeeded ? "Removed" : "Couldn’t remove")
                    VStack(alignment: .leading) {
                        Text(outcome.item.title).lineLimit(1).truncationMode(.middle)
                        if let error = outcome.error {
                            Text(error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    Spacer()
                    Text(outcome.succeeded ? outcome.freed.byteText : "Kept")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .frame(height: 240)
            .card()

            HStack {
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(SolidButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!run.finished)
            }
        }
        .padding(20)
    }

    private var headline: String {
        let failed = run.failures.count
        let main = run.freed == 0 && run.trashed > 0
            ? "Moved \(run.trashed.byteText) to the Trash" : "You freed up \(run.freed.byteText)"
        return failed == 0 ? main : "\(main). \(failed) couldn’t be removed"
    }
}
