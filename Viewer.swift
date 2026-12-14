import SwiftUI
import UniformTypeIdentifiers

@main
struct SupernoteViewer: App {
    @StateObject private var state = ViewerState()

    var body: some Scene {
        Window("Supernote Viewer", id: "viewer") {
            Viewer(state: state)
                .frame(minWidth: 440, minHeight: 420)
        }
        .defaultSize(width: 720, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…") { state.showPicker = true }
                    .keyboardShortcut("o")
            }
        }
    }
}

@MainActor
private final class ViewerState: ObservableObject {
    @Published var showPicker = false
    @Published var url: URL?
    @Published var note: Note?
    @Published var page = 0
    @Published var image: CGImage?
    @Published var error: String?
    @Published var opening = false
}

private struct Viewer: View {
    @ObservedObject var state: ViewerState

    var body: some View {
        content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary)
        .navigationTitle(state.url?.lastPathComponent ?? "Supernote Viewer")
        .toolbar {
            ToolbarItem {
                Button("Open Note", systemImage: "folder") { state.showPicker = true }
            }
            if let note = state.note {
                ToolbarItem {
                    pageControls(total: note.pageCount)
                }
            }
        }
        .fileImporter(isPresented: $state.showPicker, allowedContentTypes: [UTType(filenameExtension: "note") ?? .data]) { result in
            switch result {
            case .success(let file): select(file)
            case .failure(let failure): state.error = failure.localizedDescription
            }
        }
        .onOpenURL(perform: select)
        .task(id: state.url) { await loadNote() }
        .task(id: RenderRequest(url: state.note == nil ? nil : state.url, page: state.page)) {
            await renderPage()
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if let image = state.image {
                let pageNumber: Int = state.page + 1
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(Text(verbatim: "Page \(pageNumber)"))
                    .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
                    .padding(24)
            } else if let error = state.error {
                ContentUnavailableView("Unable to Display Note", systemImage: "exclamationmark.circle", description: Text(error))
            } else if state.opening || state.note != nil {
                ProgressView()
            } else {
                ContentUnavailableView {
                    Label("Open a Supernote Note", systemImage: "doc")
                } description: {
                    Text("Choose a .note file to view its pages.")
                } actions: {
                    Button("Open Note…") { state.showPicker = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func loadNote() async {
        guard let url = state.url else { return }
        let result = await Task.detached {
            Result { try Note(url: url) }
        }.value
        guard !Task.isCancelled else { return }
        state.opening = false
        switch result {
        case .success(let loaded): state.note = loaded
        case .failure(let failure): state.error = failure.localizedDescription
        }
    }

    private func renderPage() async {
        guard let note = state.note else { return }
        let index = state.page
        state.image = nil
        state.error = nil
        let result = await Task.detached {
            Result { try note.image(page: index) }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let rendered): state.image = rendered
        case .failure(let failure): state.error = failure.localizedDescription
        }
    }

    private func pageControls(total: Int) -> some View {
        let current = state.page + 1
        let label = "\(current) of \(total)"
        return HStack {
            Button("Previous Page", systemImage: "chevron.left") { state.page -= 1 }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(current == 1)
            Text(verbatim: label)
                .monospacedDigit()
            Button("Next Page", systemImage: "chevron.right") { state.page += 1 }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(current == total)
        }
        .labelStyle(.iconOnly)
    }

    private func select(_ file: URL) {
        guard file != state.url else { return }
        state.note = nil
        state.image = nil
        state.error = nil
        state.page = 0
        state.opening = true
        state.url = file
    }
}

private struct RenderRequest: Equatable {
    let url: URL?
    let page: Int
}
