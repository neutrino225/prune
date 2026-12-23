import SwiftUI

struct ItemInspector: View {
    let item: Item?

    var body: some View {
        if let item {
            Form {
                Section {
                    Text(item.title).font(.sectionHeadline).textSelection(.enabled)
                    LabeledContent("Size") { Text(item.size.byteText).monospacedDigit() }
                    LabeledContent("Status") { StatusLabel(item: item) }
                    if let modified = item.modified {
                        LabeledContent("Last changed") { Text(modified, format: .dateTime.day().month().year()) }
                    }
                }
                Section("What this is") {
                    Text(item.reason)
                }
                Section(item.isRemovable ? "If you remove it" : "What you can do") {
                    Text(item.cost)
                }
                if let action = item.action {
                    Section("What Prune runs") {
                        Text(action.preview(forced: item.risk == .hasWork))
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                    }
                }
                if let path = item.path {
                    Section("Where it is") {
                        Text(path.path).font(.callout).textSelection(.enabled)
                        Button("Reveal in Finder") { ItemActions.reveal([item]) }.buttonStyle(QuietButtonStyle())
                    }
                }
            }
            .formStyle(.grouped)
        } else {
            EmptyState(symbol: "info", title: "Pick an item",
                       message: "Select one row to see what it is and what removing it means.")
        }
    }
}
