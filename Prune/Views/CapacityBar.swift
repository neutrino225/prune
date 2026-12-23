import SwiftUI

/// Segmented bar of the disk with a legend list underneath, like Storage in System Settings.
/// Segments are steps of ink; the legend names each with its size.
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
                    style: AnyShapeStyle(Color.ink.opacity(max(1 - Double(index) * 0.16, 0.18))))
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
            .frame(height: 14)
            .clipShape(.capsule)
            .overlay {
                if contrast == .increased { Capsule().stroke(Color.primary) }
            }
            .accessibilityHidden(true)

            FlowLayout(spacing: 18, lineSpacing: 6) {
                ForEach(segments) { segment in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(segment.style).frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(segment.id)
                        Text(segment.bytes.byteText).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Lays children out in rows, wrapping to a new row when one is full.
private struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for (subview, point) in zip(subviews, rows.points) {
            subview.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + rowHeight)
    }
}
