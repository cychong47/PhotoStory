import SwiftUI

struct PostListView: View {
    let onBack: () -> Void
    let onSelect: (PostSummary) -> Void

    @EnvironmentObject var settings: AppSettings
    @State private var posts: [PostSummary] = []
    @State private var isLoading = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.4)
            contentArea
        }
        .background(Theme.background)
        .onAppear { loadPosts() }
    }

    private var headerBar: some View {
        LibraryHeader(title: "Browse Posts", onBack: onBack) {
            if !isLoading && !posts.isEmpty {
                Text(posts.count == 1 ? "1 post" : "\(posts.count) posts")
                    .foregroundStyle(.secondary)
            }
            Button(action: loadPosts) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Refresh posts")
                .accessibilityLabel("Refresh posts")
                .disabled(isLoading || settings.contentPath.isEmpty)
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        if settings.contentPath.isEmpty {
            placeholder("Configure a blog profile in Settings first.")
        } else if isLoading {
            ProgressView("Loading posts…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        } else if posts.isEmpty {
            placeholder("No posts found in \(settings.contentPath)")
        } else {
            List(posts) { post in
                Button { onSelect(post) } label: {
                    PostRowView(post: post)
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.background)
                .listRowSeparatorTint(Theme.hairline)
                .listRowInsets(EdgeInsets(top: 0, leading: Theme.Layout.gap, bottom: 0, trailing: Theme.Layout.gap))
            }
            .listStyle(.plain)
            .background(Theme.background)
            .scrollContentBackground(.hidden)
        }
    }

    private func placeholder(_ message: String) -> some View {
        VStack {
            Spacer()
            Image(systemName: "doc.text.magnifyingglass")
                .font(.largeTitle).foregroundStyle(Theme.libraryTint)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    private func loadPosts() {
        guard !settings.contentPath.isEmpty else { return }
        isLoading = true
        let path = settings.contentPath
        DispatchQueue.global(qos: .userInitiated).async {
            let result = PostIndexer.scan(contentPath: path)
            DispatchQueue.main.async {
                posts = result
                isLoading = false
            }
        }
    }
}

// MARK: - Row

private struct PostRowView: View {
    let post: PostSummary
    @State private var hovering = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        HStack(spacing: Theme.Layout.gap) {
            Text(Self.dateFormatter.string(from: post.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: Theme.Layout.dateWidth, alignment: .leading)

            Text(post.title)
                .font(.body.weight(.medium))
                .layoutPriority(1)
                .lineLimit(1)

            if post.isDraft {
                Text("Draft")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15))
                    .foregroundStyle(.orange)
                    .clipShape(Capsule())
            }

            if !post.series.isEmpty {
                Text("Series: \(post.series)")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.accent.opacity(0.14))
                    .foregroundStyle(Theme.accent)
                    .clipShape(Capsule())
            }

            ForEach(post.categories.prefix(2), id: \.self) { cat in
                Text(cat)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.chipBg)
                    .clipShape(Capsule())
            }

            if post.categories.count > 2 {
                Text("+\(post.categories.count - 2)").font(.caption).foregroundStyle(.secondary)
                    .help(post.categories.dropFirst(2).joined(separator: ", "))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(hovering ? Theme.selection : Color.secondary)
                .accessibilityHidden(true)
        }
        .lineLimit(1)
        .padding(.vertical, Theme.Layout.gap)
        .padding(.horizontal, Theme.Layout.small)
        .background(hovering ? Theme.chipBg : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Layout.small))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
