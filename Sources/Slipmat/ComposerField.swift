import SwiftUI
#if os(iOS)
import UniformTypeIdentifiers
#endif

/// The text field for a message. It colors parts of the text, which `TextField` cannot do on iOS.
struct ComposerField: View {
    @Binding var text: String
    /// The UTF-16 offset of the caret, or `nil` if the user is not typing or has selected text. To move the caret, change
    /// it together with the text.
    @Binding var caret: Int?
    /// The mentions and the command, as UTF-16 offsets.
    let highlights: [Range<Int>]
    let prompt: String
    /// The space before the text.
    let inset: CGFloat
    let pastePhotos: ([PhotoLoader]) -> Void
    let replyID: String?
    /// What the return key of the keyboard does. If it is `nil`, the key starts a new line.
    var submit: (() -> Void)?
    /// Whether Shift and Return on a hardware keyboard start a new line on Android, also if there is a `submit`.
    var shiftStartsLine = false

    #if os(iOS)
    var body: some View {
        ComposerTextView(
            text: $text, caret: $caret, highlights: highlights, prompt: prompt, pastePhotos: pastePhotos,
            replyID: replyID, submit: submit
        )
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .font(.system(size: 17))
                        .foregroundStyle(Color(uiColor: .placeholderText))
                        .lineLimit(1)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .padding(.leading, inset)
            .padding(.vertical, 10)
    }
    #else
    @FocusState private var isFocused: Bool

    var body: some View {
        field
            .focused($isFocused)
            .onChange(of: replyID) { if replyID != nil { isFocused = true } }
            .onChange(of: isFocused) {
                if !isFocused { caret = nil }
            }
    }

    #if os(Android)
    private var field: some View {
        ComposeView {
            AndroidComposerField(
                text: text, caret: caret ?? text.utf16.count, prompt: prompt, inset: Int(inset),
                highlights: highlights.flatMap { [$0.lowerBound, $0.upperBound] }, hex: Theme.linkHex,
                submits: submit != nil, shiftStartsLine: shiftStartsLine, onSubmit: { submit?() },
                onEdit: { value, offset in
                    if text != value { text = value }
                    caret = isFocused && offset >= 0 ? offset : nil
                },
                onPaste: { photo in
                    pastePhotos([{
                        // The keyboard grants read access only while we hold its content.
                        defer { withExtendedLifetime(photo) {} }
                        return try await PhotoMaker.shared.photo(from: photo.uri)
                    }])
                })
        }
    }
    #else
    private var field: some View {
        TextField(prompt, text: $text, selection: selection, axis: .vertical)
            .textFieldStyle(.plain)
            // The prompt has the same limit, and a long name must not wrap.
            .lineLimit(text.isEmpty ? 1 : 6)
            .font(.system(size: 17))
            .foregroundStyle(.white)
    }

    private var selection: Binding<TextSelection?> {
        Binding {
            caret.map { offset in
                let index = String.Index(utf16Offset: min(offset, text.utf16.count), in: text)
                return TextSelection(insertionPoint: TextSelectionIndex(index, in: text))
            }
        } set: { _ in }
    }
    #endif
    #endif
}

#if os(iOS)
/// A text view that also takes photos from the clipboard.
private final class PastingTextView: UITextView {
    var pastePhotos: ([PhotoLoader]) -> Void = { _ in }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(paste(_:)) && UIPasteboard.general.hasImages
            || super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let clipboard = UIPasteboard.general
        // Some apps put a picture of the copied text beside the text.
        guard clipboard.hasImages, !clipboard.hasStrings else { return super.paste(sender) }
        let photos = clipboard.itemProviders.filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        pastePhotos(photos.map { provider in
            { try await PhotoMaker.shared.photo(from: provider.imageData()) }
        })
    }
}

private extension NSItemProvider {
    func imageData() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadDataRepresentation(for: .image) { data, error in
                continuation.resume(with: data.map { .success($0) } ?? .failure(error ?? CocoaError(.fileReadUnknown)))
            }
        }
    }
}

