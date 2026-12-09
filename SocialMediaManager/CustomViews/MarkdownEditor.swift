//
//  MarkdownEditor.swift
//  SocialMediaManager
//
//  Created by D on 2026-12-08.
//
//  MarkdownEditor — UITextView-backed content editor with a formatting toolbar.
//  Writing Tools attach automatically to UITextView's edit menu (system-provided),
//  so no custom menu work is needed. The toolbar inserts markdown-convention markers
//  through the shared pure core (MarkdownFormatting.insertMarker): it uses the CURRENT
//  selection when the editor is focused, else inserts at end-of-text.
//
//  Selection mechanic (the one open choice in the brief): a HOISTED shared state
//  container (MarkdownEditorState) is created in MarkdownEditor's @State and shared
//  between the UITextView representable and the toolbar. The representable registers its
//  textView; the toolbar reads the live selection from it. This is deterministic and
//  avoids fragile key-window traversal.
//
//  macOS fallback: SwiftUI TextEditor (no toolbar selection support; the toolbar is
//  omitted for macOS in v1 — documented in the spec).
//

import SwiftUI

/// Platform-agnostic formatting toolbar (spec 6b §2/§4): four marker buttons delegating
/// insertion to the caller. iOS applies selection-aware insertion via the shared UITextView;
/// macOS applies insert-at-end (TextEditor exposes no selection). Shared so both platforms
/// render identical buttons/labels without duplication.
struct FormattingToolbar: View {
    let onApply: (MarkdownMarker) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach([MarkdownMarker.bold, .italic, .list, .link], id: \.self) { marker in
                Button {
                    onApply(marker)
                } label: {
                    // Audit A8: the minimum target lives INSIDE the label — a frame on
                    // the styled Button leaves the inner bordered control at its natural
                    // size (XCUITest measured 35.3pt wide), while the label drives it.
                    Self.label(for: marker)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(Self.accessibilityName(for: marker))
            }
            Spacer()
        }
    }

    @ViewBuilder
    static func label(for marker: MarkdownMarker) -> some View {
        switch marker {
        case .bold:
            Text("B").fontWeight(.semibold)
        case .italic:
            Text("I").italic()
        case .list:
            Image(systemName: "list.bullet")
        case .link:
            Image(systemName: "link")
        }
    }

    static func accessibilityName(for marker: MarkdownMarker) -> String {
        switch marker {
        case .bold:
            AppStrings.ContentEditor.bold
        case .italic:
            AppStrings.ContentEditor.italic
        case .list:
            AppStrings.ContentEditor.list
        case .link:
            AppStrings.ContentEditor.link
        }
    }
}

#if canImport(UIKit)
import UIKit

/// Shared reference container hoisted between the UITextView representable and the
/// formatting toolbar so the toolbar can read the focused editor's live selection.
/// Held in MarkdownEditor's @State; only ever touched from main-actor UI code.
final class MarkdownEditorState {
    weak var textView: UITextView?
}

struct MarkdownEditor: View {
    @Binding var text: String
    var placeholder: String

    @State private var state = MarkdownEditorState()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The representable self-sizes via intrinsicContentSize (grows with content,
            // like the old TextField(.vertical)); minHeight is the empty-state floor.
            EditorRepresentable(text: $text, placeholder: placeholder, state: state)
                .frame(minHeight: 120)
            ToolbarRow(text: $text, state: state)
        }
    }
}

// MARK: - UITextView representable

