import PDFKit
import UIKit

/// A captured PDF's last page: the page's title, its site and the day, and
/// a link back to the words that were on screen. A screenshot in Photos
/// can't carry a link, but a PDF can, and the link is still there after
/// the screenshot editor saves it to Files.
///
/// It's a page of its own, so the capture itself is exactly what WebKit
/// drew. Off the main thread.
nonisolated enum SpotStamp {
    struct Mark: Sendable {
        /// Where the strip goes when tapped.
        var link: URL
        /// The link names words on the page, not just the page.
        var spot: Bool
        var title: String
        var host: String
        var date: Date
        /// The page reads as dark, so the strip does too.
        var dark: Bool
    }

    static let height: CGFloat = 64
    private static let margin: CGFloat = 16

    /// `pdf` with the mark's page after its last. Anything that goes wrong
    /// gives the capture back as it was.
    static func stamp(_ pdf: Data, with mark: Mark) -> Data {
        guard let document = PDFDocument(data: pdf), let first = document.page(at: 0) else { return pdf }
        let width = first.bounds(for: .mediaBox).width
        guard width > margin * 4,
              let strip = PDFDocument(data: draw(mark, width: width))?.page(at: 0) else { return pdf }
        document.insert(strip, at: document.pageCount)
        return document.dataRepresentation() ?? pdf
    }

    /// The strip as a one-page PDF: real text, and the whole of it a link.
    private static func draw(_ mark: Mark, width: CGFloat) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let traits = UITraitCollection(userInterfaceStyle: mark.dark ? .dark : .light)
        let colour = { (c: UIColor) in c.resolvedColor(with: traits) }
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            colour(Palette.UI.ground).setFill()
            context.fill(bounds)
            colour(Palette.UI.hairline).setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: 0.5))

            let room = width - margin * 2
            let cut = NSMutableParagraphStyle()
            cut.lineBreakMode = .byTruncatingTail
            let title = mark.title.isEmpty ? mark.host : mark.title
            (title as NSString).draw(
                with: CGRect(x: margin, y: 13, width: room, height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: colour(Palette.UI.ink),
                             .paragraphStyle: cut], context: nil)

            // The way back, on the right; the site and the day take what's left.
            let small = UIFont.systemFont(ofSize: 11.5)
            let back = (mark.spot ? "Open where you were" : "Open this page") as NSString
            let backLook: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11.5, weight: .medium), .foregroundColor: colour(Palette.UI.ink),
                .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: colour(Palette.UI.faint),
            ]
            let backWidth = ceil(back.size(withAttributes: backLook).width)
            back.draw(at: CGPoint(x: width - margin - backWidth, y: 35), withAttributes: backLook)
            let source = "\(mark.host) · \(mark.date.formatted(date: .abbreviated, time: .omitted))" as NSString
            source.draw(
                with: CGRect(x: margin, y: 35, width: max(0, room - backWidth - 12), height: 16),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: [.font: small, .foregroundColor: colour(Palette.UI.muted), .paragraphStyle: cut], context: nil)

            context.setURL(mark.link, for: bounds)
        }
    }
}
