#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PuzzleCore
import PuzzleParsers
import PuzzleUI
import PuzzleVision

/// Mac-tailored "Add a result" sheet: paste text, drag/drop or choose a
/// screenshot (OCR), paste an image, or log an Emoji Game — in a roomy, native
/// layout instead of the iOS `Form`. Reuses the exact same parsing (`ParserRegistry`)
/// and OCR (`OCRPipeline`) as iOS so behavior stays in sync.
struct MacAddResultSheet: View {
    let onSubmit: @MainActor (ParsedResult, String) async throws -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var parsed: ParsedResult?
    @State private var error: String?
    @State private var isSubmitting = false
    @State private var isScanning = false
    @State private var showingEmojiEntry = false
    @State private var isDropTargeted = false

    init(onSubmit: @escaping @MainActor (ParsedResult, String) async throws -> Void) {
        self.onSubmit = onSubmit
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: PuzzleSpacing.xl) {
                    pasteSection
                    if let parsed { detected(parsed) }
                    screenshotSection
                    emojiGameSection
                    if let error { errorBanner(error) }
                }
                .padding(PuzzleSpacing.xl)
            }
            Divider()
            footer
        }
        .frame(width: 540, height: 680)
        .onChange(of: text) { _, new in reparse(new) }
        .sheet(isPresented: $showingEmojiEntry) {
            EmojiGameEntryView { parsed, raw in
                try await onSubmit(parsed, raw)
                dismiss()
            }
        }
    }

    // MARK: Sections

    private var titleBar: some View {
        HStack(spacing: PuzzleSpacing.m) {
            Image(systemName: "puzzlepiece.fill")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: PuzzleSpacing.xxs) {
                Text("Add a result").font(PuzzleFont.screenTitle)
                Text("Paste, drop a screenshot, or log an Emoji Game")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, PuzzleSpacing.xl)
        .padding(.vertical, PuzzleSpacing.l)
    }

    private var pasteSection: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Label("Paste a puzzle result", systemImage: "doc.on.clipboard")
                .font(PuzzleFont.sectionHeader)
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 150)
                .padding(PuzzleSpacing.s)
                .puzzleInnerSurface()
                .disabled(isSubmitting)
            Text("Copy the share text from Wordle, Connections, or Strands and paste it here.")
                .font(PuzzleFont.caption).foregroundStyle(.secondary)
        }
    }

    private var screenshotSection: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Label("Or use a screenshot", systemImage: "photo.on.rectangle.angled")
                .font(PuzzleFont.sectionHeader)
            dropWell
            HStack(spacing: PuzzleSpacing.m) {
                Button { chooseImage() } label: { Label("Choose Image\u{2026}", systemImage: "folder") }
                    .buttonStyle(.glass)
                Button { pasteImage() } label: { Label("Paste Image", systemImage: "doc.on.clipboard.fill") }
                    .buttonStyle(.glass)
                if isScanning {
                    ProgressView().controlSize(.small)
                    Text("Reading\u{2026}").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .disabled(isSubmitting || isScanning)
        }
    }

    private var dropWell: some View {
        let shape = RoundedRectangle(cornerRadius: PuzzleTheme.innerCornerRadius, style: .continuous)
        return VStack(spacing: PuzzleSpacing.xs) {
            Image(systemName: "arrow.down.doc").font(.title2).foregroundStyle(.secondary)
            Text("Drag a screenshot here").font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 90)
        .background(
            isDropTargeted
                ? Color.accentColor.opacity(0.12)
                : Color.secondary.opacity(0.08),
            in: shape
        )
        .overlay {
            shape
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                .foregroundStyle(isDropTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
    }

    private var emojiGameSection: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Label("Emoji Game", systemImage: "face.smiling").font(PuzzleFont.sectionHeader)
            Button { showingEmojiEntry = true } label: {
                Label("Log Emoji Game\u{2026}", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.glass)
            .disabled(isSubmitting || isScanning)
            Text("Apple News only shares a link, so enter how many moves you took. 6 = Perfect.")
                .font(PuzzleFont.caption).foregroundStyle(.secondary)
        }
    }

    private func detected(_ p: ParsedResult) -> some View {
        HStack(spacing: PuzzleSpacing.m) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(PuzzleColor.solved).font(.title2)
            VStack(alignment: .leading, spacing: PuzzleSpacing.xxs) {
                Text(ParserRegistry.displayName(for: p.gameID) ?? p.gameID).font(PuzzleFont.sectionHeader)
                Text("Puzzle #\(p.puzzleNumber) \u{00B7} \(p.rawScore.solved ? "Solved" : "Did not solve")")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(PuzzleSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            PuzzleColor.solved.opacity(0.12),
            in: RoundedRectangle(cornerRadius: PuzzleTheme.innerCornerRadius, style: .continuous)
        )
    }

    private func errorBanner(_ msg: String) -> some View {
        Text(msg)
            .font(.callout).foregroundStyle(PuzzleColor.failed)
            .padding(PuzzleSpacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                PuzzleColor.failed.opacity(0.10),
                in: RoundedRectangle(cornerRadius: PuzzleTheme.innerCornerRadius, style: .continuous)
            )
    }

    private var footer: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.glass)
            Spacer()
            if isSubmitting { ProgressView().controlSize(.small) }
            Button("Save Result") { Task { await submit() } }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
                .disabled(parsed == nil || isSubmitting)
        }
        .padding(.horizontal, PuzzleSpacing.xl)
        .padding(.vertical, PuzzleSpacing.m)
    }

    // MARK: Logic

    private func reparse(_ new: String) {
        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { parsed = nil; error = nil; return }
        parsed = ParserRegistry.parse(trimmed)
        error = parsed == nil ? "We don't recognize this puzzle yet." : nil
    }

    private func submit() async {
        guard let parsed else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await onSubmit(parsed, text)
            dismiss()
        } catch {
            self.error = String(describing: error)
        }
    }

    private func scan(data: Data) async {
        isScanning = true
        defer { isScanning = false }
        guard let cg = ImageDownsampler.cgImage(from: data)
            ?? ImageDownsampler.downsample(data: data, maxPixelDimension: 2200) else {
            error = "Couldn't decode that image."
            return
        }
        do {
            let recognized = try await OCRPipeline.recognizeText(in: cg)
            if ParserRegistry.parse(recognized) != nil {
                text = recognized
            } else if let synth = OCRPipeline.synthesizeEmojiGame(from: recognized) {
                text = synth
            } else {
                text = recognized
                error = "Couldn't find a puzzle there — try cropping closer to the score."
            }
        } catch {
            self.error = "OCR failed: \(error.localizedDescription)"
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose a puzzle screenshot"
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        Task { await scan(data: data) }
    }

    private func pasteImage() {
        let pasteboard = NSPasteboard.general
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            Task { await scan(data: data) }
        } else if let string = pasteboard.string(forType: .string), !string.isEmpty {
            text = string
        } else {
            error = "No image or text found on the clipboard."
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let imageType = UTType.image.identifier
        guard provider.hasItemConformingToTypeIdentifier(imageType) else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: imageType) { data, _ in
            guard let data else { return }
            Task { @MainActor in await scan(data: data) }
        }
        return true
    }
}
#endif
