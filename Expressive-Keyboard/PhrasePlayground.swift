//
//  PhrasePlayground.swift
//  Expressive-Keyboard
//
//  Phrase Playground, an On-Device AI feature that works like Image Playground,
//  but for phrases. Tap Generate Ideas and Liquid Glass phrase cards fade in one by one,
//  each with a picture. Tap as many as you like to pick them (a checkmark shows; the Add
//  button counts them). Each new topic starts fresh, like a new chat; More Ideas adds more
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
    /// Icon and emoji sizes that grow with the person's text size (Dynamic Type).
    @ScaledMetric(relativeTo: .largeTitle) private var headerSymbolSize: CGFloat = 56
    @ScaledMetric(relativeTo: .largeTitle) private var ideaEmojiSize: CGFloat = 40

    @State private var ideas: [IntelligenceFeatures.PhraseIdea] = []
    /// Phrases the person picked, in the order they picked them.
    @State private var kept: [IntelligenceFeatures.PhraseIdea] = []
    @State private var prompt = ""
    /// The topic the shown ideas are about, used again when scrolling for more.
    @State private var subject = ""
    /// Ideas that have arrived and are shown (the rest fade in one by one).
    @State private var revealedCount = 0
    /// Placeholder cards waiting after the shown ideas, each fading into an idea as it's ready.
    @State private var placeholderCount = 0
    @State private var isGenerating = false
    /// Changes with every new topic, so the list scrolls back to the top.
    @State private var round = 0
    /// How many batches this topic has had, so each More Ideas round tries a new angle.
    @State private var topicBatch = 0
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
                        if ideas.isEmpty && !isGenerating && placeholderCount == 0 {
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
            // While ideas are being made, soft On-Device AI colors drift behind the whole page.
            .background {
                ZStack {
                    Color(.systemGroupedBackground)
                    // Fades in and slowly fades back out, instead of appearing and vanishing.
                    IntelligenceBackgroundGlow(isActive: isGenerating)
                }
                .ignoresSafeArea()
            }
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
                .font(.system(size: headerSymbolSize))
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
                ForEach(ideas.prefix(revealedCount)) { idea in
                    ideaCard(idea)
                        .transition(.opacity)
                }
                // Each idea has its own placeholder card, which slowly fades into the idea in
                // the same place. (Placeholders are named by position so the rest stay put.)
                ForEach(revealedCount..<(revealedCount + placeholderCount), id: \.self) { position in
                    PhrasePlaceholderCard()
                        .id("placeholder-\(position)")
                        .transition(.opacity)
                }
            }
            // More ideas only when asked, so scrolling never keeps generating on its own.
            if !isGenerating, placeholderCount == 0, !ideas.isEmpty, !didFindNothing {
                Button {
                    generate(subject: subject)
                } label: {
                    // Shimmers the whole time, at a noticeable pace, so it's easy to spot.
                    HStack(spacing: 6) {
                        AppleIntelligenceText(text: Text(Image(systemName: "sparkles")), cycle: 2.2)
                        AppleIntelligenceText("More Ideas", cycle: 2.2)
                    }
                    .font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                .adaptiveGlassButtonStyle(prominent: false)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .accessibilityIdentifier("phrasePlaygroundMore")
            } else if didFindNothing, !ideas.isEmpty {
                Text("No more ideas for this topic. Try a different one below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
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
                    .font(.system(size: ideaEmojiSize))
                    .accessibilityHidden(true)
                Text(idea.text)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 140)
            .adaptiveGlass(.regular.interactive(), in: .rect(cornerRadius: 20))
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
            Text("On-Device AI can generate unexpected results, check phrases before you add them.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                // A background keeps it readable over the ideas scrolling underneath.
                .adaptiveGlass(.regular, in: .rect(cornerRadius: 12))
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

    /// Starts over with the typed topic, like a new chat: the earlier ideas go away, but the
    /// phrases already picked stay on screen at the top, still picked. The field clears for
    /// the next topic.
    private func startNewTopic() {
        guard !isGenerating else { return }
        let topic = currentPrompt
        ideas = kept
        revealedCount = kept.count
        topicBatch = 0
        placeholderCount = 0
        prompt = ""
        topicCount += 1
        generate(subject: topic)
    }

    /// Makes a round of ideas about `subject` and adds them at the end. A placeholder card
    /// waits for each one, then the ideas slowly fade in, one at a time.
    private func generate(subject: String) {
        guard !isGenerating else { return }
        isGenerating = true
        didFindNothing = false
        self.subject = subject
        round += 1
        let thisRound = round
        withAnimation(.easeInOut(duration: 0.4)) { placeholderCount = Self.batchSize }
        Task {
            // Every saved phrase is passed so none comes back as an idea. The ones shown on
            // screen go last, since only the newest are given to the model as examples.
            let avoid = store.bank.phrases.map(\.text) + ideas.map(\.text)
            // Each More Ideas batch is about the same topic, from a new angle.
            let batch = topicBatch
            topicBatch += 1
            let newIdeas = await IntelligenceFeatures.phraseIdeas(about: subject, avoiding: avoid, count: Self.batchSize, round: batch)
            guard thisRound == round else { return }
            ideas += newIdeas
            // Each placeholder slowly turns into its idea, a moment after the one before.
            while revealedCount < ideas.count, thisRound == round {
                withAnimation(.easeInOut(duration: reduceMotion ? 0.25 : 0.7)) {
                    revealedCount += 1
                    placeholderCount = max(0, placeholderCount - 1)
                }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 80 : 280))
            }
            guard thisRound == round else { return }
            // Any placeholders left over (fewer ideas than expected) fade away.
            withAnimation(.easeOut(duration: 0.4)) {
                placeholderCount = 0
                isGenerating = false
            }
            didFindNothing = newIdeas.isEmpty
        }
    }

    /// Saves the kept phrases. They can be edited later like any other phrase.
    private func addKept() {
        // Skips any that are already saved, even written a little differently.
        var saved = Set(store.bank.phrases.map { IntelligenceFeatures.phraseKey($0.text) })
        for idea in kept where saved.insert(IntelligenceFeatures.phraseKey(idea.text)).inserted {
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

#Preview {
    PhrasePlaygroundView()
        .environment(WordBankStore())
}

/// A Liquid Glass placeholder card where an idea is on its way, with a softly glowing white
/// "Generating" and a shimmering sparkles icon. The page's moving colors show through the
/// glass while ideas are made. Its animations are cheap
/// (no per-frame redraw), so many can show at once. Still with Reduce Motion.
private struct PhrasePlaceholderCard: View {
    /// Grows with the person's text size, like the "Generating" label under it.
    @ScaledMetric(relativeTo: .title) private var symbolSize: CGFloat = 30
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isBright = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: symbolSize, weight: .semibold))
                .symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !reduceMotion)
            Text("Generating")
                .font(.headline)
        }
        .foregroundStyle(.white)
        // The white glow behind the icon and text.
        .shadow(color: .white.opacity(isBright ? 0.9 : 0.4), radius: isBright ? 8 : 4)
        .frame(maxWidth: .infinity, minHeight: 140)
        // A soft On-Device AI tint keeps the white text readable on bright backgrounds.
        .adaptiveGlass(.regular.tint(AppleIntelligenceText.colors[2].opacity(colorScheme == .dark ? 0.3 : 0.5)), in: shape)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { isBright = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Generating")
    }
}

