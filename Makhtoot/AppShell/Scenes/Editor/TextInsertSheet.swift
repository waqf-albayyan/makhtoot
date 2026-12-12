import Combine
import MKCanvas
import MKDesignSystem
import MKFonts
import MKModel
import MKTextEngine
import SwiftUI
import UIKit

/// P2.1 insert-time text dialog ، REPLACES the old "add text field" flow
/// (blank node inserted immediately, keyboard opens inline on canvas,
/// `EditorViewModel.addLiveTextAtCenter()`, still kept for the DEBUG/E2E
/// hooks that call it directly). Presented per this repo's Pattern B
/// (trigger and presenter are the SAME view, `ToolRailView`'s local
/// `@State private var showTextInsertSheet`, exactly like that file's own
/// pre-existing `showFontSettings` ، see `ToolRailView.swift`), never
/// through `EditorViewModel.presentedPanel`/`EditorPanel` (Pattern A is for
/// when trigger and presenter are different views, which is not the case
/// here).
///
/// Font picking REUSES `FontBrowserSheet` (no second font UI). The preview
/// below is genuinely live — every field is a plain `@State` the preview
/// reads directly, no separate "Preview" button (the reference app has
/// one; this master plan explicitly lists that as a "do not take").
///
/// Cancel needs no unwind logic: nothing is written to `session` until
/// "إدراج" (Insert) runs `EditorViewModel.insertTextFromSheet(...)` ، see
/// that method's own doc comment for why that makes Cancel a correct-by-
/// construction "genuine discard," without routing through
/// `TextEditingOverlayController.cancel(session:)` (P2.5's just-fixed
/// restore-on-cancel path, which exists for EDITING an already-committed
/// node, not for a dialog that has not committed anything yet).
struct TextInsertSheet: View {
    @Environment(\.mkTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let viewModel: EditorViewModel
    let fontRegistry: MKFontRegistry

    @State private var text: String = ""
    /// P6 cross-phase gap fix: caret tracking for the tashkeel palette
    /// below (`tashkeelRow`) ، `TextEditor(text:selection:)` is iOS 18+
    /// only (D-100's own floor, so no availability gate needed). Before
    /// this pass, tashkeel was reachable ONLY by inserting plain text here
    /// and then re-opening the node to reach `MKTashkeelAccessoryRow`
    /// inside `TextEditingOverlayView` (P2.1 made THIS sheet the primary
    /// text-entry path but never entered `.editText` mode, so that overlay
    /// accessory was never shown for newly-typed text).
    @State private var selection: TextSelection?
    private enum DraftField: Hashable { case text, search, replacement }
    @FocusState private var focusedField: DraftField?
    @State private var isComposing = false
    @State private var searchText = ""
    @State private var replacementText = ""
    @State private var fontRef: MKFontRef = .systemFallback
    @State private var pointSize: Double
    @State private var lineHeightMultiple: Double = 1.2
    @State private var alignment: EditorViewModel.TextInsertAlignment = .right
    @State private var splitBySpaces: Bool = false
    @State private var groupLines: Bool = false
    @State private var showFontBrowser: Bool = false

    // UX-2: the tashkeel palette's glyph size scales with Dynamic Type ،
    // the surrounding `.frame(minWidth: 44, minHeight: 44)` above already
    // has room to grow (it's a `min`, not a fixed frame).
    @ScaledMetric(relativeTo: .body) private var tashkeelGlyphSize: CGFloat = 20

    init(viewModel: EditorViewModel, fontRegistry: MKFontRegistry) {
        self.viewModel = viewModel
        self.fontRegistry = fontRegistry
        // P2.6: canvas-scaled initial size, not `MKTextStyle`'s own
        // text-editor-sized `36` default ، see
        // `EditorViewModel.defaultInsertPointSize(canvasSize:)`'s doc
        // comment.
        _pointSize = State(initialValue: EditorViewModel.defaultInsertPointSize(canvasSize: viewModel.session.scene.canvas.size))
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text, selection: $selection)
                        .focused($focusedField, equals: .text)
                        .accessibilityLabel(textFieldLabel)
                        .frame(minHeight: 96)
                        .multilineTextAlignment(.trailing)
                        .environment(\.layoutDirection, .rightToLeft)
                    // P6 cross-phase gap fix: the same tashkeel palette
                    // `MKTashkeelAccessoryRow` shows inside the text-editing
                    // OVERLAY (P3.3), now also reachable from THIS, the
                    // primary text-entry sheet (P2.1) ، reuses
                    // `MKTashkeelInput.palette`/`.isValidBase(_:)` rather
                    // than a second, duplicated table/rule.
                    tashkeelRow
                        .disabled(isComposing)
                    tatweelButton
                    digitMenu
                    DisclosureGroup("بحث واستبدال في النص") {
                        findAndReplace
                    }
                } header: {
                    Text(textFieldLabel)
                } footer: {
                    Text(textFieldFooter)
                }

