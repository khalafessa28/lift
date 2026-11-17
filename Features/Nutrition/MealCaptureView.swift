import PhotosUI
import SwiftUI

/// "Log a meal" as a conversation (SPEC §18.1): describe, say or photograph the meal, then confirm a draft.
struct MealCaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var date: Date = .now
    /// A sentence typed on the home screen ("I had kabsa"), read right away when it names a food.
    var initialText: String?
    /// Opened from the home's camera button: offer the camera choices right away.
    var opensCamera = false

    @State private var capture: MealCaptureModel?
    @State private var input = ""
    @State private var voice = VoiceInput()
    @State private var speakingSince = Date.now
    @State private var showCameraMenu = false
    @State private var showScanner = false
    @State private var camera: CameraTarget?
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var browse: BrowseRequest?
    @State private var loggedNote: String?

    enum CameraTarget: String, Identifiable {
        case meal, label
        var id: String { rawValue }
    }

    struct BrowseRequest: Identifiable {
        let id = UUID()
        var query: String
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AssistantBackground()
                if let capture { content(capture) }
            }
            .navigationTitle(Text("Log a meal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { browse = BrowseRequest(query: "") } label: {
                        Label("Food list", systemImage: "list.bullet")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                AssistantInputBar(text: $input, voice: voice, placeholder: "Describe the meal…",
                                  onSubmit: send, onCamera: { showCameraMenu = true }) {
                    Task { await voice.toggle(language: model.profile.speechLanguage) { send($0) } }
                }
                .padding(.top, 8)
                .background {
                    LinearGradient(stops: [.init(color: Theme.night.opacity(0), location: 0),
                                           .init(color: Theme.night.opacity(0.94), location: 0.35)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .overlay(alignment: .top) { loggedBanner }
            .confirmationDialog("Camera", isPresented: $showCameraMenu, titleVisibility: .hidden) {
                if BarcodeScannerView.isAvailable { Button("Scan a barcode") { showScanner = true } }
                if CameraPicker.isAvailable {
                    Button("Photo of the meal") { camera = .meal }
                    Button("Photo of a nutrition label") { camera = .label }
                }
                Button("Choose a photo") { showPhotoPicker = true }
            }
            .sheet(isPresented: $showScanner) { scanner }
            .fullScreenCover(item: $camera) { target in
                CameraPicker { image in photo(image, mode: target == .label ? .label : .meal) }
                    .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photo(image, mode: .meal)
                    }
                }
            }
            .sheet(item: $browse) { request in LogMealView(date: date, initialQuery: request.query) }
        }
        .task {
            start()
            if opensCamera {
                try? await Task.sleep(for: .milliseconds(450))
                showCameraMenu = true
            }
        }
        .onDisappear { voice.cancel() }
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ capture: MealCaptureModel) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                AssistantOrb(mood: mood(capture), speakingSince: speakingSince, voice: voice)
                    .frame(width: 130, height: 130)
                    .padding(.top, 4)

                header(capture)
                if capture.items.isEmpty, capture.phase != .working { AIModelChip() }

                if capture.phase == .working {
                    HStack(spacing: 10) {
                        ProgressView()
                        if let reading = capture.readingWith {
                            Text("Reading with \(reading.name)…").font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("Working out the values…").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .transition(.opacity)
                }
                if let problem = capture.problem {
                    Text(problem).font(.callout).foregroundStyle(Theme.amber).multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                if let question = capture.question {
                    HStack {
                        Label { Text(question) } icon: { Image(systemName: "sparkles").foregroundStyle(Theme.frost) }
                            .font(.callout)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .glassEffect(.regular, in: .rect(cornerRadius: 18))
                        Spacer(minLength: 30)
                    }
                    .padding(.horizontal, 16)
                }
                if !capture.items.isEmpty { draftCard(capture) }
                ForEach(capture.notFound, id: \.self) { word in notFoundRow(word, capture: capture) }
                if capture.items.isEmpty, capture.phase != .working, !model.aiReady { aiHint }
            }
            .padding(.bottom, 24)
            .animation(.smooth, value: capture.phase)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func header(_ capture: MealCaptureModel) -> some View {
        VStack(spacing: 6) {
            Text(capture.items.isEmpty ? "What did you eat?" : "Here's what I found")
                .font(.title2.weight(.semibold))
            Text(capture.items.isEmpty
                 ? "Type it, say it, or use the camera — for example: a medium plate of chicken kabsa and a cup of laban."
                 : capture.missingAmounts > 0
                 ? "Choose how much of each, then log it. More can be added below."
                 : "Adjust the amounts if needed, then log it. More can be added below.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }

    private func draftCard(_ capture: MealCaptureModel) -> some View {
        @Bindable var capture = capture
        let total = capture.totals
        return GlassCard {
            ForEach($capture.items) { $item in
                DraftItemRow(item: $item, onRemove: { capture.remove(item) })
                Divider().overlay(.white.opacity(0.08))
            }
            HStack {
                Text("Total").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(total.kcal.whole) kcal · \(total.protein.whole) g protein")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mint)
            }
            Picker("Meal", selection: $capture.slot) {
                ForEach(MealSlot.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if capture.missingAmounts > 0 {
                Label("Choose the amount of each item to log the meal.", systemImage: "scalemass")
                    .font(.footnote).foregroundStyle(Theme.amber)
            }
            Button(action: log) {
                Label("Log meal", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(capture.phase == .working || capture.missingAmounts > 0)
            if let readBy = capture.readBy { readByRow(readBy, capture: capture) }
        }
        .padding(.horizontal, 16)
    }

    /// Which model read the meal, and a way to have another one read it (to compare them).
    private func readByRow(_ readBy: AIModel, capture: MealCaptureModel) -> some View {
        HStack(spacing: 8) {
            Label { Text("Read by \(readBy.name)") } icon: { Image(systemName: "sparkles") }
                .font(.footnote).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            let others = capture.otherModels(app: model)
            if !others.isEmpty {
                Menu {
                    ForEach(others) { other in
                        Button(other.name) { Task { await capture.readAgain(with: other, app: model) } }
                    }
                } label: {
                    Label("Read again with…", systemImage: "arrow.triangle.2.circlepath").font(.footnote)
                }
                .disabled(capture.phase == .working)
            }
        }
    }

    private func notFoundRow(_ word: String, capture: MealCaptureModel) -> some View {
        GlassCard(padding: 14) {
            HStack {
                Label { Text("Not in the list: \(word)") } icon: { Image(systemName: "questionmark.circle") }
                    .font(.callout)
                Spacer()
                Button("Search") {
                    capture.clearNotFound(word)
                    browse = BrowseRequest(query: word)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 16)
    }

    private var aiHint: some View {
        GlassCard {
            Label("The assistant can do more", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.frost)
            Text("Foods that aren't in the list, labels and meal photos need the AI assistant. Add an API key in Settings to turn it on — foods from the list work without it.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var loggedBanner: some View {
        if let loggedNote {
            Text(loggedNote)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 18).padding(.vertical, 12)
                .glassEffect(.regular.tint(Theme.mint.opacity(0.35)), in: .capsule)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var scanner: some View {
        BarcodeScannerView { code in
            showScanner = false
            Task { await capture?.scanned(barcode: code, app: model) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            Text("Point the camera at the barcode").font(.callout.weight(.medium))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.bottom, 40)
        }
    }

    private func mood(_ capture: MealCaptureModel) -> OrbMood {
        if voice.isActive || capture.phase == .working { return .thinking }
        if capture.problem != nil { return .concerned }
        return capture.items.isEmpty ? .calm : .happy
    }

    // MARK: Actions

    private func start() {
        guard capture == nil else { return }
        let slot = Calendar.current.isDateInToday(date) ? model.snapshot.slot : MealTime.defaultSlot(at: date)
        let new = MealCaptureModel(date: date, slot: slot)
        capture = new
        if let text = initialText {
            let matcher = MealMatcher(library: model.library)
            if !matcher.match(text).items.isEmpty { send(text) }
        }
    }

    private func send(_ text: String) {
        guard let capture else { return }
        speakingSince = .now
        Task { await capture.submit(text, app: model) }
    }

    private func photo(_ image: UIImage, mode: MealAIMode) {
        guard let capture, let jpeg = MealPhoto.jpeg(image) else { return }
        let note = input
        input = ""
        speakingSince = .now
        Task { await capture.submitPhoto(jpeg, mode: mode, note: note, app: model) }
    }

    private func log() {
        guard let capture else { return }
        let count = capture.log(app: model)
        withAnimation(.smooth) { loggedNote = String(localized: "Logged: \(count.text) items") }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            dismiss()
        }
    }
}

/// One draft item: name, source, amount controls and its calories and protein.
struct DraftItemRow: View {
    @Binding var item: DraftItem
    var onRemove: () -> Void
    /// Typing the weight in the row itself. A text field inside a system alert didn't show the digits
    /// and didn't hand them back reliably, so typed grams were lost.
    @State private var typingGrams = false
    @State private var gramsText = ""
    @FocusState private var gramsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.name(en: item.nameEn, ar: item.nameAr)).font(.headline)
                Spacer(minLength: 4)
                SourceBadge(source: item.source)
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("Remove"))
            }
            if typingGrams {
                gramsField
            } else if item.needsAmount {
                amountChoice
            } else {
                HStack(spacing: 10) {
                    QuantityStepper(value: $item.quantity)
                    servingMenu
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(item.macros.kcal.whole) kcal").font(.subheadline.monospacedDigit())
                        Text("\(item.macros.protein.whole) g protein").font(.caption.monospacedDigit()).foregroundStyle(Theme.mint)
                    }
                }
            }
            HStack(spacing: 6) {
                if !item.needsAmount { Text("\(item.grams.whole) g") }
                if item.source != .library, !item.note.isEmpty { Text("· \(item.note)").lineLimit(1) }
            }
            .font(.caption).foregroundStyle(.secondary)
            if let issue = item.issues.first {
                Label(issue.text, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// No amount was said: the owner picks how many of the unit (or grams); nothing is counted until then.
    private var amountChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("How much?").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
                servingMenu
                Spacer(minLength: 4)
                let perUnit = item.per100g * (item.serving.grams / 100)
                Text("\(perUnit.kcal.whole) kcal each").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach([0.5, 1, 2, 3], id: \.self) { count in
                    Button {
                        withAnimation(.smooth) {
                            item.quantity = count
                            item.needsAmount = false
                        }
                    } label: {
                        Text(count.decimals(2)).font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(minWidth: 28)
                    }
                    .buttonStyle(.glass)
                }
                Button(action: startGrams) { Text("Grams…").lineLimit(1).fixedSize() }
                    .buttonStyle(.glass).font(.subheadline)
            }
        }
    }

    /// Weight typed by hand, Western or Arabic digits ("١٥٠", "٢٥٫٥").
    private var gramsField: some View {
        HStack(spacing: 8) {
            TextField("Amount in grams", text: $gramsText)
                .keyboardType(.decimalPad)
                .focused($gramsFocused)
                .font(.body.monospacedDigit())
                // Centred: with the Arabic keyboard the digits were laid out right-to-left from the
                // field's left edge and clipped, so what was typed didn't show.
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.white.opacity(0.1), in: .capsule)
            Text("g").foregroundStyle(.secondary)
            Button("OK", action: applyGrams)
                .buttonStyle(.glassProminent)
                .disabled(MealTextParser.typedGrams(gramsText) == nil)
            Button("Cancel") { withAnimation(.smooth) { typingGrams = false } }
                .buttonStyle(.glass)
        }
        .font(.subheadline)
    }

    private func startGrams() {
        // Plain digits, no grouping ("1,000" used to read back as 1 g); empty when no amount was said.
        gramsText = item.needsAmount ? "" : String(Int(item.grams.rounded()))
        withAnimation(.smooth) { typingGrams = true }
        gramsFocused = true
    }

    private func applyGrams() {
        guard let grams = MealTextParser.typedGrams(gramsText) else { return }
        withAnimation(.smooth) {
            item.setGrams(grams)
            typingGrams = false
        }
        gramsFocused = false
    }

    /// The unit: the food's servings, or grams.
    private var servingMenu: some View {
        Menu {
            ForEach(item.servings, id: \.self) { serving in
                Button(Self.title(serving)) { item.serving = serving }
            }
            Divider()
            Button("Amount in grams…", action: startGrams)
        } label: {
            HStack(spacing: 4) {
                Text(Self.title(item.serving)).lineLimit(2).multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func title(_ serving: LibraryServing) -> String {
        L10n.name(en: serving.nameEn, ar: serving.nameAr)
    }
}

/// − 1.5 + in half steps.
struct QuantityStepper: View {
    @Binding var value: Double

    var body: some View {
        HStack(spacing: 6) {
            Button { value = max(0.5, value - 0.5) } label: { Image(systemName: "minus").frame(width: 26, height: 26) }
                .accessibilityLabel(Text("Less"))
            Text(value.decimals(2)).font(.subheadline.weight(.semibold).monospacedDigit()).frame(minWidth: 28)
            Button { value += 0.5 } label: { Image(systemName: "plus").frame(width: 26, height: 26) }
                .accessibilityLabel(Text("More"))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.small)
    }
}

/// Where the values come from.
struct SourceBadge: View {
    var source: DraftSource

    var body: some View {
        switch source {
        case .library: Pill(text: String(localized: "From the list"), symbol: "checkmark.seal", tint: Theme.mint)
        case .myFood: Pill(text: String(localized: "My food"), symbol: "person.crop.circle", tint: Theme.aqua)
        case .estimate: Pill(text: String(localized: "Estimate"), symbol: "sparkles", tint: Theme.amber)
        case .web: Pill(text: String(localized: "From the web"), symbol: "globe", tint: Theme.sky)
        case .label: Pill(text: String(localized: "From the label"), symbol: "doc.text.viewfinder", tint: Theme.mint)
        case .barcode: Pill(text: String(localized: "Barcode"), symbol: "barcode", tint: Theme.mint)
        }
    }
}