private struct EditorRepresentable: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var state: MarkdownEditorState

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: EditorRepresentable
        weak var textView: UITextView?
        init(_ parent: EditorRepresentable) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            // Push edits to the binding only when they genuinely differ, so an external
            // update doesn't echo back and fight the cursor.
            if textView.text != parent.text {
                parent.text = textView.text
            }
            (textView as? PlaceholderTextView)?.updatePlaceholderHidden()
            textView.invalidateIntrinsicContentSize()   // grow/shrink with content
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = PlaceholderTextView()
        tv.isScrollEnabled = false   // grow with content; the compose ScrollView scrolls
        tv.delegate = context.coordinator
        tv.font = .preferredFont(forTextStyle: .body)
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .default
        tv.textContainerInset = .init(top: 8, left: 4, bottom: 8, right: 4)
        tv.accessibilityIdentifier = "markdown-editor"
        tv.accessibilityLabel = placeholder   // VoiceOver name for the field (audit A4)
        // roundedBorder-equivalent styling (cheap, inside the representable per the brief).
        tv.layer.cornerRadius = 8
        tv.layer.borderWidth = 1
        tv.layer.borderColor = UIColor.separator.cgColor
        tv.text = text
        tv.placeholder = placeholder
        context.coordinator.textView = tv
        state.textView = tv
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        // Cursor-jump mitigation: assign ONLY when externally different, and clamp the
        // previous selection into the new text's bounds.
        guard uiView.text != text else { return }
        let oldSelection = uiView.selectedRange
        uiView.text = text
        let clamped = min(oldSelection.location, (text as NSString).length)
        uiView.selectedRange = NSRange(location: clamped, length: 0)
        (uiView as? PlaceholderTextView)?.updatePlaceholderHidden()
    }

    static func dismantleUIView(_ uiView: UITextView, coordinator: Coordinator) {
        coordinator.textView = nil
    }
}

/// UITextView with a lightweight placeholder overlay (UITextView has none of its own).
/// The label is positioned in layoutSubviews to sit at the text insertion point.
private final class PlaceholderTextView: UITextView {
    private let placeholderLabel = UILabel()
    private var lastMeasuredWidth: CGFloat = 0

    var placeholder: String = "" {
        didSet {
            placeholderLabel.text = placeholder
            updatePlaceholderHidden()
        }
    }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.font = .preferredFont(forTextStyle: .body)
        placeholderLabel.numberOfLines = 1
        placeholderLabel.isUserInteractionEnabled = false
        // The overlay mirrors the field's placeholder; VoiceOver reads the textView's
        // accessibilityLabel instead (audit A4) — never announce the placeholder twice.
        placeholderLabel.isAccessibilityElement = false
        addSubview(placeholderLabel)
        updatePlaceholderHidden()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    /// Grow with content (like the old TextField(.vertical)): report the content height at
    /// the current width. Width is SwiftUI-driven, so it stays noIntrinsicMetric; the 120pt
    /// floor matches the compose editor's minHeight.
    override var intrinsicContentSize: CGSize {
        guard bounds.width > 0 else {
            return CGSize(width: UIView.noIntrinsicMetric, height: 120)
        }
        let fitting = sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        return CGSize(width: UIView.noIntrinsicMetric, height: max(120, fitting.height))
    }

    func updatePlaceholderHidden() {
        placeholderLabel.isHidden = !(text ?? "").isEmpty
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let padding = textContainer.lineFragmentPadding
        let x = textContainerInset.left + padding
        let y = textContainerInset.top
        placeholderLabel.frame = .init(
            origin: CGPoint(x: x, y: y),
            size: placeholderLabel.sizeThatFits(bounds.size))
        // Re-measure on width change (rotation/resize); width-guarded to avoid an
        // invalidate→relayout→invalidate loop. Text changes invalidate via the delegate.
        if bounds.width != lastMeasuredWidth {
            lastMeasuredWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }
}

// MARK: - Formatting toolbar

private struct ToolbarRow: View {
    @Binding var text: String
    var state: MarkdownEditorState

    var body: some View {
        FormattingToolbar { marker in apply(marker) }
    }

    private func apply(_ marker: MarkdownMarker) {
        // Selection-aware insertion through the shared UITextView: use the CURRENT
        // selection when the editor is focused, else insert at end (nil → end-of-text).
        let result = MarkdownFormatting.insertMarker(marker, into: text, selection: currentSelection())
        text = result.text
        applySelection(result.selection)
    }

    private func currentSelection() -> NSRange? {
        guard let tv = state.textView, tv.isFirstResponder else { return nil }
        return tv.selectedRange
    }

    private func applySelection(_ range: NSRange) {
        guard let tv = state.textView else { return }
        tv.selectedRange = range
    }

}

#else
import SwiftUI

/// macOS fallback: SwiftUI TextEditor (no Writing Tools — a system UITextView feature).
/// Spec §4: macOS still gets functional formatting — the shared toolbar applies
/// insert-at-end (TextEditor exposes no selection range).
struct MarkdownEditor: View {
    @Binding var text: String
    var placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $text)
                .frame(minHeight: 120)
            FormattingToolbar { marker in
                text = MarkdownFormatting.insertMarker(marker, into: text, selection: nil).text
            }
        }
    }
}
#endif
