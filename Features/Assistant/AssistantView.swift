import SwiftUI

/// Quick options on the assistant home (Design folder: View progress, Log a meal, Daily reports, Step counter).
enum AssistantPanel: String, Identifiable, CaseIterable {
    case results, logMeal, diet, steps, weight

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .results: "View progress"
        case .logMeal: "Log a meal"
        case .diet: "Daily reports"
        case .steps: "Step counter"
        case .weight: "My weight"
        }
    }

    var symbol: String {
        switch self {
        case .results: "chart.line.uptrend.xyaxis"
        case .logMeal: "fork.knife"
        case .diet: "doc.text"
        case .steps: "figure.walk"
        case .weight: "scalemass"
        }
    }

    /// Options that live in a tab open there; the rest open as a sheet.
    var tab: AppTab? {
        switch self {
        case .results: .progress
        case .diet: .diet
        case .steps: .steps
        case .logMeal, .weight: nil
        }
    }
}

/// The bottom tab bar (Liquid Glass) around the assistant and the three detail screens.
struct MainTabView: View {
    @State private var tab: AppTab = .assistant

    var body: some View {
        TabView(selection: $tab) {
            Tab("Assistant", systemImage: "sparkles", value: AppTab.assistant) {
                AssistantView { tab = $0 }
            }
            Tab("Reports", systemImage: "doc.text", value: AppTab.diet) {
                DietView(showsDone: false)
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                ResultsView(showsDone: false)
            }
            Tab("Activity", systemImage: "figure.walk", value: AppTab.steps) {
                StepsView(showsDone: false)
            }
        }
    }
}

/// Home: greeting, the fluid orb, quick options, today's widgets and suggestions,
/// plus a text/voice bar to ask for anything.
struct AssistantView: View {
    @Environment(AppModel.self) private var model
    var openTab: (AppTab) -> Void = { _ in }

    @State private var sheet: AssistantPanel?
    @State private var showSettings = false
    @State private var speakingSince = Date.now
    @State private var input = ""
    @State private var voice = VoiceInput()
    @State private var exchange: Exchange?
    @State private var capture: CaptureRequest?

    /// Opens the meal assistant (SPEC §18.1), optionally with what was already said.
    struct CaptureRequest: Identifiable {
        let id = UUID()
        var text: String?
    }

    struct Exchange: Equatable {
        var asked: String
        var reply: String
    }