private struct ComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var caret: Int?
    let highlights: [Range<Int>]
    let prompt: String
    let pastePhotos: ([PhotoLoader]) -> Void
    let replyID: String?
    let submit: (() -> Void)?

    private static let font = UIFont.systemFont(ofSize: 17)
    private static let maxHeight = (font.lineHeight * 6).rounded(.up)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PastingTextView {
        let view = PastingTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = Self.font
        view.textColor = .white
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.returnKeyType = submit == nil ? .default : .send
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: PastingTextView, context: Context) {
        if replyID != nil, replyID != context.coordinator.field.replyID {
            Task { view.becomeFirstResponder() }
        }
        context.coordinator.field = self
        view.pastePhotos = pastePhotos
        view.accessibilityLabel = prompt
        if view.text != text {
            context.coordinator.isUpdating = true
            view.text = text
            view.selectedRange = NSRange(location: caret ?? text.utf16.count, length: 0)
            context.coordinator.isUpdating = false
        }
        colorHighlights(in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: PastingTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width < .infinity else { return nil }
        let height = view.sizeThatFits(CGSize(width: width, height: .infinity)).height.rounded(.up)
        view.isScrollEnabled = height > Self.maxHeight
        return CGSize(width: width, height: min(height, Self.maxHeight))
    }

    private func colorHighlights(in view: UITextView) {
        // An input method, such as the one for Japanese, styles the text that it is still composing.
        guard view.markedTextRange == nil else { return }
        let storage = view.textStorage
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: UIColor.white, range: NSRange(location: 0, length: storage.length))
        for highlight in highlights where highlight.upperBound <= storage.length {
            storage.addAttribute(.foregroundColor, value: UIColor(Theme.link), range: NSRange(highlight))
        }
        storage.endEditing()
        // Text after a highlight would take its color.
        view.typingAttributes = [.font: Self.font, .foregroundColor: UIColor.white]
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var field: ComposerTextView
        /// SwiftUI does not allow changes of its state while it updates a view.
        var isUpdating = false

        init(_ field: ComposerTextView) {
            self.field = field
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // The return key has no event of its own. Text from the clipboard can have line breaks too, but not alone.
            guard text == "\n", let submit = field.submit else { return true }
            submit()
            return false
        }

        func textViewDidChange(_ view: UITextView) { report(view, isEditing: true) }
        func textViewDidChangeSelection(_ view: UITextView) { report(view, isEditing: view.isFirstResponder) }
        func textViewDidBeginEditing(_ view: UITextView) { report(view, isEditing: true) }
        func textViewDidEndEditing(_ view: UITextView) { report(view, isEditing: false) }

        private func report(_ view: UITextView, isEditing: Bool) {
            guard !isUpdating else { return }
            let selection = view.selectedRange
            let caret = isEditing && selection.length == 0 ? selection.location : nil
            if field.text != view.text { field.text = view.text }
            if field.caret != caret { field.caret = caret }
        }
    }
}
#endif

#if os(Android)
extension PastedPhoto: @unchecked Sendable {}
#endif

#if SKIP
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.content.MediaType
import androidx.compose.foundation.content.TransferableContent
import androidx.compose.foundation.content.consume
import androidx.compose.foundation.content.contentReceiver
import androidx.compose.foundation.content.hasMediaType
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.KeyboardActionHandler
import androidx.compose.foundation.text.input.OutputTransformation
import androidx.compose.foundation.text.input.TextFieldDecorator
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// SKIP INSERT: @OptIn(ExperimentalFoundationApi::class)
final class PastedPhoto {
    let uri: String
    private let content: TransferableContent

    // SKIP @nobridge
    init(uri: String, content: TransferableContent) {
        self.uri = uri
        self.content = content
    }
}

/// The multiline field of Skip uses `BasicTextField(value:)`. Only `BasicTextField(state:)` sends images to `contentReceiver`.
struct AndroidComposerField: ContentComposer {
    let text: String
    let caret: Int
    let prompt: String
    let inset: Int
    /// The start and the end of each part in turn, because Skip cannot bridge an array of ranges.
    let highlights: [Int]
    let hex: Int
    let submits: Bool
    let shiftStartsLine: Bool
    let onSubmit: () -> Void
    let onEdit: (String, Int) -> Void
    let onPaste: (PastedPhoto) -> Void

