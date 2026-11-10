import SwiftUI

/// One line of the chat with the assistant. Replies can point to a screen, shown as a button.
struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    var fromOwner: Bool
    var text: String
    var action: AssistantAction?
    /// What was typed, handed to the meal assistant when the button opens it.
    var mealText: String?
}

/// The conversation with the assistant, on its own screen so the home stays clean (SPEC §14).
/// It lasts for the session only.
struct AssistantChatView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var voice = VoiceInput()
    @State private var capture: AssistantView.CaptureRequest?
    @State private var showWeight = false
    @State private var showSettings = false
    @State private var showSuggestions = false
    @State private var panel: AssistantPanel?
    @State private var speakingSince = Date.now

    private let examples: [LocalizedStringResource] = ["What's left today?", "What should I eat?"]

    var body: some View {
        NavigationStack {
            ZStack {
                AssistantBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if model.chat.isEmpty { emptyState }
                            ForEach(model.chat) { line in
                                bubble(line).id(line.id)
                            }
                            if let problem = voice.problem {
                                Text(problem).font(.footnote).foregroundStyle(Theme.amber)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: model.chat.count) {
                        guard let last = model.chat.last else { return }
                        withAnimation(.smooth) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                    .onAppear {
                        if let last = model.chat.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .navigationTitle(Text("Chat"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { withAnimation(.smooth) { model.clearChat() } } label: {
                        Label("Clear the chat", systemImage: "trash")
                    }
                    .disabled(model.chat.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                AssistantInputBar(text: $input, voice: voice, placeholder: "Ask about your day…", onSubmit: send) {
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
            .sheet(item: $capture) { request in
                MealCaptureView(initialText: request.text).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showWeight) {
                WeightView().presentationDetents([.medium]).presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showSuggestions) { MealSuggestionsView() }
            .sheet(item: $panel) { panel in
                PanelView(panel: panel).presentationDragIndicator(.visible)
            }
        }
        .onDisappear { voice.cancel() }
    }

    // MARK: Lines

    private var emptyState: some View {
        VStack(spacing: 14) {
            AssistantOrb(mood: voice.isActive ? .thinking : .calm, speakingSince: speakingSince, level: voice.level)
                .frame(width: 110, height: 110)
            Text("How can I help your nutrition goals today?")
                .font(.headline)
                .multilineTextAlignment(.center)
            ForEach(examples.indices, id: \.self) { i in
                Button { send(String(localized: examples[i])) } label: {
                    Text(examples[i]).font(.subheadline)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(.top, 24)
    }

    @ViewBuilder
    private func bubble(_ line: ChatLine) -> some View {
        if line.fromOwner {
            HStack {
                Spacer(minLength: 60)
                Text(line.text)
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.buttonGradient.opacity(0.85), in: .rect(cornerRadius: 18))
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    Label { Text(line.text) } icon: { Image(systemName: "sparkles").foregroundStyle(Theme.frost) }
                        .font(.callout)
                    if let action = line.action, let title = Self.title(action) {
                        Button { perform(action, mealText: line.mealText) } label: {
                            Label { Text(title) } icon: { Image(systemName: Self.symbol(action)) }
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
                Spacer(minLength: 40)
            }
        }
    }

    // MARK: Actions

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        withAnimation(.smooth) { model.ask(trimmed) }
    }

    private func perform(_ action: AssistantAction, mealText: String?) {
        switch action {
        case .open(.logMeal): capture = AssistantView.CaptureRequest(text: mealText)
        case .open(.weight): showWeight = true
        case .open(let other):
            // A sheet over the chat: a swipe down comes back to the conversation.
            panel = other
        case .settings: showSettings = true
        case .suggestions: showSuggestions = true
        case .none, .logWeight: break
        }
    }

    private static func title(_ action: AssistantAction) -> LocalizedStringResource? {
        switch action {
        case .open(let panel): panel.title
        case .settings: "Settings"
        case .suggestions: "Meal suggestions"
        case .none, .logWeight: nil
        }
    }

    private static func symbol(_ action: AssistantAction) -> String {
        switch action {
        case .open(let panel): panel.symbol
        case .settings: "gearshape"
        case .suggestions: "lightbulb"
        case .none, .logWeight: "sparkles"
        }
    }
}
