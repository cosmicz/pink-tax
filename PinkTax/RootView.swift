import PhotosUI
import SwiftUI

@MainActor
struct RootView: View {
    @StateObject private var session: ShelfSession
    @StateObject private var camera = CameraController()
    @StateObject private var network = NetworkStatus.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showSaved = false
    @State private var showRehearsal = false
    @State private var showSamples = false
    @State private var selectingRegion = false

    #if DEBUG && targetEnvironment(simulator)
    private let replayShelf = ProcessInfo.processInfo.arguments.contains("--replay-shelf")
    #endif

    init(session: ShelfSession? = nil) {
        _session = StateObject(wrappedValue: session ?? AppDependencies.configured())
    }

    var body: some View {
        VStack(spacing: 18) {
            header
            #if DEBUG && targetEnvironment(simulator)
            if replayShelf { Text("SIMULATOR REPLAY").font(.caption.bold()) }
            #endif
            if !network.isOnline {
                Label("Offline · saved items stay available", systemImage: "wifi.slash").font(.caption.bold())
            }
            if session.isFixture {
                Text("REHEARSAL · SIMULATED OFFERS").font(.caption2.bold()).tracking(1.5)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.pinkPaper, in: Capsule())
            }
            if let photo = session.photo {
                if session.photoFromLibrary {
                    Label("Photo from your library", systemImage: "photo").font(.caption.bold())
                } else if session.photoSource == .composed {
                    Label("Composed demo image", systemImage: "photo.stack").font(.caption.bold())
                } else if session.photoSource == .sample {
                    Label("Sample photo", systemImage: "photo.on.rectangle").font(.caption.bold())
                }
                ShelfView(session: session, image: photo, selectingRegion: selectingRegion, isOnline: network.isOnline)
                shelfActions
            } else {
                cameraView
                captureActions
            }
            if let message = session.message ?? (session.photo == nil ? camera.errorMessage : nil) {
                Text(message).font(.footnote).multilineTextAlignment(.center)
                    .padding(12).frame(maxWidth: .infinity)
                    .background(Color.pinkPaper, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
        .background(Color.pinkBase.ignoresSafeArea())
        .foregroundStyle(Color.pinkInk)
        .sheet(isPresented: Binding(get: { session.selectedProductID != nil }, set: { if !$0 { session.selectedProductID = nil } })) {
            TwinCard(session: session)
        }
        .sheet(isPresented: $showSaved) { savedList }
        .sheet(isPresented: $showRehearsal) { RootView(session: AppDependencies.rehearsal()).presentationDragIndicator(.visible) }
        .sheet(isPresented: $showSamples) {
            SamplePhotoPicker { image, source in
                selectedPhoto = nil
                session.scan(image, source: source)
                showSamples = false
            }
        }
        .task {
            await session.loadSavedItems()
            #if DEBUG && targetEnvironment(simulator)
            if replayShelf {
                session.replayShelfPhoto(at: URL.documentsDirectory.appendingPathComponent("shelf-replay.jpg"))
                return
            }
            #endif
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--sample-shelf") {
                if !session.isFixture { showRehearsal = true; return }
                session.scanSample()
                if let index = args.firstIndex(of: "--open-product"), args.indices.contains(index + 1) {
                    for _ in 0..<1000 {
                        if session.slots.contains(where: { $0.id == args[index + 1] && $0.phase == .completed }) { break }
                        await Task.yield()
                    }
                    session.select(args[index + 1])
                }
                return
            }
            #endif
            await camera.start()
        }
        .onChange(of: network.isOnline) { _, _ in session.revalidate() }
        .onChange(of: showRehearsal) { _, showing in
            if showing { selectedPhoto = nil; camera.stop() }
            else if session.photo == nil { Task { await camera.start() } }
        }
        .onChange(of: session.photo == nil) { _, showingCamera in
            selectingRegion = false
            selectedPhoto = nil
            if showingCamera { Task { await camera.start() } } else { camera.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.revalidate()
                Task { await session.loadSavedItems(); if session.photo == nil { await camera.start() } }
            } else { camera.stop() }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Pink Tax").font(.system(size: 37, weight: .bold, design: .serif))
                Text("Same job. Different price?").font(.subheadline)
            }
            Spacer(minLength: 4)
            Button { showSaved = true } label: {
                VStack(spacing: 3) {
                    Text(money(session.potentialSavingsCents)).font(.headline.monospacedDigit())
                    Text("potential savings").font(.system(size: 9, weight: .medium))
                }
                .padding(12).background(Color.pinkPaper, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain).accessibilityLabel("Saved items, \(money(session.potentialSavingsCents)) potential savings")
        }
    }

    private var cameraView: some View {
        ZStack {
            Color.pinkInk
            if !camera.permissionDenied { CameraPreview(session: camera.session) }
            VStack {
                Text(camera.permissionDenied ? "Allow camera access to scan" : "Point at a shelf")
                    .font(.headline).padding(14)
                    .background(.ultraThinMaterial, in: Capsule())
                Spacer()
                if camera.permissionDenied {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.borderedProminent).tint(Color.pinkAccent)
                }
                Text("Keep the brand and pack count in view. Hold the shutter to scan.")
                    .font(.footnote).padding(12).background(.ultraThinMaterial, in: Capsule())
            }
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private var captureActions: some View {
        HStack(spacing: 24) {
            Button { if session.isFixture { session.scanSample() } else { showSamples = true } } label: {
                Label(session.isFixture ? "Sample" : "Samples", systemImage: "square.stack.3d.up").font(.subheadline.bold())
            }
            .accessibilityIdentifier("sample-shelf")
            Spacer()
            ShutterButton(isEnabled: camera.isReady && !session.isFixture) {
                camera.capture { image in session.scan(image) }
            }
            Spacer()
            if session.isFixture {
                Text("Hold to\nshoot").font(.caption).multilineTextAlignment(.center)
            } else {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Label("Photos", systemImage: "photo").font(.subheadline.bold())
                }
                .accessibilityLabel("Choose a shelf photo")
                .accessibilityIdentifier("import-shelf-photo")
                .task(id: selectedPhoto) {
                    guard let selection = selectedPhoto else { return }
                    let data = try? await selection.loadTransferable(type: Data.self)
                    guard !Task.isCancelled, selectedPhoto == selection else { return }
                    selectedPhoto = nil
                    guard session.photo == nil, !showRehearsal, !showSamples else { return }
                    session.importShelfPhoto(data)
                }
            }
        }
        .frame(height: 86)
    }

    private var shelfActions: some View {
        VStack(spacing: 10) {
            if !session.isFixture {
                Button(selectingRegion ? "Tap the product in the photo" : "Boxes off? Select one product") { selectingRegion.toggle() }
                    .font(.footnote.bold())
            }
            Text(session.identifying ? "One photo. A clearer choice." : "Tap a product to see the comparison")
                .font(.subheadline.bold())
            Button { session.reset(); Task { await camera.start() } } label: {
                Label("Reframe & retry", systemImage: "camera.rotate").frame(maxWidth: .infinity).padding(14)
            }
            .buttonStyle(.plain).background(Color.pinkInk, in: Capsule()).foregroundStyle(Color.pinkPaper)
            Text("Retailer website prices. A price gap does not establish its cause.")
                .font(.caption2).multilineTextAlignment(.center)
        }
    }

    private var savedList: some View {
        NavigationStack {
            List {
                Section("Potential savings · \(money(session.potentialSavingsCents))") {
                    if session.savedItems.isEmpty { Text("Save a verified lower-priced twin to start your list.").listRowBackground(Color.pinkBase) }
                    ForEach(session.savedItems) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.comparison.alternative?.title ?? item.comparison.product.name).font(.headline)
                            Text("\(money(item.potentialSavingsCents)) for the same quantity")
                            Text("Saved \(item.savedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption)
                        }
                        .listRowBackground(Color.pinkBase)
                    }
                }
            }
            .listRowBackground(Color.pinkBase)
            .scrollContentBackground(.hidden).background(Color.pinkPaper)
            .toolbarBackground(Color.pinkBase, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle("Dodged list")
            .toolbar { Button("Done") { showSaved = false } }
        }
        .tint(Color.pinkAccent)
        .presentationBackground(Color.pinkBase)
    }
}
