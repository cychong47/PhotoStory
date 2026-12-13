import SwiftUI

struct ExistingPostPicker: View {
    let contentPath: String
    let onCancel: () -> Void
    let onEdit: (PostSummary) -> Void
    @State private var posts: [PostSummary] = []
    @State private var selectedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Select an existing post").font(.headline)
            if posts.isEmpty {
                Text("No posts found in the active blog.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(posts, selection: $selectedID) { post in
                    VStack(alignment: .leading) {
                        Text(post.title)
                        Text(post.date, style: .date).font(.caption).foregroundStyle(.secondary)
                    }.tag(post.id)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Edit") {
                    if let post = posts.first(where: { $0.id == selectedID }) { onEdit(post) }
                }.disabled(selectedID == nil)
            }
        }.padding(20).onAppear {
            guard !contentPath.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let found = PostIndexer.scan(contentPath: contentPath)
                DispatchQueue.main.async { posts = found }
            }
        }
    }
}
