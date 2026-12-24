import SwiftUI
import Testing
import UIKit
@testable import Pr0gramm

@MainActor
@Suite("Kommentartext wird vollständig angezeigt")
struct CommentTextLayoutTests {
    private static let texts = [
        "Die Szene kenne ich, da gings aber um die Nachgeburt der Tochter und Vitamine in den Fritten.",
        "Soße: https://www.reddit.com/r/DeepSpaceNine/comments/1ysm9x4/oh_snap/",
        "Kurz",
        "Erste Zeile\n\nDritte Zeile 😂 @RadeonRalf\n",
        String(repeating: "Donaudampfschifffahrtsgesellschaft und mehr ", count: 12)
    ]

    private func textViews(in view: UIView) -> [UITextView] {
        (view as? UITextView).map { [$0] } ?? view.subviews.flatMap(textViews)
    }

    private func lastLineHasPixels(_ textView: UITextView) -> Bool {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let rect = CGRect(x: 0, y: textView.bounds.height - 16, width: textView.bounds.width, height: 14)
        let image = UIGraphicsImageRenderer(bounds: rect, format: format).image { textView.layer.render(in: $0.cgContext) }
        guard let cgImage = image.cgImage, let data = cgImage.dataProvider?.data as Data? else { return false }
        return stride(from: 3, to: data.count, by: cgImage.bitsPerPixel / 8).contains { data[$0] > 60 }
    }

    @Test(arguments: [CGFloat(280), 322, 334, 362])
    func everyLineFitsAndIsDrawn(width: CGFloat) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 1200)
        window.rootViewController = UIHostingController(rootView: VStack(alignment: .leading) {
            ForEach(Self.texts, id: \.self) { text in
                CommentTextView(attributedText: AttributedString(text, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .footnote)])))
            }
        })
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(150))
        window.layoutIfNeeded()

        let views = textViews(in: window)
        #expect(views.count == Self.texts.count)
        for view in views {
            let needed = view.sizeThatFits(CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude)).height
            #expect(abs(view.bounds.height - needed) <= 1, "\(view.text ?? "")")
            #expect(view.textLayoutManager == nil)
            if view.text.last != "\n" { #expect(lastLineHasPixels(view), "\(view.text ?? "")") }
        }
    }
}
