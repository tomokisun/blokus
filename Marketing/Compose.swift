import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

struct Scene: Decodable {
    let id: String
    let theme: String
    let english: [String]
    let japanese: [String]

    enum CodingKeys: String, CodingKey {
        case id, theme
        case english = "en-US"
        case japanese = "ja"
    }
}

let canvas = CGRect(x: 0, y: 0, width: 1320, height: 2868)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let palettes: [String: [Int]] = [
    "blue": [0x2562D2, 0x174FB8, 0x102F76],
    "red": [0xD9424E, 0xBA303B, 0x841C31],
    "green": [0x087C65, 0x00664B, 0x06463D],
    "yellow": [0xFFDC73, 0xFCC044, 0xE29616],
    "ink": [0x253A5C, 0x19263C, 0x101825]
]

func color(_ rgb: Int, alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return CGColor(colorSpace: colorSpace, components: channels + [alpha])!
}

func gradient(_ colors: [Int]) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: colors.map { color($0) } as CFArray, locations: nil)!
}

func roundRect(_ box: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func piece(_ points: [CGPoint], _ radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let a = points.first!
    let b = points.last!
    path.move(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
    for (index, point) in points.enumerated() {
        path.addArc(tangent1End: point, tangent2End: points[(index + 1) % points.count], radius: radius)
    }
    path.closeSubpath()
    return path
}

func backdrop(_ context: CGContext, theme: String) {
    let palette = palettes[theme]!
    context.drawLinearGradient(gradient(palette), start: CGPoint(x: 280, y: canvas.height),
                               end: CGPoint(x: canvas.width, y: 0),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let shapes: [[(CGFloat, CGFloat)]] = [
        [(0, 0), (3, 0), (3, 1), (1, 1), (1, 3), (0, 3)],
        [(0, 0), (1, 0), (1, 1), (3, 1), (3, 2), (1, 2), (1, 3), (0, 3)],
        [(0, 1), (1, 1), (1, 0), (3, 0), (3, 1), (2, 1), (2, 2), (0, 2)]
    ]
    let placements: [(Int, CGFloat, CGFloat, CGFloat)] = [
        (0, -115, 2210, -0.34), (2, 1010, 2140, 0.33),
        (2, -255, 1220, 0.25), (1, 1170, 1070, -0.29),
        (1, -155, -95, 0.28), (0, 977, 96, -0.31)
    ]
    for (index, x, y, angle) in placements {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        let shape = piece(shapes[index].map { CGPoint(x: $0.0 * 172, y: $0.1 * 172) }, 29)
        context.addPath(shape)
        context.setFillColor(color(0xFFFFFF, alpha: 0.085))
        context.setStrokeColor(color(0xFFFFFF, alpha: 0.11))
        context.setLineWidth(2)
        context.drawPath(using: .fillStroke)
        context.restoreGState()
    }
}

func label(_ string: String, in context: CGContext, y: CGFloat, title: Bool, japanese: Bool, ink: Int) {
    var size: CGFloat = title ? 126 : 53
    let maxWidth: CGFloat = title ? 1172 : 1160
    while size >= (title ? 88 : 40) {
        let font: NSFont
        if japanese {
            font = NSFont(name: title ? "HiraginoSans-W8" : "HiraginoSans-W5", size: size)!
        } else {
            let system = NSFont.systemFont(ofSize: size, weight: title ? .heavy : .semibold)
            font = NSFont(descriptor: system.fontDescriptor.withDesign(.rounded)!, size: size)!
        }
        let text = NSAttributedString(string: string, attributes: [
            .font: font, .kern: size * (title ? -0.03 : -0.01),
            .foregroundColor: NSColor(cgColor: color(ink, alpha: title ? 1 : 0.96))!
        ])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        if bounds.width <= maxWidth {
            let position = CGPoint(x: canvas.midX - bounds.midX, y: canvas.maxY - y - bounds.midY)
            let area = bounds.offsetBy(dx: position.x, dy: position.y)
            let zone = CGRect(x: 65, y: canvas.height - (title ? 245 : 365),
                              width: canvas.width - 130, height: title ? 170 : 112)
            precondition(zone.contains(area), "Text outside safe region: \(string)")
            context.textMatrix = .identity
            context.textPosition = position
            CTLineDraw(line, context)
            return
        }
        size -= 1
    }
    fatalError("Shorten the copy: \(string)")
}

func device(_ context: CGContext, _ image: CGImage) {
    precondition(image.width == 1320 && image.height == 2868, "Expected a 6.9 inch capture")
    let screen = CGRect(x: 132, y: 115, width: 1056, height: 2294.4)
    let shell = screen.insetBy(dx: -29, dy: -29)
    let bezel = roundRect(shell, 183)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -32), blur: 56, color: color(0x030B1A, alpha: 0.42))
    context.addPath(bezel)
    context.setFillColor(color(0x10131A))
    context.fillPath()
    context.restoreGState()
    let buttons: [(CGFloat, CGFloat, CGFloat)] = [
        (shell.minX - 6, 1775, 82), (shell.minX - 6, 1566, 161),
        (shell.minX - 6, 1368, 161), (shell.maxX - 5, 1452, 267)
    ]
    for (x, y, length) in buttons {
        context.setFillColor(color(0x515965))
        context.addPath(roundRect(CGRect(x: x, y: y, width: 11, height: length), 4))
        context.fillPath()
    }
    context.saveGState()
    context.addPath(bezel)
    context.clip()
    context.drawLinearGradient(gradient([0xDFE4EA, 0x555A64, 0xA3A7AC, 0x2E3744, 0x858E9A]),
                               start: CGPoint(x: shell.minX, y: shell.maxY), end: shell.origin,
                               options: [])
    context.restoreGState()
    context.setFillColor(color(0x020304))
    context.addPath(roundRect(shell.insetBy(dx: 7, dy: 7), 176))
    context.fillPath()
    context.saveGState()
    context.addPath(roundRect(screen, 143))
    context.clip()
    context.interpolationQuality = .high
    context.draw(image, in: screen)
    context.restoreGState()
}

func writePNG(_ image: CGImage, to output: URL) throws {
    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    let writer = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, image, nil)
    precondition(CGImageDestinationFinalize(writer))
}

