import SwiftUI

/// Allergies, hidden foods and favourites (SPEC §16).
struct FoodPreferencesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let prefs = model.profile.preferences
        Form {
            Section {
                ForEach(Allergen.allCases, id: \.self) { allergen in
                    Toggle(isOn: Binding(get: { prefs.allergens.contains(allergen) },
                                         set: { model.setAllergen(allergen, $0) })) {
                        Text(allergen.title)
                    }
                }
            } header: {
                Text("Allergies and foods to avoid")
            } footer: {
                Text("Foods with these are never suggested and show a warning when logged. Tags are a guide only — always check the label.")
            }

            Section("Favorites") {
                if prefs.favorites.isEmpty {
                    Text("Tap the heart on a food to keep it at the top of logging.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(prefs.favorites.sorted(), id: \.self) { ref in
                    Text(name(ref))
                        .swipeActions { Button("Remove", role: .destructive) { model.toggleFavorite(ref) } }
                }
            }

            Section {
                if prefs.disliked.isEmpty {
                    Text("Nothing hidden. Long-press a suggestion to stop seeing it.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(prefs.disliked.sorted(), id: \.self) { ref in
                    HStack {
                        Text(name(ref))
                        Spacer()
                        Button("Show again") { model.setDisliked(ref, false) }.font(.callout)
                    }
                }
            } header: {
                Text("Hidden from suggestions")
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(Text("Food preferences"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func name(_ ref: String) -> String {
        if let f = model.library.food(ref: ref) { return L10n.name(en: f.nameEn, ar: f.nameAr) }
        if let f = model.repository.customFood(ref: ref) { return L10n.name(en: f.nameEn, ar: f.nameAr) }
        if let m = model.repository.meals().first(where: { $0.ref == ref }) { return m.name }
        return ref
    }
}

/// Allergen chips for onboarding.
struct AllergenChips: View {
    @Binding var selection: Set<Allergen>

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Allergen.allCases, id: \.self) { allergen in
                let on = selection.contains(allergen)
                Button {
                    if on { selection.remove(allergen) } else { selection.insert(allergen) }
                } label: {
                    Label { Text(allergen.title) } icon: { Image(systemName: on ? "checkmark.circle.fill" : "circle") }
                        .font(.subheadline)
                }
                .buttonStyle(.glass)
                .overlay { if on { Capsule().stroke(Theme.aqua, lineWidth: 1.5) } }
            }
        }
    }
}
