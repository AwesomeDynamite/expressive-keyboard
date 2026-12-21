//
//  PhrasePlayground.swift
//  AAC-Keyboard
//
//  Phrase Playground (beta), an On-Device AI feature that works like Image Playground,
//  but for phrases. Tap Generate Ideas and phrase cards fade in one by one, each with a
//  picture. Pick as many as you like (they collect in a tray at the top, where any can be
//  let go). Each new topic starts fresh, like a new chat; scroll to the end for more ideas
//  on the same topic. Add saves the picked phrases, which can be edited later.
//
//  Shown only on devices where Apple Intelligence can be used, and only when the feature
//  is on in Settings. Runs on the device.
//

import SwiftUI

struct PhrasePlaygroundView: View {
    /// A topic to start with, like the word being added.
    var initialPrompt = ""

    @Environment(WordBankStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var ideas: [IntelligenceFeatures.PhraseIdea] = []
    /// Phrases the person picked, in the order they picked them.
    @State private var kept: [IntelligenceFeatures.PhraseIdea] = []
    @State private var prompt = ""
    /// The topic the shown ideas are about, used again when scrolling for more.
    @State private var subject = ""
    /// Ideas that have arrived and are shown (the rest fade in one by one).
    @State private var revealedCount = 0
    @State private var isGenerating = false
    /// Changes with every new topic, so the list scrolls back to the top.
    @State private var round = 0
    /// Counts new topics (each one scrolls back to the top).
    @State private var topicCount = 0
    @State private var didFindNothing = false
    @State private var isConfirmingDiscard = false
    @FocusState private var isPromptFocused: Bool
    /// The iPhone Duo's fold when it's partially folded like a book (a vertical division),
    /// so the cards can sit on either side of it instead of across it.
    @State private var verticalFold: CGRect?

    /// How many ideas each round makes.
    private static let batchSize = 8

    /// Whether Phrase Playground can show on this device.
    static func isAvailable(in store: WordBankStore) -> Bool {
        store.settings.usePhrasePlayground && PredictionRanker.isSupported
    }

    private var hasWork: Bool { !kept.isEmpty || !ideas.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Color.clear.frame(height: 0).id("top")
                        if !kept.isEmpty {
                            keptTray
                                .modifier(BesideFold(fold: verticalFold))
                        }
                        if ideas.isEmpty && !isGenerating {
                            welcome
                                .modifier(BesideFold(fold: verticalFold))
                        } else {
                            ideaGrid
                        }
                    }
                    .padding()
                    .frame(maxWidth: 700)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                // A new topic starts at the top, like a new chat.
                .onChange(of: topicCount) {
                    withAnimation(.easeOut(duration: 0.3)) { scroller.scrollTo("top", anchor: .top) }
                }
            }
            .onGeometryChange(for: CGRect?.self) { proxy in
                proxy.verticalDivisionFrame
            } action: { fold in
                verticalFold = fold
            }
            .background(Color(.systemGroupedBackground))
            // While ideas are being made, the screen's edge glows like Siri.
            .overlay {
                if isGenerating {
                    IntelligenceEdgeGlow()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: isGenerating)
            .safeAreaInset(edge: .bottom) { promptBar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(hasWork)
        .onAppear {
            if prompt.isEmpty { prompt = initialPrompt }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") {
                if hasWork {
                    isConfirmingDiscard = true
                } else {
                    dismiss()
                }
            }
            // Attached to the button so the question grows out of it.
            .confirmationDialog(
                "Discard everything?",
                isPresented: $isConfirmingDiscard,
                titleVisibility: .visible
            ) {
                Button("Discard All", role: .destructive) { dismiss() }
            } message: {
                Text("The ideas and the phrases you picked won't be saved.")
            }
            .accessibilityIdentifier("phrasePlaygroundClose")
        }
        ToolbarItem(placement: .principal) {
            AppleIntelligenceText("Phrase Playground")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(kept.isEmpty ? "Add" : "Add \(kept.count)") { addKept() }
                .disabled(kept.isEmpty)
                .accessibilityIdentifier("phrasePlaygroundAdd")
        }
    }

    // MARK: - Sections

