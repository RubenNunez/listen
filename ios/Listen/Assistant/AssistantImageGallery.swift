import SwiftUI
import ImageIO

struct AssistantImageGallery: View {
    let search: AssistantImageSearch
    let language: Language
    @State private var selected: Selection?
    private struct Selection: Identifiable {
        let result: WebImageResult
        let image: UIImage
        var id: String { result.id }
    }
    private func text(_ de: String, _ en: String) -> String { language == .de ? de : en }

    var body: some View {
        if search.phase != .idle {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(text("Bilder", "Images"), systemImage: "photo.on.rectangle")
                        .font(.headline)
                    Spacer()
                    Button(action: search.clear) { Image(systemName: "xmark") }
                        .accessibilityLabel(text("Bilder schließen", "Close images"))
                        .buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
                }
                Text(search.query).font(.subheadline).textSelection(.enabled)
                switch search.phase {
                case .loading:
                    HStack { ProgressView(); Text(text("Bilder werden gesucht …", "Searching for images…")) }
                    Button(text("Abbrechen", "Cancel"), action: search.cancel).buttonStyle(.bordered)
                case .found:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 16) {
                        ForEach(search.results) { result in
                            AssistantImageCard(result: result, language: language) { image in
                                selected = Selection(result: result, image: image)
                            }
                        }
                    }
                case .empty:
                    Text(text("Keine Bildtreffer auf Wikimedia Commons. Probiere einen anderen Suchbegriff.",
                              "No image results on Wikimedia Commons. Try another search term."))
                case .failed:
                    Text(text("Die Bildsuche ist gerade nicht erreichbar. Bitte versuche es erneut.",
                              "Image search is unavailable right now. Please try again."))
                case .cancelled:
                    Text(text("Bildsuche abgebrochen.", "Image search cancelled."))
                case .idle: EmptyView()
                }
                Text(text("Wikimedia Commons · Bildtreffer mit Quelle und Lizenz", "Wikimedia Commons · image results with source and license"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("assistant.images")
            .sheet(item: $selected) { selection in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Image(uiImage: selection.image).resizable().scaledToFit()
                                .accessibilityLabel(selection.result.title)
                            Text(selection.result.title).font(.headline).textSelection(.enabled)
                            Text(selection.result.author).font(.caption).textSelection(.enabled)
                            Text(selection.result.license).font(.caption).textSelection(.enabled)
                            Link(text("Originalquelle und Lizenz öffnen", "Open original source and license"), destination: selection.result.sourceURL)
                        }.padding()
                    }
                    .navigationTitle(text("Bild", "Image"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(text("Fertig", "Done")) { selected = nil }
                        }
                    }
                }
            }
        }
    }
}

private struct AssistantImageCard: View {
    let result: WebImageResult
    let language: Language
    let enlarge: (UIImage) -> Void
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if let image { enlarge(image) }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(.quaternary)
                    if let image { Image(uiImage: image).resizable().scaledToFit().padding(4) }
                    else if failed {
                        Label(language == .de ? "Vorschau nicht verfügbar" : "Preview unavailable", systemImage: "photo")
                            .font(.caption).foregroundStyle(.secondary).padding()
                    } else { ProgressView() }
                }.frame(height: 170)
            }
            .buttonStyle(.plain).disabled(image == nil)
            .accessibilityLabel(result.title)
            .accessibilityHint(language == .de ? "Bild vergrößern" : "Enlarge image")
            Text(result.title).font(.caption.weight(.medium)).lineLimit(3)
            Text([result.author, result.license].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(3)
            Link(language == .de ? "Quelle und Lizenz" : "Source and license", destination: result.sourceURL)
                .font(.caption)
        }
        .task(id: result.thumbnailURL) {
            image = nil; failed = false
            do {
                let data = try await WebImageSearch().thumbnailData(for: result)
                let decoded = await Task.detached(priority: .utility) { WebImageDecoding.thumbnail(data) }.value
                try Task.checkCancellation()
                if let decoded { image = UIImage(cgImage: decoded) } else { failed = true }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

enum WebImageDecoding {
    /// Bound decompression as well as transfer size. Only the first raster frame is decoded for a bounded still preview.
    nonisolated static func thumbnail(_ data: Data) -> CGImage? {
        guard data.count <= 2 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 16_384, height <= 16_384,
              width * height <= 32_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1280,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }
}
