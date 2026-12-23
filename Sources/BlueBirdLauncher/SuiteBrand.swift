import AppKit
import SwiftUI

@MainActor
enum SuiteBrand {
    static let heading = "Bluebird Tool Suite Launcher"

    private static let wordmark: NSImage? = {
        guard let url = Bundle.main.url(forResource: "BlueBird", withExtension: "png", subdirectory: "Brand"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()

    static func text(_ string: String, size: CGFloat = 15) -> Text {
        guard let wordmark, let sizedMark = wordmark.copy() as? NSImage else { return Text(verbatim: string) }
        let height = size * 0.72
        sizedMark.size = NSSize(width: height * wordmark.size.width / wordmark.size.height, height: height)
        let mark = Text(Image(nsImage: sizedMark).renderingMode(.template)).baselineOffset(0.5)

        var result = Text("")
        var remainder = string[...]
        while let range = remainder.range(of: "BlueBird", options: .caseInsensitive) {
            result = Text("\(result)\(Text(verbatim: String(remainder[..<range.lowerBound])))\(mark)")
            remainder = remainder[range.upperBound...]
        }
        return Text("\(result)\(Text(verbatim: String(remainder)))")
    }
}
