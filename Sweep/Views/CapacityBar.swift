import SwiftUI

/// Segmented bar of the disk with a legend list underneath, like Storage in System Settings.
/// Segments are steps of the one accent; the legend names each with its size.
struct CapacityBar: View {
    let disk: DiskSpace
    let shares: [CategoryShare]
    @Environment(\.colorSchemeContrast) private var contrast

    private struct Segment: Identifiable {
        var id: String
        var bytes: Int64
        var style: AnyShapeStyle
    }

    private var segments: [Segment] {
        let used = max(disk.total - disk.free, 0)
        let reclaimable = shares.reduce(Int64(0)) { $0 + $1.bytes }
        // Largest first, so neighbouring shades are easy to tell apart.
        let ordered = shares.sorted { $0.bytes > $1.bytes }
        var result = ordered.enumerated().map { index, share in
            Segment(id: share.category.title, bytes: share.bytes,
                    style: AnyShapeStyle(Color.accentColor.opacity(max(1 - Double(index) * 0.14, 0.2))))
        }
        result.append(Segment(id: "Everything else", bytes: max(used - reclaimable, 0),
                              style: AnyShapeStyle(.tertiary)))
        result.append(Segment(id: "Free", bytes: disk.free, style: AnyShapeStyle(.quinary)))
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { geometry in
                let gaps = CGFloat(segments.count - 1) * 2
                let sum = segments.reduce(Int64(0)) { $0 + $1.bytes }
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.style)
                            .frame(width: max(0, (geometry.size.width - gaps) * Double(segment.bytes) / Double(max(sum, 1))))
                    }
                }
            }
            .frame(height: 18)
            .clipShape(.capsule)
            .overlay {
                if contrast == .increased { Capsule().stroke(Color.primary) }
            }
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                ForEach(segments) { segment in
                    HStack(spacing: 8) {
                        Circle().fill(segment.style).frame(width: 9, height: 9)
                            .accessibilityHidden(true)
                        Text(segment.id)
                        Spacer()
                        Text(segment.bytes.byteText).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }
}
