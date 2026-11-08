import SwiftUI

/// First run: the assistant asks one thing at a time, then shows the daily targets with their reasons.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    enum Step: Int, CaseIterable {
        case welcome, name, sex, age, height, weight, activity, targets, health
    }

    @State private var step: Step = .welcome
    @State private var name = ""
    @State private var sex: BiologicalSex = .male
    @State private var birthYear = 1995
    @State private var heightCm = 175
    @State private var weight: Double?
    @State private var activity: ActivityLevel = .light
    @State private var speakingSince = Date.now

    var body: some View {
        ZStack {
            AssistantBackground()
            VStack(spacing: 20) {
                AssistantOrb(mood: step == .targets ? .happy : .calm, speakingSince: speakingSince)
                    .frame(width: 200, height: 200)
                    .padding(.top, 24)

                VStack(spacing: 8) {
                    Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                    if let subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 28)
                .id(step)
                .transition(.blurReplace)

                content
                    .padding(.horizontal, 20)
                    .frame(maxHeight: .infinity, alignment: .top)

                Button(action: next) {
                    Text(step == .health ? "Start" : "Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(step == .weight && (weight ?? 0) <= 0)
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
        case .targets: String(localized: "Built for recomposition: lose fat and build muscle. You can change them any time in Settings.")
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
                    .keyboardType(.decimalPad)
                    .font(.system(size: 44, weight: .semibold).monospacedDigit())
                    .multilineTextAlignment(.center)
                Text("kg").font(.title2).foregroundStyle(.secondary)
            }
            .padding(18)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
        case .activity:
            VStack(spacing: 10) {
                ForEach(ActivityLevel.allCases, id: \.self) { level in
                    Button { activity = level } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.title).font(.headline)
                            Text(level.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    .tint(activity == level ? Theme.aqua : nil)
                    .overlay {
                        if activity == level {
                            RoundedRectangle(cornerRadius: 22).stroke(Theme.aqua, lineWidth: 1.5)
                        }
                    }
                }
            }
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
        let body = BodyProfile(sex: sex, ageYears: max(0, Calendar.current.component(.year, from: .now) - birthYear),
                               heightCm: Double(heightCm), weightKg: weight ?? 70, activity: activity,
                               goal: .recomposition)
        let t = EnergyEngine.targets(for: body)
        return GlassCard {
            row("Calories", String(localized: "\(t.macros.kcal.whole) kcal"), t.kcalReasons.last.map(ReasonText.target))
            row("Protein", String(localized: "\(t.macros.protein.whole) g"), t.proteinReasons.first.map(ReasonText.target))
            row("Fat", String(localized: "\(t.macros.fat.whole) g"), t.fatReasons.first.map(ReasonText.target))
            row("Carbs", String(localized: "\(t.macros.carbs.whole) g"), t.carbsReasons.first.map(ReasonText.target))
        }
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
        speakingSince = .now
        if let following = Step(rawValue: step.rawValue + 1) {
            step = following
        } else {
            finish()
        }
    }

    private func finish() {
        let profile = model.profile
        profile.name = name.trimmingCharacters(in: .whitespaces)
        profile.sex = sex
        profile.birthYear = birthYear
        profile.heightCm = Double(heightCm)
        profile.activity = activity
        profile.goal = .recomposition
        if let weight, weight > 0, model.repository.latestWeight() == nil {
            model.repository.logWeight(kg: weight)
        }
        profile.onboardingDone = true
        model.didChange()
    }
}
