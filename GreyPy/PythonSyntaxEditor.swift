import SwiftUI
import UIKit

struct PythonSyntaxEditor: UIViewRepresentable {
    @Binding var text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.textColor = UIColor(red: 0.84, green: 0.86, blue: 0.88, alpha: 1)
        view.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.delegate = context.coordinator
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 18, right: 8)
        applyHighlight(to: view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard view.text != text else { return }
        let selection = view.selectedRange
        view.text = text
        applyHighlight(to: view)
        view.selectedRange = NSRange(
            location: min(selection.location, (text as NSString).length),
            length: 0
        )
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
            let selection = textView.selectedRange
            parent.applyHighlight(to: textView)
            textView.selectedRange = selection
        }
    }

    fileprivate func applyHighlight(to view: UITextView) {
        let source = view.text ?? ""
        let base = UIColor(red: 0.84, green: 0.86, blue: 0.88, alpha: 1)
        let result = NSMutableAttributedString(
            string: source,
            attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
                .foregroundColor: base
            ]
        )
        let patterns: [(String, UIColor)] = [
            (#"#[^\n]*"#, UIColor(red: 0.48, green: 0.53, blue: 0.50, alpha: 1)),
            (#"(?s)("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')"#, UIColor(red: 0.76, green: 0.67, blue: 0.49, alpha: 1)),
            (#"\b(def|class|return|if|elif|else|for|while|in|import|from|as|try|except|finally|raise|with|pass|break|continue|lambda|yield|async|await|and|or|not|is|None|True|False)\b"#, UIColor(red: 0.72, green: 0.65, blue: 0.84, alpha: 1)),
            (#"\b(print|len|range|str|int|float|list|dict|set|tuple|open|enumerate|zip|sum|min|max|super|self)\b"#, UIColor(red: 0.58, green: 0.72, blue: 0.82, alpha: 1)),
            (#"\b[0-9]+(?:\.[0-9]+)?\b"#, UIColor(red: 0.78, green: 0.65, blue: 0.49, alpha: 1))
        ]

        for (pattern, color) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in regex.matches(in: source, range: range) {
                result.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
        view.attributedText = result
    }
}
