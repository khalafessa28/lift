import SwiftUI

/// Talk to the coach (SPEC §19.3): it interviews for a plan, proposes one to accept, and answers questions
/// about exercises and recovery. Without the AI, the offline plan builder and the library still work.
struct CoachChatView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var input = ""
    @State private var voice = VoiceInput()
    @State private var showSetup = false
    @State private var showSettings = false

    private let examples: [LocalizedStringResource] = [
        "What does the Romanian deadlift work?",
        "How should I recover after leg day?",
    ]

    var body: some View {
        let chat = model.coachChat
        NavigationStack {
            ZStack {
                AssistantBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if model.coachAI == nil {
                                offCard
                            } else if chat.isEmpty {
                                emptyState
                            }
                            ForEach(chat.lines) { line in
                                bubble(line).id(line.id)
                            }
                            if chat.thinking {
                                HStack {
                                    ProgressView().padding(12)
                                        .glassEffect(.regular, in: .capsule)
                                    Spacer()
                                }
                                .id("thinking")
                            }
                            if let problem = voice.problem {
                                Text(problem).font(.footnote).foregroundStyle(Theme.amber)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: chat.lines.count) {
                        guard let last = chat.lines.last else { return }
                        withAnimation(.smooth) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                    .onChange(of: chat.thinking) {
                        if chat.thinking { withAnimation(.smooth) { proxy.scrollTo("thinking", anchor: .bottom) } }
                    }
                }
            }
            .navigationTitle(Text("Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CoachRoute.self) { CoachDestination(route: $0) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showSetup = true } label: {
                        Label("Plan form", systemImage: "list.bullet.clipboard")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { withAnimation(.smooth) { chat.clear() } } label: {
                        Label("Clear the chat", systemImage: "trash")
                    }
                    .disabled(chat.isEmpty || chat.thinking)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.coachAI != nil {
                    AssistantInputBar(text: $input, voice: voice, placeholder: "Ask the coach…", onSubmit: send) {
                        Task { await voice.toggle(language: model.profile.speechLanguage) { send($0) } }
                    }
                    .padding(.top, 8)
                    .disabled(chat.thinking)
                    .background {
                        LinearGradient(stops: [.init(color: Theme.night.opacity(0), location: 0),
                                               .init(color: Theme.night.opacity(0.94), location: 0.35)],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                    }
                }
            }
            .sheet(isPresented: $showSetup) { TrainingSetupView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .onDisappear { voice.cancel() }
    }

    // MARK: States

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.system(size: 44)).foregroundStyle(Theme.mint)
            Text("Your training coach").font(.headline)
            Text("Ask for a plan, about an exercise, or about recovery.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showSetup = true } label: {
                Label("Build me a training plan", systemImage: "list.bullet.clipboard")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(GradientButtonStyle())
            Text("A short form first: goal, place, days and level. Then the suitable plans to choose from.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            ForEach(examples.indices, id: \.self) { i in
                Button { send(String(localized: examples[i])) } label: {
                    Text(examples[i]).font(.subheadline)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(.top, 24)
    }

    /// Shown while the coach's AI is off: what it would send, and the offline alternatives.
    private var offCard: some View {
        GlassCard {
            Label("The coach chat uses AI", systemImage: "sparkles").font(.headline)
            Text("To chat, the coach sends a training summary — days, goal, age, sex, weight rounded to the kg, your plan and recent check-ins — to the AI service you chose. Never your food diary, Health data or name.")
                .font(.callout).foregroundStyle(.secondary)
            if model.coachAIPossible {
                Button { model.setCoachAI(true) } label: {
                    Text("Turn on the AI coach").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GradientButtonStyle())
            } else {
                Button { showSettings = true } label: {
                    Text("Add an API key in Settings").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GradientButtonStyle())
            }
            Button { showSetup = true } label: {
                Label("Build a plan offline instead", systemImage: "wifi.slash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .padding(.top, 12)
    }

    // MARK: Lines

    @ViewBuilder
    private func bubble(_ line: CoachLine) -> some View {
        if line.fromOwner {
            HStack {
                Spacer(minLength: 60)
                Text(line.text)
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.buttonGradient.opacity(0.85), in: .rect(cornerRadius: 18))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Label {
                            Text(line.text)
                        } icon: {
                            Image(systemName: line.isError ? "exclamationmark.triangle" : "figure.strengthtraining.traditional")
                                .foregroundStyle(line.isError ? Theme.amber : Theme.frost)
                        }
                        .font(.callout)
                        if line.isError {
                            Button { showSetup = true } label: {
                                Label("Build a plan offline", systemImage: "wifi.slash").font(.footnote.weight(.semibold))
                            }
                            .buttonStyle(.glass)
                        }
                        if !line.exerciseIds.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 8) {
                                    ForEach(line.exerciseIds, id: \.self) { id in
                                        NavigationLink(value: CoachRoute.exercise(id)) {
                                            Label(TrainingText.exerciseName(id, library: model.exercises),
                                                  systemImage: "dumbbell")
                                                .font(.footnote.weight(.semibold))
                                        }
                                        .buttonStyle(.glass)
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .glassEffect(.regular, in: .rect(cornerRadius: 18))
                    Spacer(minLength: 40)
                }
                if let proposal = line.proposal {
                    ProposalCard(proposal: proposal) { model.coachChat.accept(line.id, app: model) }
                }
            }
        }
    }

    private func send(_ text: String) {
        input = ""
        Task { await model.coachChat.send(text, app: model) }
    }
}

/// A proposed plan in the chat: its days, the checker's notes and "Use this plan".
struct ProposalCard: View {
    @Environment(AppModel.self) private var model
    var proposal: CoachProposal
    var onUse: () -> Void

    var body: some View {
        let library = model.exercises
        let draft = proposal.draft
        GlassCard {
            Label(draft.name.isEmpty ? String(localized: "Proposed plan") : draft.name, systemImage: "calendar")
                .font(.headline)
            if !draft.rationale.isEmpty {
                Text(draft.rationale).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(draft.trainingDays.sorted { $0.weekday < $1.weekday }.enumerated()), id: \.offset) { _, day in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: day.kind.symbol).foregroundStyle(Theme.mint).frame(width: 22)
                    Text(TrainingText.weekdayName(day.weekday)).font(.subheadline.weight(.semibold))
                    Text(TrainingText.title(of: day, library: library)).font(.subheadline)
                    Spacer()
                    if day.kind == .gym {
                        Text("\(day.items.count.text) exercises").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !proposal.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Worth a look", systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.amber)
                    ForEach(proposal.issues, id: \.self) { Text("• " + $0.text).font(.caption) }
                }
            }
            NavigationLink {
                PlanDraftView(draft: draft, title: draft.name)
            } label: {
                Label("Show the plan", systemImage: "list.bullet").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            if proposal.accepted {
                Label("This plan is now in use", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint)
                    .frame(maxWidth: .infinity)
            } else {
                Button(action: onUse) {
                    Text("Use this plan").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GradientButtonStyle())
            }
        }
    }
}

/// Any plan as plain values: each day's exercises, then the weekly sets.
struct PlanDraftView: View {
    @Environment(AppModel.self) private var model
    var draft: PlanDraft
    var title: String

    var body: some View {
        let library = model.exercises
        List {
            ForEach(Array(draft.trainingDays.sorted { $0.weekday < $1.weekday }.enumerated()), id: \.offset) { _, day in
                Section {
                    switch day.kind {
                    case .gym:
                        ForEach(Array(day.items.enumerated()), id: \.offset) { _, item in
                            NavigationLink(value: CoachRoute.exercise(item.exerciseId)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    LabeledContent(TrainingText.exerciseName(item.exerciseId, library: library),
                                                   value: TrainingText.prescription(sets: item.sets, repsMin: item.repsMin,
                                                                                    reps: item.reps))
                                    if !item.note.isEmpty {
                                        Text(item.note).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    case .class:
                        if let c = library.gymClass(id: day.classId) {
                            NavigationLink(value: CoachRoute.gymClass(c.id)) { ClassRow(item: c) }
                        }
                    case .cardio:
                        if let minutes = day.cardioMinutes { Text("\(minutes.text) min") }
                    case .rest:
                        EmptyView()
                    }
                } header: {
                    Text("\(TrainingText.weekdayName(day.weekday)) — \(TrainingText.title(of: day, library: library))")
                }
            }
            Section {
                VolumeCard(draft: draft).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle(Text(title.isEmpty ? String(localized: "Proposed plan") : title))
        .navigationBarTitleDisplayMode(.inline)
    }
}
