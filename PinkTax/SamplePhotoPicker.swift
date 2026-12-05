import SwiftUI

struct SamplePhotoPicker: View {
    let select: (UIImage, ShelfPhotoSource) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    #if DEBUG
                    if let url = Bundle.main.url(forResource: "PrivateDemoShelf", withExtension: "jpg"),
                       let image = UIImage(contentsOfFile: url.path) {
                        tile(image: image, title: "Composed demo image", id: "demo-lineup", source: .composed)
                    }
                    #endif
                    if let image = UIImage(named: "walgreens-disposables") {
                        tile(image: image, title: "Disposable razors", id: "walgreens-disposables", source: .sample)
                        Text("Walgreens, San Francisco").font(.caption)
                    }
                }
                .padding(20)
            }
            .background(Color.pinkPaper).foregroundStyle(Color.pinkInk)
            .toolbarBackground(Color.pinkBase, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle("Sample photos").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .tint(Color.pinkAccent)
        .presentationBackground(Color.pinkBase)
    }

    private func tile(image: UIImage, title: String, id: String, source: ShelfPhotoSource) -> some View {
        Button { select(image, source) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Text(title).font(.headline)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sample-photo-" + id)
    }
}
