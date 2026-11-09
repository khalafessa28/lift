import SwiftUI

/// First run: the assistant asks one thing at a time — including the goal, its pace and the meal
/// pattern — then shows the daily targets with their reasons (SPEC §4, §12, §15).
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    enum Step: Int, CaseIterable {
        case welcome, name, sex, age, height, weight, activity, goal, pace, meals, allergies, targets, health
    }

    @State private var step: Step = .welcome
    @State private var name = ""
    @State private var sex: BiologicalSex = .male
    @State private var birthYear = 1995
    @State private var heightCm = 175
    @State private var weight: Double?
    @State private var activity: ActivityLevel = .light
    @State private var goal: NutritionGoal = .fatLoss
    @State private var pace = 0.5
    @State private var targetWeight: Double?
    @State private var mealsPerDay = 2
    @State private var morningHour = 10
    @State private var eveningHour = 18
    @State private var allergens: Set<Allergen> = []
    @State private var speakingSince = Date.now
    @FocusState private var focusedField: Field?

    enum Field: Hashable { case name, weight, target }

    private var weightIsValid: Bool { WeightUnit.isPlausible(kg: weight) }
    private var validTargetWeight: Double? { WeightUnit.isPlausible(kg: targetWeight) ? targetWeight : nil }

    var body: some View {
        ZStack {
            AssistantBackground()
            VStack(spacing: 16) {
                AssistantOrb(mood: step == .targets ? .happy : .calm, speakingSince: speakingSince)
                    .frame(width: 170, height: 170)
                    .padding(.top, 12)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .topLeading) {
                        if step != .welcome {
                            Button(action: back) {
                                Image(systemName: "chevron.backward").font(.body.weight(.semibold)).frame(width: 40, height: 40)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .padding(.leading, 16)
                            .accessibilityLabel(Text("Back"))
                        }
                    }

                VStack(spacing: 8) {
                    Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                    if let subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 28)
                .id(step)
                .transition(.blurReplace)

                ScrollView {
                    content
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: .infinity, alignment: .top)

                Button(action: next) {
                    Text(step == .health ? "Start" : "Continue")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(step == .weight && !weightIsValid)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .animation(.smooth(duration: 0.45), value: step)
        }
    }

    private var title: String {
        switch step {
        case .welcome: String(localized: "Hi, I'm your coach")
        case .name: String(localized: "What should I call you?")
        case .sex: String(localized: "Which formula should I use?")
        case .age: String(localized: "What year were you born?")
        case .height: String(localized: "How tall are you?")
        case .weight: String(localized: "What do you weigh today?")
        case .activity: String(localized: "How active is a normal day?")
        case .goal: String(localized: "What's your goal?")
        case .pace: goal == .fatLoss ? String(localized: "How fast do you want to lose?") : String(localized: "How fast do you want to gain?")
        case .meals: String(localized: "How many meals in a normal day?")
        case .allergies: String(localized: "Any allergies or foods to avoid?")
        case .targets: String(localized: "Your daily targets")
        case .health: String(localized: "Steps from Apple Health")
        }
    }

    private var subtitle: String? {
        switch step {
        case .welcome: String(localized: "I'll help you hit your protein, keep fat in check and see where you're heading. A few questions first.")
        case .sex: String(localized: "Resting burn is estimated differently for men and women.")
        case .weight: String(localized: "Weigh in the morning, before eating, for comparable numbers.")
        case .activity: String(localized: "Not counting the gym — that comes later.")
        case .goal: String(localized: "Calories follow the goal: a deficit to lose, a surplus to gain, maintenance to hold.")
        case .pace: String(localized: "Every kilo is about 7,700 kcal, so the pace sets the daily deficit. Slower keeps more muscle.")
        case .meals: String(localized: "Suggestions and the day's budget are split across your meals.")
        case .allergies: String(localized: "I'll never suggest foods with these. You can change it later in Settings.")
        case .targets: String(localized: "You can change them any time in Settings. Once you weigh in regularly, I'll calibrate them to your real results.")
        case .health: String(localized: "Your iPhone already counts your steps. Lift reads them from Health — nothing leaves your device.")
        default: nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            DisclaimerText()
        case .name:
            TextField("Your name", text: $name)
                .focused($focusedField, equals: .name)
                .font(.title2)
                .multilineTextAlignment(.center)
                .textContentType(.givenName)
                .padding(18)
                .glassEffect(.regular, in: .rect(cornerRadius: 26))
        case .sex:
            Picker("Sex", selection: $sex) {
                ForEach(BiologicalSex.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        case .age:
            Picker("Birth year", selection: $birthYear) {
                ForEach((1940...2012).reversed(), id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.wheel)
        case .height:
            Picker("Height", selection: $heightCm) {
                ForEach(130...220, id: \.self) { Text("\($0.text) cm").tag($0) }
            }
            .pickerStyle(.wheel)
        case .weight:
            HStack {
                TextField("0", value: $weight, format: .number.locale(L10n.locale))
                    .focused($focusedField, equals: .weight)
                    .keyboardType(.decimalPad)
                    .font(.system(size: 44, weight: .semibold).monospacedDigit())
                    .multilineTextAlignment(.center)
                Text("kg").font(.title2).foregroundStyle(.secondary)
            }
            .padding(18)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            if weight != nil, !weightIsValid {
                Text("Enter a weight between 30 and 300 kg.").font(.footnote).foregroundStyle(Theme.amber)
                    .padding(.top, 8)
            }
        case .activity:
            VStack(spacing: 10) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    ChoiceButton(title: level.title, detail: level.detail, selected: activity == level) { activity = level }
                }
            }
        case .goal:
            VStack(spacing: 10) {
                ForEach(NutritionGoal.allCases, id: \.self) { option in
                    ChoiceButton(title: option.title, detail: option.detail, symbol: option.symbol,
                                 selected: goal == option) {
                        goal = option
                        if !option.paceOptions.contains(pace) { pace = option.paceOptions.first ?? 0.5 }
                    }
                }
            }
        case .pace:
            VStack(spacing: 10) {
                ForEach(goal.paceOptions, id: \.self) { option in
                    ChoiceButton(title: "\(PaceText.option(option))", selected: pace == option) { pace = option }
                }
                HStack {
                    Text("Target weight (optional)")
                    Spacer()
                    TextField("—", value: $targetWeight, format: .number.locale(L10n.locale))
                        .focused($focusedField, equals: .target)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80)
                    Text("kg").foregroundStyle(.secondary)
                }
                .padding(16)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
        case .meals:
            VStack(spacing: 10) {
                ChoiceButton(title: "Two meals: morning and maghrib", selected: mealsPerDay == 2) { mealsPerDay = 2 }
                ChoiceButton(title: "Three meals: breakfast, lunch and dinner", selected: mealsPerDay == 3) { mealsPerDay = 3 }
                if mealsPerDay == 2 {
                    VStack(spacing: 6) {
                        HourPicker(title: "Morning meal", hour: $morningHour, range: 5...13)
                        HourPicker(title: "Maghrib meal", hour: $eveningHour, range: 15...22)
                    }
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                }
            }
        case .allergies:
            AllergenChips(selection: $allergens)
        case .targets:
            targetsPreview
        case .health:
            Button {
                Task { await model.connectHealth() }
            } label: {
                Label("Connect Apple Health", systemImage: "heart.text.square")
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glass)
        }
    }

    private var targetsPreview: some View {
        let kg = weight ?? 70
        let body = BodyProfile(sex: sex, ageYears: UserProfile.age(birthYear: birthYear, on: .now),
                               heightCm: Double(heightCm), weightKg: kg, activity: activity, goal: goal)
        let t = EnergyEngine.targets(for: body, settings: TargetSettings(weeklyRateKg: pace))
        let eta = GoalPlan.targetDate(currentKg: kg, targetKg: validTargetWeight, weeklyChangeKg: t.weeklyChangeKg, from: .now)
        return VStack(spacing: 12) {
            GlassCard {
                row("Calories", String(localized: "\(t.macros.kcal.whole) kcal"), goalReason(t))
                row("Protein", String(localized: "\(t.macros.protein.whole) g"), t.proteinReasons.first.map(ReasonText.target))
                row("Fat", String(localized: "\(t.macros.fat.whole) g"), t.fatReasons.first.map(ReasonText.target))
                row("Carbs", String(localized: "\(t.macros.carbs.whole) g"), t.carbsReasons.first.map(ReasonText.target))
            }
            if goal != .maintain {
                GlassCard {
                    Text("Weekly plan: \(t.weeklyChangeKg.signed(2)) kg — \(abs(t.plannedDailyDeficit * 7).whole) kcal a week")
                        .font(.callout)
                    if let eta {
                        Text("Target weight around \(eta.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale)))")
                            .font(.callout).foregroundStyle(Theme.frost)
                    }
                }
            }
        }
    }

    /// The most telling calorie reason: pace, cap or floor.
    private func goalReason(_ t: NutritionTargets) -> String? {
        let pick = t.kcalReasons.last { reason in
            switch reason {
            case .bmr, .tdee: false
            default: true
            }
        }
        return pick.map(ReasonText.target)
    }

    private func row(_ title: LocalizedStringResource, _ value: String, _ reason: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(value).font(.headline.monospacedDigit()).foregroundStyle(Theme.mint)
            }
            if let reason { Text(reason).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func next() {
        // Guard here too: a quick second tap can arrive before the button re-renders as disabled.
        if step == .weight, !weightIsValid { return }
        focusedField = nil
        speakingSince = .now
        guard var following = Step(rawValue: step.rawValue + 1) else {
            finish()
            return
        }
        if following == .pace, !goal.usesPace { following = .meals }
        step = following
    }

    private func back() {
        focusedField = nil
        speakingSince = .now
        guard var previous = Step(rawValue: step.rawValue - 1) else { return }
        if previous == .pace, !goal.usesPace { previous = .goal }
        step = previous
    }

    private func finish() {
        let profile = model.profile
        profile.name = name.trimmingCharacters(in: .whitespaces)
        profile.sex = sex
        profile.birthYear = birthYear
        profile.heightCm = Double(heightCm)
        profile.activity = activity
        profile.goal = goal
        profile.weeklyRateKg = pace
        profile.targetWeightKg = validTargetWeight
        profile.goalStartDate = .now
        profile.mealsPerDay = mealsPerDay
        profile.morningMealHour = morningHour
        profile.eveningMealHour = eveningHour
        profile.reminderHour = max(12, eveningHour - 1)
        var prefs = profile.preferences
        prefs.allergens = allergens
        profile.preferences = prefs
        if let weight, weightIsValid, model.repository.latestWeight() == nil {
            model.repository.logWeight(kg: weight)
        }
        profile.onboardingDone = true
        model.didChange()
    }
}

/// A selectable glass option with an optional detail line.
struct ChoiceButton: View {
    var title: LocalizedStringResource
    var detail: LocalizedStringResource?
    var symbol: String?
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Theme.frost).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.mint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .overlay {
            if selected { RoundedRectangle(cornerRadius: 22).stroke(Theme.aqua, lineWidth: 1.5) }
        }
    }
}

/// "Morning meal  10:00" with a menu of hours.
struct HourPicker: View {
    var title: LocalizedStringResource
    @Binding var hour: Int
    var range: ClosedRange<Int>

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker(selection: $hour) {
                ForEach(Array(range), id: \.self) { h in
                    Text(Self.label(h)).tag(h)
                }
            } label: {
                Text(title)
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }

    static func label(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour().minute().locale(L10n.locale))
    }
}
