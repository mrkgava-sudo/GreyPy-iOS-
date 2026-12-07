import SwiftUI
import UIKit

struct PythonSyntaxEditor: UIViewRepresentable {
    @Binding var text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textColor = UIColor(red: 0.86, green: 0.88, blue: 0.89, alpha: 1)
        view.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.spellCheckingType = .no
        view.delegate = context.coordinator
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.textContainerInset = UIEdgeInsets(top: 12, left: 9, bottom: 24, right: 9)
        view.textContainer.lineFragmentPadding = 2
        applyHighlight(to: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.text != text else { return }
        let selection = view.selectedRange
        view.text = text
        applyHighlight(to: view)
        let safeLocation = min(selection.location, (text as NSString).length)
        view.selectedRange = NSRange(location: safeLocation, length: 0)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PythonSyntaxEditor

        init(_ parent: PythonSyntaxEditor) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            // Change only text attributes. Replacing attributedText on every
            // keystroke can disrupt cursor movement and the iOS keyboard.
            let location = min(textView.selectedRange.location, (textView.text as NSString).length)
            let changedLine = (textView.text as NSString).lineRange(for: NSRange(location: location, length: 0))
            parent.applyHighlight(to: textView, range: changedLine)
        }
    }

    fileprivate func applyHighlight(to view: UITextView, range requestedRange: NSRange? = nil) {
        let source = view.text ?? ""
        let sourceNSString = source as NSString
        let fullRange = NSRange(location: 0, length: sourceNSString.length)
        let targetRange: NSRange
        if let requestedRange {
            let location = min(max(0, requestedRange.location), sourceNSString.length)
            targetRange = sourceNSString.lineRange(for: NSRange(location: location, length: 0))
        } else {
            targetRange = fullRange
        }

        guard targetRange.length > 0 else { return }
        let line = sourceNSString.substring(with: targetRange)
        let lineRange = NSRange(location: 0, length: (line as NSString).length)
        let storage = view.textStorage
        let base = UIColor(red: 0.86, green: 0.88, blue: 0.89, alpha: 1)

        storage.beginEditing()
        storage.addAttribute(
            .font,
            value: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
            range: targetRange
        )
        storage.addAttribute(.foregroundColor, value: base, range: targetRange)

        // Large documents stay plain and fast. For normal documents only the
        // edited line is tokenized after each keystroke instead of rescanning
        // the complete source file.
        if sourceNSString.length <= 40_000 {
            let patterns: [(String, UIColor)] = [
                (#"#[^\\n]*"#, UIColor(red: 0.48, green: 0.59, blue: 0.53, alpha: 1)),
                (#"(?s)("(?:\\\\.|[^"\\\\])*"|'(?:\\\\.|[^'\\\\])*')"#, UIColor(red: 0.78, green: 0.72, blue: 0.57, alpha: 1)),
                (#"\\b(def|class|return|if|elif|else|for|while|in|import|from|as|try|except|finally|raise|with|pass|break|continue|lambda|yield|async|await|and|or|not|is|None|True|False)\\b"#, UIColor(red: 0.73, green: 0.68, blue: 0.88, alpha: 1)),
                (#"\\b(print|len|range|str|int|float|list|dict|set|tuple|open|enumerate|zip|sum|min|max|super|self)\\b"#, UIColor(red: 0.57, green: 0.76, blue: 0.84, alpha: 1)),
                (#"\\b[0-9]+(?:\\.[0-9]+)?\\b"#, UIColor(red: 0.82, green: 0.68, blue: 0.52, alpha: 1))
            ]

            for (pattern, color) in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                for match in regex.matches(in: line, range: lineRange) {
                    let globalRange = NSRange(
                        location: targetRange.location + match.range.location,
                        length: match.range.length
                    )
                    storage.addAttribute(.foregroundColor, value: color, range: globalRange)
                }
            }
        }
        storage.endEditing()
    }
}