func render(_ scene: Scene, locale: String, source: URL) -> CGImage {
    let name = locale + "/" + scene.id + ".png"
    let capture = CGImageSourceCreateWithURL(source.appendingPathComponent(name) as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(capture, 0, nil)!
    let context = CGContext(data: nil, width: 1320, height: 2868, bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    backdrop(context, theme: scene.theme)
    let japanese = locale == "ja"
    let text = japanese ? scene.japanese : scene.english
    let ink = scene.theme == "yellow" ? 0x19263C : 0xFFFEFA
    label(text[0], in: context, y: 159, title: true, japanese: japanese, ink: ink)
    label(text[1], in: context, y: 302, title: false, japanese: japanese, ink: ink)
    device(context, image)
    return context.makeImage()!
}

func renderSet(_ scenes: [Scene], locale: String, source: URL, destination: URL) throws {
    let folder = destination.appendingPathComponent(locale)
    let thumbnail = CGSize(width: 550, height: 1195)
    let gap: CGFloat = 32
    let width = (thumbnail.width + gap) * CGFloat(scenes.count) + gap
    let height = thumbnail.height + gap + 100
    let sheet = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8,
                          bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    sheet.setFillColor(color(0x111620))
    sheet.fill(CGRect(x: 0, y: 0, width: width, height: height))
    sheet.interpolationQuality = .high
    for (index, scene) in scenes.enumerated() {
        try autoreleasepool {
            let poster = render(scene, locale: locale, source: source)
            let file = folder.appendingPathComponent(scene.id + ".png")
            try writePNG(poster, to: file)
            let x = gap + CGFloat(index) * (thumbnail.width + gap)
            sheet.draw(poster, in: CGRect(origin: CGPoint(x: x, y: gap), size: thumbnail))
            let title = NSAttributedString(string: locale + "   /   " + scene.id, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 30, weight: .medium),
                .foregroundColor: NSColor(cgColor: color(0xF7F6F1))!
            ])
            sheet.textPosition = CGPoint(x: x, y: height - 65)
            CTLineDraw(CTLineCreateWithAttributedString(title), sheet)
            print(file.path)
        }
    }
    try writePNG(sheet.makeImage()!, to: folder.appendingPathComponent("contact-sheet.png"))
}

precondition(CommandLine.arguments.count == 4, "Usage: compose Scenes.json captures output")
let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
let scenes = try JSONDecoder().decode([Scene].self, from: Data(contentsOf: paths[0]))
precondition(scenes.count == 5 && Set(scenes.map(\.id)).count == 5)
for locale in ["en-US", "ja"] {
    try renderSet(scenes, locale: locale, source: paths[1], destination: paths[2])
}