    /// The first screen: what Phrase Playground does and the Generate Ideas button.
    private var welcome: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles")
                .font(.system(size: 56))
                .foregroundStyle(
                    LinearGradient(colors: AppleIntelligenceText.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
                .accessibilityHidden(true)
            Text("Make phrases with On-Device AI")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("Get ideas for everyday talk, or type a topic below, like “ordering food” or “video games”. Pick as many as you like.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                startNewTopic()
            } label: {
                Label("Generate Ideas", systemImage: "sparkles")
                    .font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .adaptiveGlassButtonStyle(prominent: true)
            .controlSize(.large)
            .accessibilityIdentifier("phrasePlaygroundGenerate")
            if didFindNothing {
                Text("No ideas this time. Try again, or try a different topic.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    /// The phrases picked so far. Each can be let go with its x. (The Add button shows how many.)
    private var keptTray: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(kept) { idea in
                        HStack(spacing: 6) {
                            Text(idea.emoji)
                                .accessibilityHidden(true)
                            Text(idea.text)
                                .lineLimit(1)
                            Button("Remove", systemImage: "xmark.circle.fill") {
                                withAnimation(.snappy) { kept.removeAll { $0.id == idea.id } }
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Remove \(idea.text)")
                        }
                        .font(.subheadline)
                        .padding(.leading, 12)
                        .padding(.trailing, 6)
                        .padding(.vertical, 8)
                        .adaptiveGlass(.regular, in: .capsule)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// Adaptive columns, or with the iPhone Duo folded like a book, two columns with the
    /// fold between them (the content is centered, so its middle is at the fold).
    private var gridColumns: [GridItem] {
        if let fold = verticalFold {
            return [GridItem(.flexible(), spacing: fold.width + 24), GridItem(.flexible())]
        }
        return [GridItem(.adaptive(minimum: 150), spacing: 12)]
    }

    private var ideaGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !subject.isEmpty {
                Text("Ideas for “\(subject)”")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(BesideFold(fold: verticalFold))
            }
            LazyVGrid(columns: gridColumns, spacing: 12) {
                // Cards appear in place one at a time: a gentle fade, without moving around.
                ForEach(ideas.prefix(revealedCount)) { idea in
                    ideaCard(idea)
                        .transition(.opacity)
                }
            }
            if isGenerating {
                // One glowing panel while ideas are on the way, instead of many moving bubbles.
                IntelligenceGeneratingPanel(cornerRadius: 20)
                    .frame(height: ideas.isEmpty ? 200 : 100)
                    .transition(.opacity)
            } else if !ideas.isEmpty, revealedCount == ideas.count, !didFindNothing {
                // Scrolling to the end makes more ideas on the same topic.
                // (Not after a round that found nothing, so it can't keep trying forever.)
                Color.clear
                    .frame(height: 1)
                    .onAppear { generate(subject: subject) }
            }
        }
    }

    /// A white card with the idea's picture and words. Tapping keeps it (or lets it go).
    private func ideaCard(_ idea: IntelligenceFeatures.PhraseIdea) -> some View {
        let isKept = kept.contains { $0.id == idea.id }
        return Button {
            withAnimation(.snappy) {
                if isKept {
                    kept.removeAll { $0.id == idea.id }
                } else {
                    kept.append(idea)
                }
            }
        } label: {
            VStack(spacing: 10) {
                Text(idea.emoji)
                    .font(.system(size: 40))
                    .accessibilityHidden(true)
                Text(idea.text)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 140)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
            .overlay(alignment: .topTrailing) {
                Image(systemName: isKept ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(isKept ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .padding(8)
                    .accessibilityHidden(true)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(.tint, lineWidth: isKept ? 3 : 0)
            }
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(idea.text)
        .accessibilityValue(isKept ? "Keeping" : "")
        .accessibilityHint(isKept ? "Lets this phrase go" : "Keeps this phrase")
        .accessibilityAddTraits(isKept ? .isSelected : [])
    }

    /// A field at the bottom to start a new topic, with a reminder to check the ideas.
    private var promptBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                TextField("Describe a topic, like “at the park”", text: $prompt)
                    .textFieldStyle(.plain)
                    .focused($isPromptFocused)
                    .submitLabel(.go)
                    .onSubmit { startNewTopic() }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .adaptiveGlass(.regular.interactive(), in: .capsule)
                    .accessibilityIdentifier("phrasePlaygroundPrompt")
                Button("Generate", systemImage: "arrow.up") {
                    isPromptFocused = false
                    startNewTopic()
                }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 44, height: 44)
                .adaptiveGlass(.regular.tint(.accentColor).interactive(), in: .circle)
                .foregroundStyle(.white)
                .disabled(isGenerating)
            }
            Text("On-Device AI can make mistakes, so check phrases before you add them. Some features are in beta.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: 700)
        .modifier(BesideFold(fold: verticalFold))
        .frame(maxWidth: .infinity)
    }

    // MARK: - Making ideas

    private var currentPrompt: String {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Starts over with the typed topic, like a new chat: the earlier ideas go away (phrases
    /// already picked stay in the tray), and the field clears for the next topic.
    private func startNewTopic() {
        guard !isGenerating else { return }
        let topic = currentPrompt
        ideas = []
        revealedCount = 0
        prompt = ""
        topicCount += 1
        generate(subject: topic)
    }

    /// Makes a round of ideas about `subject` and adds them at the end. One glowing panel
    /// shows while they're made, then the cards fade in one by one.
    private func generate(subject: String) {
        guard !isGenerating else { return }
        isGenerating = true
        didFindNothing = false
        self.subject = subject
        round += 1
        let thisRound = round
        Task {
            let avoid = store.bank.phrases.map(\.text) + ideas.map(\.text)
            let newIdeas = await IntelligenceFeatures.phraseIdeas(about: subject, avoiding: avoid, count: Self.batchSize)
            guard thisRound == round else { return }
            ideas += newIdeas
            withAnimation(.easeOut(duration: 0.25)) { isGenerating = false }
            // A steady reveal: each card fades in about a quarter second after the last.
            while revealedCount < ideas.count, thisRound == round {
                withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.45)) { revealedCount += 1 }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 220))
            }
            didFindNothing = newIdeas.isEmpty
        }
    }

    /// Saves the kept phrases. They can be edited later like any other phrase.
    private func addKept() {
        for idea in kept where !store.containsPhrase(idea.text) {
            store.addPhrase(AACWord(text: idea.text, symbol: idea.emoji, kind: .social))
        }
        dismiss()
    }
}

/// Keeps a view on the leading side of the iPhone Duo's fold when it's folded like a book,
/// so text and controls don't run across it.
private struct BesideFold: ViewModifier {
    let fold: CGRect?

    func body(content: Content) -> some View {
        if let fold {
            content
                .frame(maxWidth: max(fold.minX - 16, 0), alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

/// The screen's edges glowing in the On-Device AI colors, like Siri, while ideas are being
/// made. Still with Reduce Motion. Drawn at 30 frames a second and flattened into one layer
/// so the blur stays cheap.
struct IntelligenceEdgeGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let turns = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate / 2.5
            let gradient = AngularGradient(
                colors: AppleIntelligenceText.colors + [AppleIntelligenceText.colors[0]],
                center: .center,
                angle: .degrees(turns.truncatingRemainder(dividingBy: 1) * 360)
            )
            let shape = RoundedRectangle(cornerRadius: 48, style: .continuous)
            ZStack {
                shape.strokeBorder(gradient, lineWidth: 18).blur(radius: 12)
                shape.strokeBorder(gradient, lineWidth: 4).blur(radius: 2)
            }
            .drawingGroup()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    PhrasePlaygroundView()
        .environment(WordBankStore())
}

/// The New Phrase (+) button. With Phrase Playground available it opens a little menu:
/// the usual phrase creator, or Phrase Playground. Otherwise it opens the creator directly.
struct NewPhraseButton: View {
    var onCreate: () -> Void
    var onPlayground: () -> Void
    /// The empty Phrases screen shows it as a big prominent button.
    var isProminent = false

    @Environment(WordBankStore.self) private var store

    var body: some View {
        if PhrasePlaygroundView.isAvailable(in: store) {
            Menu {
                Button("Create a Phrase", systemImage: "text.bubble", action: onCreate)
                Button(action: onPlayground) {
                    Label {
                        Text("Phrase Playground")
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                }
            } label: {
                Label("New Phrase", systemImage: "plus")
            }
            .menuOrder(.fixed)
            .modifier(ProminentIf(isProminent: isProminent))
            .accessibilityIdentifier("newPhraseMenu")
        } else {
            Button("New Phrase", systemImage: "plus", action: onCreate)
                .modifier(ProminentIf(isProminent: isProminent))
        }
    }
}

private struct ProminentIf: ViewModifier {
    let isProminent: Bool

    func body(content: Content) -> some View {
        if isProminent {
            content.adaptiveGlassButtonStyle(prominent: true)
        } else {
            content
        }
    }
}
