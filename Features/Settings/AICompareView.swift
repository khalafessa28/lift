import PhotosUI
import SwiftUI

/// Sends the same meal to two models at once and shows their readings side by side — the values the app
/// would log, how long each took and roughly what it cost (SPEC §18.3). Nothing is logged here.
struct AICompareView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var photo: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var first: AIModel?
    @State private var second: AIModel?
    @State private var lanes: [AIModel: Lane] = [:]
    @State private var running = false
    @FocusState private var typing: Bool

    enum Lane {
        case working
        case done(items: [DraftItem], question: String?, seconds: Double, cost: Double)
        case failed(String)
    }

    var body: some View {
        let available = model.aiModelsWithKeys
        Form {
            Section {
                TextField("For example: a medium plate of chicken kabsa and a cup of laban", text: $text, axis: .vertical)
                    .lineLimit(2...5)
                    .focused($typing)
                let hasPhoto = photo != nil
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label(hasPhoto ? "Change the photo" : "Add a photo", systemImage: "photo")
                }
                if photo != nil {
                    Button("Remove the photo", role: .destructive) { photo = nil; pickerItem = nil }
                }
            } header: {
                Text("Meal")
            }

            Section {
                Picker("First", selection: $first) {
                    ForEach(available) { Text($0.name).tag(Optional($0)) }
                }
                Picker("Second", selection: $second) {
                    ForEach(available) { Text($0.name).tag(Optional($0)) }
                }
                Button {
                    Task { await compare() }
                } label: {
                    HStack {
                        Label("Compare", systemImage: "rectangle.split.2x1")
                        if running { Spacer(); ProgressView() }
                    }
                }
                .disabled(running || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photo == nil)
                          || first == nil || second == nil || first == second)
            } footer: {
                Text("Both read the same meal with the same instructions. Costs are estimates from list prices; free allowances aren't counted. Nothing is logged here.")
            }

            ForEach([first, second].compactMap { $0 }.uniqued(), id: \.self) { m in
                if let lane = lanes[m] { laneSection(m, lane) }
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(AssistantBackground())
        .navigationTitle(Text("Compare the models"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: pickDefaults)
        .onChange(of: pickerItem) {
            Task {
                guard let data = try? await pickerItem?.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                photo = MealPhoto.jpeg(image)
            }
        }
    }

    // MARK: Results

    @ViewBuilder
    private func laneSection(_ m: AIModel, _ lane: Lane) -> some View {
        Section {
            switch lane {
            case .working:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Working out the values…").foregroundStyle(.secondary)
                }
            case .failed(let message):
                Text(message).font(.callout).foregroundStyle(Theme.amber)
            case let .done(items, question, seconds, cost):
                ForEach(items) { item in itemRow(item) }
                let total = items.map(\.macros).sum()
                HStack {
                    Text("Total").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(total.kcal.whole) kcal · \(total.protein.whole) g protein")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mint)
                }
                if let question {
                    Label { Text(question) } icon: { Image(systemName: "questionmark.bubble") }
                        .font(.footnote)
                }
                HStack {
                    Label(Self.duration(seconds), systemImage: "timer")
                    Spacer()
                    Label(Self.dollars(cost), systemImage: "dollarsign.circle")
                }
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                if model.profile.aiModel == m, model.profile.aiEnabled {
                    Label("Used for logging", systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(Theme.mint)
                } else {
                    Button("Use for logging") {
                        model.profile.aiModel = m
                        model.profile.aiEnabled = true
                        model.didChange()
                    }
                }
            }
        } header: {
            Text(m.name)
        }
    }

    private func itemRow(_ item: DraftItem) -> some View {
        let m = item.macros
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.name(en: item.nameEn, ar: item.nameAr)).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(item.grams.whole) g").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text("\(m.kcal.whole) kcal · P \(m.protein.whole) · C \(m.carbs.whole) · F \(m.fat.whole)")
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                SourceBadge(source: item.source)
                if !item.note.isEmpty {
                    Text(item.note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    // MARK: Running

    private func pickDefaults() {
        let available = model.aiModelsWithKeys
        guard first == nil || second == nil else { return }
        let chosen = AIProvider.allCases.filter(model.hasAIKey).map(model.profile.aiModel(for:))
        if chosen.count > 1 {
            first = chosen[0]
            second = chosen[1]
        } else {
            first = available.first
            second = available.dropFirst().first
        }
    }

    private func compare() async {
        let models = [first, second].compactMap { $0 }.uniqued()
        typing = false
        running = true
        defer { running = false }
        lanes = Dictionary(uniqueKeysWithValues: models.map { ($0, Lane.working) })
        let said = text
        let jpeg = photo
        let library = model.library
        let own = model.aiOwnFoods()
        let language = L10n.isArabic ? "Arabic" : "English"
        let readers = models.compactMap { model.mealAI(for: $0) }

        await withTaskGroup(of: (AIModel, Result<(AIMealResult, Double), AIError>).self) { group in
            for ai in readers {
                group.addTask {
                    let start = ContinuousClock.now
                    do {
                        let result = try await ai.read(text: said, photoJPEG: jpeg, library: library, ownFoods: own,
                                                       languageCode: language)
                        let elapsed = ContinuousClock.now - start
                        return (ai.model, .success((result, Self.seconds(elapsed))))
                    } catch let error as AIError {
                        return (ai.model, .failure(error))
                    } catch {
                        return (ai.model, .failure(.badResponse))
                    }
                }
            }
            for await (m, outcome) in group {
                lanes[m] = lane(for: m, outcome)
            }
        }
    }

    private func lane(for m: AIModel, _ outcome: Result<(AIMealResult, Double), AIError>) -> Lane {
        switch outcome {
        case .success(let (result, seconds)):
            let ownMatchable = model.repository.customFoods().map(MealDraftBuilder.matchable)
            let items = result.items.map { MealDraftBuilder.item(from: $0, library: model.library, ownFoods: ownMatchable) }
            if items.isEmpty { return .failed(String(localized: "I couldn't find any food in that.")) }
            let question = result.question.flatMap { $0.isEmpty ? nil : $0 }
            return .done(items: items, question: question, seconds: seconds, cost: result.usage.cost(m.price(on: .now)))
        case .failure(let error):
            return .failed(MealCaptureModel.message(for: error))
        }
    }

    // MARK: Formatting

    nonisolated private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private static func duration(_ seconds: Double) -> String {
        Duration.milliseconds(Int64((seconds * 1000).rounded()))
            .formatted(.units(allowed: [.seconds], width: .abbreviated, fractionalPart: .show(length: 1))
                .locale(L10n.locale))
    }

    private static func dollars(_ value: Double) -> String {
        "≈ " + value.formatted(.currency(code: "USD").precision(.fractionLength(value < 0.01 ? 4 : 3)).locale(L10n.locale))
    }
}

private extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