    var body: some View {
        let snapshot = model.snapshot
        let message = AssistantMessage.make(from: snapshot)

        ZStack {
            AssistantBackground()
            ScrollView {
                VStack(spacing: 20) {
                    header
                    AssistantOrb(mood: voice.isActive ? .thinking : message.mood,
                                 speakingSince: speakingSince, level: voice.level)
                        .frame(width: 230, height: 230)
                        .padding(.vertical, -24)
                        .onTapGesture { speakingSince = .now }

                    greeting(message: message)

                    if let exchange { conversation(exchange) }
                    if let problem = voice.problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.amber).multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    quickOptions

                    if let status = snapshot.status, let targets = snapshot.targets {
                        TodayRingsCard(eaten: status.eaten, target: targets.macros) { open(.diet) }
                            .padding(.horizontal, 16)
                        WeekBudgetCard(snapshot: snapshot) { open(.results) }
                            .padding(.horizontal, 16)
                    }
                    StepsWidget(steps: snapshot.stepsToday, goal: snapshot.stepGoal,
                                healthOn: model.profile.healthEnabled) { open(.steps) }
                        .padding(.horizontal, 16)

                    if !snapshot.suggestions.isEmpty {
                        suggestions(snapshot)
                    }
                    if let plan = snapshot.compensation, !plan.actions.isEmpty {
                        compensation(plan)
                    }
                }
                .padding(.bottom, 24)
                .animation(.smooth(duration: 0.45), value: message)
                .animation(.smooth(duration: 0.45), value: exchange)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .bottom) {
            AssistantInputBar(text: $input, voice: voice, onSubmit: handle) {
                Task { await voice.toggle { handle($0) } }
            }
            .padding(.top, 10)
            .background {
                LinearGradient(stops: [.init(color: Theme.night.opacity(0), location: 0),
                                       .init(color: Theme.night.opacity(0.94), location: 0.3)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .onChange(of: message) { speakingSince = .now }
        .sheet(item: $sheet) { panel in
            PanelView(panel: panel)
                .presentationDetents(panel == .weight ? [.medium] : [.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $capture) { request in
            MealCaptureView(initialText: request.text).presentationDragIndicator(.visible)
        }
        .onDisappear { voice.cancel() }
    }

    // MARK: Sections

    private var header: some View {
        HStack {
            Text(model.snapshot.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L10n.locale)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.body.weight(.medium)).frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(Text("Settings"))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func greeting(message: AssistantMessage) -> some View {
        let name = model.profile.name.trimmingCharacters(in: .whitespaces)
        return VStack(spacing: 8) {
            Text(name.isEmpty ? String(localized: "Hi there!") : String(localized: "Hi, \(name)!"))
                .font(.title.weight(.semibold))
            Text("How can I help your nutrition goals today?")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.85))
            VStack(spacing: 2) {
                Text(message.headline).font(.callout.weight(.semibold)).foregroundStyle(Theme.frost)
                if let detail = message.detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
            .id(message)
            .transition(.blurReplace)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
    }

    private func conversation(_ exchange: Exchange) -> some View {
        VStack(spacing: 8) {
            HStack {
                Spacer(minLength: 60)
                Text(exchange.asked)
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.buttonGradient.opacity(0.85), in: .rect(cornerRadius: 18))
            }
            HStack {
                Label { Text(exchange.reply) } icon: { Image(systemName: "sparkles").foregroundStyle(Theme.frost) }
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassEffect(.regular, in: .rect(cornerRadius: 18))
                Spacer(minLength: 40)
            }
        }
        .padding(.horizontal, 16)
        .transition(.blurReplace)
    }

    private var quickOptions: some View {
        GlassEffectContainer(spacing: 10) {
            FlowLayout(spacing: 10) {
                ForEach(AssistantPanel.allCases) { option in
                    Button { open(option) } label: {
                        Label { Text(option.title) } icon: { Image(systemName: option.symbol) }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func suggestions(_ snapshot: CoachSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Suggested to hit your protein goal").font(.headline)
                Spacer()
                Button("See all") { sheet = .logMeal }.font(.subheadline).foregroundStyle(Theme.mint)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(snapshot.suggestions.prefix(4)) { item in
                    SuggestionTile(item: item) { log(item) }
                        .contextMenu {
                            Button { model.setDisliked(item.ref, true) } label: {
                                Label("Don't suggest this", systemImage: "hand.thumbsdown")
                            }
                        }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func compensation(_ plan: CompensationPlan) -> some View {
        GlassCard {
            Label("Coach", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.frost)
            ForEach(plan.actions.indices, id: \.self) { i in
                Text(ReasonText.action(plan.actions[i])).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(plan.notes.indices, id: \.self) { i in
                Text(ReasonText.note(plan.notes[i])).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Actions

    private func open(_ panel: AssistantPanel, text: String? = nil) {
        speakingSince = .now
        if panel == .logMeal {
            capture = CaptureRequest(text: text)
        } else if let tab = panel.tab {
            openTab(tab)
        } else {
            sheet = panel
        }
    }

    private func log(_ item: SuggestionItem) {
        withAnimation(.smooth) {
            model.log(item)
            exchange = Exchange(asked: String(localized: "Log \(L10n.name(en: item.titleEn, ar: item.titleAr))"),
                                reply: String(localized: "Logged: \(L10n.name(en: item.titleEn, ar: item.titleAr))"))
        }
        speakingSince = .now
    }

    private func handle(_ text: String) {
        let reply = AssistantReply.make(for: IntentParser.parse(text), snapshot: model.snapshot,
                                        unit: model.profile.weightUnit)
        withAnimation(.smooth) { exchange = Exchange(asked: text, reply: reply.text) }
        speakingSince = .now
        switch reply.action {
        case .none: break
        case .open(let panel):
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                open(panel, text: text)
            }
        case .settings: showSettings = true
        case .logWeight(let kg): Task { await model.logWeight(kg: kg) }
        }
    }
}

/// Four rings: calories, protein, carbs, fat.
struct TodayRingsCard: View {
    var eaten: Macros
    var target: Macros
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            GlassCard {
                HStack {
                    Text("Today").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    MiniRing(title: "kcal", value: eaten.kcal, target: target.kcal, color: Theme.calories)
                    MiniRing(title: "Protein", value: eaten.protein, target: target.protein, color: Theme.protein)
                    MiniRing(title: "Carbs", value: eaten.carbs, target: target.carbs, color: Theme.carbs)
                    MiniRing(title: "Fat", value: eaten.fat, target: target.fat, color: Theme.fat)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct MiniRing: View {
    var title: LocalizedStringResource
    var value: Double
    var target: Double
    var color: Color

    var body: some View {
        let ratio = target > 0 ? min(1, value / target) : 0
        let over = target > 0 && value > target * 1.1
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(.white.opacity(0.08), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: ratio)
                    .stroke(over ? Theme.amber : color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .environment(\.layoutDirection, .leftToRight)  // rings start at 12 o'clock in RTL too
                    .shadow(color: color.opacity(0.6), radius: 5)
                Text(value.whole).font(.footnote.weight(.semibold).monospacedDigit()).minimumScaleFactor(0.7)
            }
            .frame(width: 62, height: 62)
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("/ \(target.whole)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Steps today with a live progress bar.
struct StepsWidget: View {
    var steps: Int?
    var goal: Int
    var healthOn: Bool
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            GlassCard {
                HStack(spacing: 12) {
                    Image(systemName: "figure.walk")
                        .font(.title3)
                        .foregroundStyle(Theme.sky)
                        .frame(width: 42, height: 42)
                        .background(Theme.sky.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Step counter").font(.headline)
                        if healthOn {
                            Text("\((steps ?? 0).text) of \(goal.text) steps").font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Connect Apple Health to count steps").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
                }
                if healthOn {
                    GeometryReader { geo in
                        let ratio = goal > 0 ? min(1, Double(steps ?? 0) / Double(goal)) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.08))
                            Capsule().fill(Theme.buttonGradient).frame(width: max(10, geo.size.width * ratio))
                        }
                    }
                    .frame(height: 10)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// A suggestion card in the 2-column grid ("Popular topics" style).
struct SuggestionTile: View {
    var item: SuggestionItem
    var onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: item.kind == .meal ? "takeoutbag.and.cup.and.straw" : "fork.knife")
                    .font(.body)
                    .foregroundStyle(Theme.frost)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.08), in: Circle())
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Theme.buttonGradient, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Log \(L10n.name(en: item.titleEn, ar: item.titleAr))"))
            }
            Text(L10n.name(en: item.titleEn, ar: item.titleAr))
                .font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true)
            Text(servingText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 6) {
                Text("+\(item.macros.protein.whole) g protein").foregroundStyle(Theme.mint)
                Text("·").foregroundStyle(.tertiary)
                Text("\(item.macros.kcal.whole) kcal").foregroundStyle(.secondary)
            }
            .font(.caption.weight(.medium))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var servingText: String {
        guard item.kind != .meal else { return String(localized: "Saved meal") }
        let serving = L10n.name(en: item.servingEn, ar: item.servingAr)
        return item.quantity == 1 ? serving : "\(item.quantity.decimals(1)) × \(serving)"
    }
}

/// Routes a sheet option to its view.
struct PanelView: View {
    var panel: AssistantPanel

    var body: some View {
        switch panel {
        case .logMeal: LogMealView()
        case .diet: DietView()
        case .results: ResultsView()
        case .steps: StepsView()
        case .weight: WeightView()
        }
    }
}