    // For the reason, see "passing non-escaping parameter" in `learnings.md`.
    init(
        text: String, caret: Int, prompt: String, inset: Int, highlights: [Int], hex: Int, submits: Bool,
        shiftStartsLine: Bool, onSubmit: @escaping () -> Void, onEdit: @escaping (String, Int) -> Void,
        onPaste: @escaping (PastedPhoto) -> Void
    ) {
        self.text = text
        self.caret = caret
        self.prompt = prompt
        self.inset = inset
        self.highlights = highlights
        self.hex = hex
        self.submits = submits
        self.shiftStartsLine = shiftStartsLine
        self.onSubmit = onSubmit
        self.onEdit = onEdit
        self.onPaste = onPaste
    }

    // SKIP INSERT: @OptIn(ExperimentalFoundationApi::class)
    @Composable func Compose(context: ComposeContext) {
        let state = remember { TextFieldState(initialText: text, initialSelection: TextRange(caret)) }
        let lastText = remember { mutableStateOf(text) }
        let edit = rememberUpdatedState(onEdit)
        // Only edits from outside the field, such as a completed mention, should move the caret.
        SideEffect {
            if lastText.value != text {
                lastText.value = text
                state.edit {
                    replace(0, length, text)
                    selection = TextRange(min(caret, length))
                }
            }
        }
        LaunchedEffect(state) {
            snapshotFlow { TextFieldValue(text: state.text.toString(), selection: state.selection) }.collect { value in
                lastText.value = value.text
                edit.value(value.text, value.selection.collapsed ? value.selection.start : -1)
            }
        }
        let modifier = context.modifier.fillWidth()
            .contentReceiver { content in
                guard content.hasMediaType(MediaType.Image) else { return content }
                return content.consume { item in
                    guard let uri = item.uri, uri.scheme == "content", item.text == nil else { return false }
                    onPaste(PastedPhoto(uri: uri.toString(), content: content))
                    return true
                }
            }
            .onPreviewKeyEvent { event in
                guard submits, event.key == Key.Enter, !(shiftStartsLine && event.isShiftPressed) else { return false }
                if event.type == KeyEventType.KeyDown { onSubmit() }
                return true
            }
        let color = androidx.compose.ui.graphics.Color(red: (hex >> 16) & 0xFF, green: (hex >> 8) & 0xFF, blue: hex & 0xFF)
        let style = TextStyle(color: androidx.compose.ui.graphics.Color.White, fontSize: 17.sp)
        let ranges = rememberUpdatedState(highlights)
        // A new transformation restarts the keyboard session and loses keystrokes.
        let transformation = remember(hex) {
            OutputTransformation {
                let offsets = ranges.value
                for index in stride(from: 0, to: offsets.count, by: 2) {
                    if offsets[index + 1] <= length {
                        addStyle(SpanStyle(color: color), offsets[index], offsets[index + 1])
                    }
                }
            }
        }
        BasicTextField(
            state: state, modifier: modifier, textStyle: style, cursorBrush: SolidColor(color),
            keyboardOptions: KeyboardOptions(
                capitalization: KeyboardCapitalization.Sentences, imeAction: submits ? ImeAction.Send : ImeAction.Default),
            onKeyboardAction: submits ? KeyboardActionHandler { _ in onSubmit() } : nil,
            lineLimits: TextFieldLineLimits.MultiLine(maxHeightInLines: 6), outputTransformation: transformation,
            decorator: TextFieldDecorator { inner in
                Box(modifier: Modifier.padding(start: inset.dp, top: 10.dp, bottom: 10.dp)) {
                    if state.text.isEmpty() {
                        androidx.compose.material3.Text(
                            text: prompt, style: style, color: androidx.compose.ui.graphics.Color.LightGray, maxLines: 1)
                    }
                    inner()
                }
            })
    }
}
#endif
