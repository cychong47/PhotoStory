import SwiftUI

struct LibraryHeader<Controls: View>: View {
    let title: String
    let onBack: () -> Void
    @ViewBuilder let controls: () -> Controls

    var body: some View {
        HStack(spacing: Theme.Layout.gap) {
            Button(action: onBack) { Label("Back", systemImage: "chevron.left") }
                .buttonStyle(.borderless)
            Divider().frame(height: Theme.Layout.inset)
            Text(title).font(.headline)
            Spacer()
            controls()
        }
        .padding(.horizontal, Theme.Layout.inset)
        .padding(.vertical, Theme.Layout.gap)
        .background(Theme.panel)
    }
}
