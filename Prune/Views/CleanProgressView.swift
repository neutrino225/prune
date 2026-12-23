import SwiftUI

struct CleanProgressView: View {
    let run: CleanRun
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !run.finished {
                GeometryReader { proxy in
                    let fraction = Double(run.outcomes.count) / Double(max(run.total, 1))
                    Capsule().fill(Color.wash)
                    Capsule().fill(Color.ink)
                        .frame(width: max(proxy.size.width * fraction, 6))
                        .motion(.smooth(duration: 0.3), value: run.outcomes.count)
                }
                .frame(height: 6)
                .accessibilityElement()
                .accessibilityLabel("\(run.outcomes.count) of \(run.total) removed")
            }
            queue
            HStack {
                if !run.finished {
                    Text("You can keep using your Mac while this finishes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(SolidButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!run.finished)
            }
        }
        .padding(Space.sheet)
        // A tap on the trackpad as the last item goes.
        .sensoryFeedback(.success, trigger: run.finished) { _, finished in finished }
    }

    // MARK: - Header

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(run.finished ? "All done" : "Making room…")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(headline)
                .font(.displayTitle)
                .monospacedDigit()
                .contentTransition(.numericText())
                .motion(.default, value: run.outcomes.count)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var headline: String {
        if run.finished, run.freed == 0, run.trashed > 0 {
            return "Moved \(run.trashed.byteText) to the Trash"
        }
        return "\(run.freed.byteText) freed" + (run.finished ? "" : " so far")
    }

    private var detail: String {
        if let current = run.current {
            return "\(run.outcomes.count + 1) of \(run.total) · Removing \(current.title)"
        }
        var parts: [String] = []
        let removed = run.outcomes.count - run.failures.count
        parts.append("\(removed) \(removed == 1 ? "item" : "items") removed")
        if !run.failures.isEmpty { parts.append("\(run.failures.count) kept") }
        if run.trashed > 0, run.freed > 0 {
            parts.append("empty the Trash to get back \(run.trashed.byteText) more")
        } else if run.trashed > 0 {
            parts.append("empty the Trash when you’re ready")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Queue

    private var queue: some View {
        ScrollViewReader { proxy in
            ScrollView {
                CleanQueueList(run: run)
            }
            .frame(height: 264)
            .card()
            .onChange(of: run.current?.id) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// Every item in the run: finished, in progress, then waiting.
struct CleanQueueList: View {
    let run: CleanRun

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(run.queue) { item in
                QueueRow(item: item, outcome: run.outcome(for: item), isCurrent: run.current?.id == item.id)
                    .id(item.id)
                if item.id != run.queue.last?.id { Divider().padding(.leading, 46) }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct QueueRow: View {
    let item: Item
    let outcome: CleanOutcome?
    let isCurrent: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            status.frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                Text(outcome?.error ?? subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(outcome?.error == nil ? 1 : 3)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 12)
            Text(trailing)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .opacity(outcome == nil && !isCurrent ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var status: some View {
        if let outcome {
            Image(systemName: outcome.succeeded ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(Color.ink)
                .accessibilityLabel(outcome.succeeded ? "Removed" : "Kept")
        } else if isCurrent {
            ProgressView().controlSize(.small).accessibilityLabel("Removing")
        } else {
            Image(systemName: "circle").foregroundStyle(.secondary).accessibilityLabel("Waiting")
        }
    }

    private var subtitle: String {
        item.subtitle.isEmpty ? item.category.title : item.subtitle
    }

    private var trailing: String {
        guard let outcome else { return isCurrent ? "Removing…" : item.size.byteText }
        return outcome.succeeded ? outcome.freed.byteText : "Kept"
    }
}
