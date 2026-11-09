import FormCoachCore
import SwiftUI

struct RecordingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sets: [RecordedSet] = []
    @State private var isLoading = true
    @State private var pendingDelete: RecordedSet?
    @State private var errorMessage: String?

    private let store = RecordingStore()

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                } else if sets.isEmpty {
                    ContentUnavailableView(
                        "No Recordings",
                        systemImage: "record.circle",
                        description: Text("Recorded sets appear here.")
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Recordings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await reload() }
        .confirmationDialog(
            "Delete this set?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { set in
            Button("Delete", role: .destructive) { delete(set) }
        } message: { _ in
            Text("Its landmarks and any video are permanently removed from this iPhone.")
        }
        .alert("Couldn't Delete", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var list: some View {
        List(sets) { set in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(set.summary.participantId) · \(set.summary.exercise.displayName) · \(set.summary.view.displayName)")
                        .font(.headline)
                    Text(set.summary.startedAt, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(detail(for: set))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ShareLink(items: set.shareURLs) {
                    Label("Share", systemImage: "square.and.arrow.up")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }
            .swipeActions {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDelete = set
                }
            }
        }
    }

    private func detail(for set: RecordedSet) -> String {
        let reps = set.summary.reps.count
        let size = ByteCountFormatter.string(fromByteCount: set.byteCount, countStyle: .file)
        let video = set.videoURL == nil ? "no video" : "video"
        return "\(reps) rep\(reps == 1 ? "" : "s") · \(set.summary.intent.displayName) · \(video) · \(size)"
    }

    private func reload() async {
        let store = store
        sets = await Task.detached { store.loadAll() }.value
        isLoading = false
    }

    private func delete(_ set: RecordedSet) {
        do {
            try store.delete(set)
            sets.removeAll { $0.id == set.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
