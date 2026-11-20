import SwiftUI

/// Browse the bundled exercises and class types (SPEC §19, phase 1B #4): search in Arabic or English,
/// filter by muscle group and equipment.
struct ExerciseLibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var muscle: MuscleGroup?
    @State private var equipment: Equipment?
    @State private var section: Section = .exercises

    enum Section: Hashable { case exercises, classes }

    var body: some View {
        let library = model.exercises
        List {
            Picker("Show", selection: $section) {
                Text("Exercises").tag(Section.exercises)
                Text("Classes").tag(Section.classes)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            switch section {
            case .exercises:
                filters.listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                let results = library.search(query, muscle: muscle, equipment: equipment)
                if results.isEmpty {
                    Text("No exercise matches.").foregroundStyle(.secondary)
                }
                ForEach(results) { exercise in
                    NavigationLink(value: CoachRoute.exercise(exercise.id)) {
                        ExerciseRow(exercise: exercise)
                    }
                }
            case .classes:
                ForEach(classes(library)) { item in
                    NavigationLink(value: CoachRoute.gymClass(item.id)) {
                        ClassRow(item: item)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AssistantBackground())
        .searchable(text: $query, prompt: Text(section == .exercises ? "Search exercises" : "Search classes"))
        .navigationTitle(Text("Exercise library"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func classes(_ library: ExerciseLibrary) -> [GymClass] {
        let q = SearchText.normalize(query)
        guard !q.isEmpty else { return library.classes }
        return library.classes.filter { SearchText.normalize("\($0.nameEn) \($0.nameAr)").contains(q) }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    FilterChip(title: "All muscles", selected: muscle == nil) { muscle = nil }
                    ForEach(MuscleGroup.allCases, id: \.self) { group in
                        FilterChip(title: group.title, selected: muscle == group) {
                            muscle = muscle == group ? nil : group
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    FilterChip(title: "All equipment", selected: equipment == nil) { equipment = nil }
                    ForEach(equipmentInLibrary, id: \.self) { item in
                        FilterChip(title: item.title, selected: equipment == item) {
                            equipment = equipment == item ? nil : item
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var equipmentInLibrary: [Equipment] {
        let used = Set(model.exercises.exercises.map(\.equipment))
        return Equipment.allCases.filter(used.contains)
    }
}

/// Where the coach screens navigate.
enum CoachRoute: Hashable {
    case library
    case exercise(String)
    case gymClass(String)
    case plan
    case planDay(String)
    /// An exercise opened from a plan day, so it can be swapped in place.
    case planExercise(dayId: String, order: Int)
    case history
}

struct FilterChip: View {
    var title: LocalizedStringResource
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? AnyShapeStyle(Theme.buttonGradient) : AnyShapeStyle(.white.opacity(0.08)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ExerciseRow: View {
    var exercise: LibraryExercise

    var body: some View {
        HStack(spacing: 12) {
            ExerciseImage(name: exercise.images.first)
                .frame(width: 64, height: 44)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(exercise.name(arabic: L10n.isArabic)).font(.body)
                Text(muscleList(exercise.primaryMuscles) + " · " + String(localized: exercise.equipment.title))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ClassRow: View {
    var item: GymClass

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "figure.mixed.cardio")
                .font(.title3)
                .foregroundStyle(item.intensity.tint)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name(arabic: L10n.isArabic))
                Text(item.intensity.title).font(.caption).foregroundStyle(item.intensity.tint)
            }
        }
    }
}

/// "Chest, Shoulders" in the phone's language.
func muscleList(_ muscles: [Muscle]) -> String {
    muscles.map { String(localized: $0.title) }.formatted(.list(type: .and).locale(L10n.locale))
}

/// A bundled exercise photo.
struct ExerciseImage: View {
    var name: String?

    var body: some View {
        if let name, let url = ExerciseLibrary.imageURL(name), let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Rectangle().fill(.white.opacity(0.06))
                .overlay(Image(systemName: "dumbbell").foregroundStyle(.secondary))
        }
    }
}
