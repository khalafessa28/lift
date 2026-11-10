import SwiftUI

/// Dual-mode input: type a request, or tap the mic and talk (live waves while listening);
/// with `onCamera`, a camera button too (SPEC §18.1).
struct AssistantInputBar: View {
    @Environment(AppModel.self) private var model
    @Binding var text: String
    var voice: VoiceInput
    var placeholder: LocalizedStringKey = "Log a meal or ask…"
    var onSubmit: (String) -> Void
    var onCamera: (() -> Void)?
    var onMic: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            if let onCamera, !voice.isActive {
                Button(action: onCamera) {
                    Image(systemName: "camera").font(.title3.weight(.medium)).frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Camera"))
            }
            Group {
                if voice.isActive {
                    HStack(spacing: 10) {
                        Waveform(voice: voice)
                            .frame(width: 54, height: 22)
                        Text(voice.transcript.isEmpty ? String(localized: "Listening in \(voice.language.nativeName)…")
                                                       : voice.transcript)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .foregroundStyle(voice.transcript.isEmpty ? .secondary : .primary)
                        Spacer(minLength: 0)
                    }
                } else {
                    TextField(placeholder, text: $text)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit(send)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 52)
            .glassEffect(.regular.tint(Theme.glow.opacity(0.25)), in: .capsule)

            Button {
                if text.trimmingCharacters(in: .whitespaces).isEmpty || voice.isActive { onMic() } else { send() }
            } label: {
                ZStack {
                    if voice.isActive { MicRing(voice: voice) }
                    Circle().fill(Theme.buttonGradient).frame(width: 52, height: 52)
                    Image(systemName: buttonSymbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 66, height: 66)
            }
            .buttonStyle(.plain)
            .contextMenu { languageMenu }
            .accessibilityLabel(Text(voice.isActive ? "Stop listening" : (text.isEmpty ? "Talk to the assistant" : "Send")))
            .accessibilityHint(Text("Hold to choose the voice language."))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .animation(.smooth(duration: 0.3), value: voice.isActive)
    }

    /// Hold the mic: choose the language to listen for (saved, used by every voice input).
    @ViewBuilder
    private var languageMenu: some View {
        let current = model.profile.speechLanguage.resolved
        Section("Voice language") {
            ForEach([SpeechLanguage.arabic, .english]) { language in
                Button {
                    model.profile.speechLanguage = language
                    model.didChange()
                } label: {
                    if language == current {
                        Label(language.nativeName, systemImage: "checkmark")
                    } else {
                        Text(language.nativeName)
                    }
                }
            }
        }
    }

    private var buttonSymbol: String {
        if voice.isActive { return "stop.fill" }
        return text.trimmingCharacters(in: .whitespaces).isEmpty ? "waveform" : "arrow.up"
    }

    private func send() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        text = ""
        focused = false
        onSubmit(trimmed)
    }
}

/// The ring around the mic that swells with your voice. Its own view, so only it redraws as the level moves.
private struct MicRing: View {
    var voice: VoiceInput

    var body: some View {
        Circle().stroke(Theme.magenta.opacity(0.35), lineWidth: 2)
            .frame(width: 66, height: 66)
            .scaleEffect(1 + voice.level * 0.25)
    }
}

/// Live audio bars. They read the level inside their own frame timeline, so the glass field around them
/// isn't asked to update several times a frame.
struct Waveform: View {
    var voice: VoiceInput
    var bars = 9

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let level = voice.level
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<bars, id: \.self) { i in
                    let wave = 0.5 + 0.5 * sin(t * 9 + Double(i) * 0.9)
                    let height = 0.18 + (0.25 + level) * wave * (1 - abs(Double(i) - Double(bars) / 2) / Double(bars))
                    Capsule()
                        .fill(Theme.buttonGradient)
                        .frame(width: 3)
                        .frame(maxHeight: .infinity)
                        .scaleEffect(y: min(1, height * 1.6), anchor: .center)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