                Section {
                    previewRow
                } header: {
                    Text(previewLabel)
                }

                Section {
                    fontRow
                    sizeRow
                    MKSlider(label: lineSpacingLabel, value: $lineHeightMultiple, in: 0.8...2.5)
                    alignmentRow
                } header: {
                    Text(styleLabel)
                }

                Section {
                    Toggle(splitBySpacesLabel, isOn: $splitBySpaces)
                    Toggle(groupLinesLabel, isOn: $groupLines)
                        .disabled(!splitBySpaces)
                        .opacity(splitBySpaces ? 1 : 0.4)
                } header: {
                    Text(layoutLabel)
                } footer: {
                    Text(splitBySpaces ? splitOnFooter : splitOffFooter)
                }
            }
            .navigationTitle(titleLabel)
            .navigationBarTitleDisplayMode(.inline)
            // TextSelection does not expose the IME's marked range. Keep
            // native input in charge until composition is committed.
            .onReceive(inputNotifications) { notification in
                guard focusedField != nil else { return }
                let input = notification.object as? any UITextInput
                isComposing = notification.name != UITextView.textDidEndEditingNotification
                    && notification.name != UITextField.textDidEndEditingNotification
                    && input?.markedTextRange != nil
            }
            .onChange(of: focusedField) { isComposing = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(cancelLabel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(insertLabel) { insert() }
                        .disabled(trimmedText.isEmpty || isComposing)
                        .bold()
                }
            }
        }
        .sheet(isPresented: $showFontBrowser) {
            FontBrowserSheet(
                fontRegistry: fontRegistry,
                currentFontID: fontRef.fontID,
                sampleText: trimmedText
            ) { ref in
                fontRef = ref
            }
        }
    }

    private func insert() {
        guard !trimmedText.isEmpty else { return }
        let style = MKTextStyle(
            font: fontRef,
            pointSize: pointSize,
            lineHeightMultiple: lineHeightMultiple,
            baseDirection: .rightToLeft
        )
        viewModel.insertTextFromSheet(
            fullText: text,
            style: style,
            splitBySpaces: splitBySpaces,
            groupLines: groupLines,
            alignment: alignment
        )
        dismiss()
    }

    // MARK: - Rows

    private var fontRow: some View {
        Button {
            showFontBrowser = true
        } label: {
            HStack {
                Text(fontLabel)
                    .foregroundStyle(theme.ink)
                Spacer()
                Text(fontRef.postScriptName)
                    .foregroundStyle(theme.inkMuted)
                Image(systemName: "chevron.forward")
                    .font(.caption)
                    .foregroundStyle(theme.inkMuted)
            }
        }
    }

    private var sizeRow: some View {
        HStack {
            Text(sizeLabel)
                .foregroundStyle(theme.ink)
            Spacer()
            Text("\(Int(pointSize)) pt")
                .foregroundStyle(theme.inkMuted)
                .frame(minWidth: 48, alignment: .trailing)
            Button {
                pointSize = max(8, pointSize - 4)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(theme.inkMuted)
            }
            .buttonStyle(.plain)
            Button {
                pointSize = min(999, pointSize + 4)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(theme.inkMuted)
            }
            .buttonStyle(.plain)
        }
    }

    private var alignmentRow: some View {
        Picker(alignmentLabel, selection: $alignment) {
            Text(alignRightLabel).tag(EditorViewModel.TextInsertAlignment.right)
            Text(alignCenterLabel).tag(EditorViewModel.TextInsertAlignment.center)
            Text(alignLeftLabel).tag(EditorViewModel.TextInsertAlignment.left)
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Draft tools

    private var inputNotifications: some Publisher<Notification, Never> {
        Publishers.MergeMany([
            UITextView.textDidChangeNotification, UITextView.textDidEndEditingNotification,
            UITextField.textDidChangeNotification, UITextField.textDidEndEditingNotification
        ].map { NotificationCenter.default.publisher(for: $0) })
    }

    private var canInsertTatweel: Bool {
        !isComposing && MKJoiningAnalyzer.canInsertTatweel(in: text, selection: selectedRange)
    }

    private var tatweelButton: some View {
        Button("إضافة تطويل") {
            guard canInsertTatweel else { return }
            insertAtCaret("\u{0640}")
        }
        .frame(minHeight: 44)
        .disabled(!canInsertTatweel)
        .accessibilityHint("ضع المؤشر بين حرفين متصلين دون فصل اللام عن الألف")
    }

    private var digitMenu: some View {
        Menu {
            Button("غربية \u{2066}0123\u{2069}") { convertDigits(to: .western) }
            Button("عربية هندية \u{2066}٠١٢٣\u{2069}") { convertDigits(to: .arabicIndic) }
            Button("فارسية \u{2066}۰۱۲۳\u{2069}") { convertDigits(to: .persian) }
        } label: {
            Label("تحويل أرقام النص", systemImage: "number")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .disabled(text.isEmpty || isComposing)
    }

    private func convertDigits(to digits: MKTextDraft.Digits) {
        guard !isComposing else { return }
        let converted = MKTextDraft.convertDigits(in: text, to: digits)
        guard !text.utf8.elementsEqual(converted.utf8) else { return }
        text = converted
        selection = TextSelection(insertionPoint: text.endIndex)
    }

    private var findAndReplace: some View {
        let matches = MKTextDraft.LiteralSearch(in: text, for: searchText)
        let canReplace = matches.canReplaceAll(with: replacementText)
        return Group {
            TextField("ابحث عن نص أو حركة", text: $searchText)
                .focused($focusedField, equals: .search)
                .frame(minHeight: 44)
            TextField("النص البديل", text: $replacementText)
                .focused($focusedField, equals: .replacement)
                .frame(minHeight: 44)
            Text("مطابقة حرفية تشمل الحركات. اترك النص البديل فارغًا لحذف المطابقات.")
                .font(.footnote)
                .foregroundStyle(theme.inkMuted)
            if !searchText.isEmpty {
                Text("عدد المطابقات \u{2066}\(matches.count)\u{2069}")
                if matches.count > 0 && !canReplace {
                    Text("النص الناتج طويل جدًا. اختصر النص البديل أو حدّد عبارة بحث أطول.")
                        .foregroundStyle(theme.destructive)
                }
            }
            Button("استبدال الكل في هذا النص") {
                // Read the current bindings again to avoid applying a stale
                // preview if the keyboard just committed another edit.
                guard !isComposing else { return }
                let current = MKTextDraft.LiteralSearch(in: text, for: searchText)
                guard let changed = current.replacingAll(with: replacementText) else { return }
                text = changed
                selection = TextSelection(insertionPoint: text.endIndex)
            }
            .frame(minHeight: 44)
            .disabled(!canReplace || isComposing)
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    // MARK: - Tashkeel palette (P6 cross-phase gap fix)

    /// The sheet may receive a draft and its selection in separate updates.
    /// Ignore stale offsets until both ends are valid character boundaries.
    private var selectedRange: Range<String.Index>? {
        guard let selection, case .selection(let range) = selection.indices,
              range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex,
              let lower = range.lowerBound.samePosition(in: text),
              let upper = range.upperBound.samePosition(in: text) else { return nil }
        return lower..<upper
    }

    private var canInsertTashkeel: Bool {
        guard let start = selectedRange?.lowerBound, start > text.startIndex else { return false }
        return MKTashkeelInput.isValidBase(text[text.index(before: start)])
    }

    /// Measure from the suffix because combining marks merge into their
    /// base grapheme, whereas a tatweel adds a separate character.
    private func insertAtCaret(_ insertion: String) {
        guard !isComposing, let range = selectedRange else { return }
        let suffixCount = text.distance(from: range.upperBound, to: text.endIndex)
        text.replaceSubrange(range, with: insertion)
        let newOffset = max(0, text.count - suffixCount)
        selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: newOffset))
    }

    private var tashkeelRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing.xs) {
                ForEach(MKTashkeelInput.palette, id: \.insertedText) { mark in
                    Button {
                        insertAtCaret(mark.insertedText)
                    } label: {
                        Text(mark.symbol)
                            .font(.system(size: tashkeelGlyphSize))
                            .frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(canInsertTashkeel ? theme.ink : theme.inkMuted)
                            .background(theme.surfaceMuted, in: RoundedRectangle(cornerRadius: theme.radius.button, style: theme.radius.style))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canInsertTashkeel)
                    .accessibilityLabel(mark.accessibilityLabel)
                    .accessibilityHint(canInsertTashkeel ? "" : tashkeelDisabledHint)
                }
            }
            .padding(.vertical, theme.spacing.xs)
        }
    }

    // MARK: - Live preview

    /// Genuinely live: every value read here is a plain `@State` this
    /// view already owns, so SwiftUI re-renders it on every keystroke/
    /// stepper tap/picker change with no explicit "refresh" action of any
    /// kind. Font size is CAPPED for on-screen legibility inside the sheet
    /// (the real `pointSize` is often canvas-scaled into the hundreds,
    /// P2.6) ، the same "fixed, legible sample size regardless of the
    /// real value" precedent `FontBrowserSheet.fontRow`'s own 18pt sample
    /// already establishes, just proportionally capped instead of fixed
    /// so a genuinely tiny/huge choice still reads as smaller/larger.
    private var previewRow: some View {
        let sample = trimmedText.isEmpty ? previewPlaceholder : text
        let lines = sample.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let cappedSize = min(CGFloat(pointSize), 40)
        // `TextInsertAlignment` is canvas-space right/center/left (see its
        // own doc comment) ، under this app's ambient RTL layout direction,
        // SwiftUI `.leading` already resolves to the visual RIGHT and
        // `.trailing` to the visual LEFT, so that's the correct mapping
        // here (not the reverse).
        let frameAlignment: Alignment = {
            switch alignment {
            case .right: return .leading
            case .left: return .trailing
            case .center: return .center
            }
        }()
        return VStack(alignment: .trailing, spacing: cappedSize * (lineHeightMultiple - 1) + theme.spacing.xs) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.custom(fontRef.postScriptName, size: cappedSize))
                    .foregroundStyle(trimmedText.isEmpty ? theme.inkMuted : theme.ink)
                    .frame(maxWidth: .infinity, alignment: frameAlignment)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .padding(.vertical, theme.spacing.xs)
    }

    // MARK: - Strings

    private var titleLabel: String {
        // Latin gloss: insert text
        "إدراج نص"
    }
    private var textFieldLabel: String {
        // Latin gloss: the text
        "النص"
    }
    private var textFieldFooter: String {
        // Latin gloss: each new line becomes a separate line on the canvas
        "كل سطر جديد يصبح سطرًا مستقلًا على اللوحة"
    }
    private var tashkeelDisabledHint: String {
        // Latin gloss: place the cursor after an Arabic letter to add a diacritic mark
        "ضع المؤشر بعد حرف عربي لإضافة حركة"
    }
    private var previewLabel: String {
        // Latin gloss: preview
        "معاينة"
    }
    private var previewPlaceholder: String {
        // Latin gloss: your text here
        "نصك هنا"
    }
    private var styleLabel: String {
        // Latin gloss: style
        "التنسيق"
    }
    private var fontLabel: String {
        // Latin gloss: font
        "الخط"
    }
    private var sizeLabel: String {
        // Latin gloss: size
        "الحجم"
    }
    private var lineSpacingLabel: String {
        // Latin gloss: line spacing
        "تباعد الأسطر"
    }
    private var alignmentLabel: String {
        // Latin gloss: alignment
        "المحاذاة"
    }
    private var alignRightLabel: String {
        // Latin gloss: right
        "يمين"
    }
    private var alignCenterLabel: String {
        // Latin gloss: center
        "توسيط"
    }
    private var alignLeftLabel: String {
        // Latin gloss: left
        "يسار"
    }
    private var layoutLabel: String {
        // Latin gloss: layout
        "التخطيط"
    }
    private var splitBySpacesLabel: String {
        // Latin gloss: split text by spaces
        "تقسيم النص حسب المسافات"
    }
    private var splitOnFooter: String {
        // Latin gloss: each word becomes a separate, independently movable object
        "تصبح كل كلمة عنصرًا مستقلًا يمكن تحريكه بشكل منفصل"
    }
    private var splitOffFooter: String {
        // Latin gloss: the text is inserted as a single object per line
        "يُدرج النص كعنصر واحد لكل سطر"
    }
    private var groupLinesLabel: String {
        // Latin gloss: group lines
        "تجميع الأسطر"
    }
    private var cancelLabel: String {
        // Latin gloss: cancel
        "إلغاء"
    }
    private var insertLabel: String {
        // Latin gloss: insert
        "إدراج"
    }
}
