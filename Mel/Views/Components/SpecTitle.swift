import SwiftUI

/// A header's spec name and size chip (V2-2, V2-36). The chip goes first when the column is narrow,
/// then the name truncates: neither raises the window's minimum width.
struct SpecTitle: View {
    let name: String
    let size: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.x8) {
                title.fixedSize()
                chip
            }
            title
        }
    }

    private var title: some View {
        Text(name).textStyle(Theme.Text.toolbarTitle).lineLimit(1)
    }

    private var chip: some View {
        Text(size)
            .textStyle(Theme.Text.caption)
            .foregroundStyle(Theme.Colors.bodyLabel)
            .padding(.horizontal, Theme.Space.x8)
            .frame(height: Theme.Size.stepBadge)
            .background(Theme.Colors.chipFill, in: Capsule())
            .fixedSize()
    }
}

#Preview { SpecTitle(name: "Yoga Studio Booking", size: "New product").padding() }
