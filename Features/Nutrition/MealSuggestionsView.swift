import SwiftUI

/// Meal suggestions and compensation advice, on their own screen so the home stays clean (SPEC §11, §14).
/// The header shows what's left of all four values alike — no single macro is singled out.
struct MealSuggestionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var loggedNote: String?
    @State private var showAll = false

    var body: some View {
        let snapshot = model.snapshot
        NavigationStack {
            ZStack {
                AssistantBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        leftToday(snapshot).padding(.horizontal, 16).padding(.top, 8)

                        if let plan = snapshot.compensation, !plan.actions.isEmpty {
                            CompensationCard(plan: plan).padding(.horizontal, 16)
                        }

                        if snapshot.suggestions.isEmpty {
                            Text("Nothing to add right now — today is covered.")
                                .font(.callout).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Suggested for the rest of today").font(.headline)
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                                          spacing: 12) {
                                    ForEach(snapshot.suggestions.prefix(6)) { item in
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

                            // On-device ideas only where Apple Intelligence is available (phase 2 #12);
                            // the rule-based tiles above stay the default and the fallback.
                            if OnDeviceMealIdeas.isAvailable {
                                OnDeviceMealIdeaCard { log($0) }.padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                    .animation(.smooth, value: snapshot.suggestions.map(\.id))
                }
            }
            .navigationTitle(Text("Meal suggestions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("See all") { showAll = true } }
            }
            .overlay(alignment: .top) {
                if let loggedNote {
                    Text(loggedNote)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .glassEffect(.regular.tint(Theme.mint.opacity(0.35)), in: .capsule)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showAll) { LogMealView() }
        }
    }

    @ViewBuilder
    private func leftToday(_ snapshot: CoachSnapshot) -> some View {
        GlassCard {
            Text("Left today").font(.headline)
            if let status = snapshot.status {
                let r = status.remaining
                HStack(spacing: 8) {
                    value(r.kcal, title: "kcal", color: Theme.calories)
                    value(r.protein, title: "Protein", color: Theme.protein)
                    value(r.carbs, title: "Carbs", color: Theme.carbs)
                    value(r.fat, title: "Fat", color: Theme.fat)
                }
            } else {
                Text("A weigh-in lets me work out your daily needs.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func value(_ amount: Double, title: LocalizedStringResource, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(max(0, amount).whole).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func log(_ item: SuggestionItem) {
        model.log(item)
        let note = String(localized: "Logged: \(L10n.name(en: item.titleEn, ar: item.titleAr))")
        withAnimation(.smooth) { loggedNote = note }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.smooth) { if loggedNote == note { loggedNote = nil } }
        }
    }
}

/// The coach's compensation advice for a day over target (SPEC §11).
struct CompensationCard: View {
    var plan: CompensationPlan

    var body: some View {
        GlassCard {
            Label("Coach", systemImage: "sparkles").font(.headline).foregroundStyle(Theme.frost)
            ForEach(plan.actions.indices, id: \.self) { i in
                Text(ReasonText.action(plan.actions[i])).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(plan.notes.indices, id: \.self) { i in
                Text(ReasonText.note(plan.notes[i])).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