/// Soft On-Device AI colors filling the whole page behind Phrase Playground while ideas are
/// made: big blurred color clouds that drift around the page while the whole glow turns.
/// Each cloud is drawn once and only moved, so it's cheap. It fades in and out slowly.
/// Still (but colorful) with Reduce Motion.
private struct IntelligenceBackgroundGlow: View {
    var isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var isMoving = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let side = max(width, height) * 0.6
            ZStack {
                ForEach(Array(AppleIntelligenceText.colors.enumerated()), id: \.offset) { index, color in
                    // Each color wanders between two places on the page at its own pace.
                    let start = Self.spots[index % Self.spots.count]
                    let end = Self.spots[(index + 2) % Self.spots.count]
                    let spot = isMoving ? end : start
                    Circle()
                        .fill(color)
                        .frame(width: side, height: side)
                        // Room for the blur, so flattening it doesn't cut off its soft edge.
                        .padding(200)
                        .blur(radius: 90)
                        .drawingGroup()
                        .position(x: width * spot.x, y: height * spot.y)
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 3.5 + Double(index) * 0.9).repeatForever(autoreverses: true),
                            value: isMoving
                        )
                }
            }
            .rotationEffect(.degrees(isMoving ? 360 : 0))
            .animation(reduceMotion ? nil : .linear(duration: 9).repeatForever(autoreverses: false), value: isMoving)
            .scaleEffect(1.2)
        }
        .opacity(isActive ? (colorScheme == .dark ? 0.5 : 0.32) : 0)
        .animation(.easeInOut(duration: isActive ? 0.8 : 1.8), value: isActive)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isMoving = true }
    }

    /// Where the color clouds drift between, as fractions of the page.
    private static let spots: [UnitPoint] = [
        UnitPoint(x: 0.0, y: 0.1), UnitPoint(x: 1.0, y: 0.3),
        UnitPoint(x: 0.9, y: 0.95), UnitPoint(x: 0.1, y: 0.7),
    ]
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

#Preview("Generating") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(0..<6, id: \.self) { _ in
                PhrasePlaceholderCard()
            }
        }
        .padding()
    }
    .background {
        ZStack {
            Color(.systemGroupedBackground)
            IntelligenceBackgroundGlow(isActive: true)
        }
        .ignoresSafeArea()
    }
}
