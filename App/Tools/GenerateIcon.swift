import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum GenerateIcon {
  enum Appearance: String, CaseIterable { case light, dark, tinted }
  static let space = CGColorSpace(name: CGColorSpace.sRGB)!
  static let size = 1024

  static func color(_ hex: Int, opacity: CGFloat = 1) -> CGColor {
    let values = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: values + [opacity])!
  }

  static func main() throws {
    let folder = URL.currentDirectory().appending(
      path: "App/Kado/Assets.xcassets/AppIcon.appiconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for appearance in Appearance.allCases {
      let file = folder.appending(path: "Kado-\(appearance.rawValue).png")
      let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      context.translateBy(x: 0, y: CGFloat(size))
      context.scaleBy(x: 1, y: -1)
      func wash(_ top: Int, _ bottom: Int, from: CGFloat, to: CGFloat) {
        let gradient = CGGradient(
          colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: nil)!
        context.drawLinearGradient(
          gradient, start: .init(x: 0, y: from), end: .init(x: 0, y: to),
          options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
      }

      switch appearance {
      case .light: wash(0xfffdf6, 0xeeeae1, from: 0, to: 1024)
      case .dark: wash(0x242e41, 0x0e131f, from: 0, to: 1024)
      case .tinted: wash(0x303030, 0x101010, from: 0, to: 1024)
      }

      let colors = [
        (0xffce4a, 0xe89c11), (0xff7165, 0xda4047), (0x35c598, 0x00866b), (0x589aff, 0x2359de),
      ]
      let gray = [0xfefefe, 0xbcbcbc, 0xe0e0e0, 0xa0a0a0]
      let unit: CGFloat = 148
      let margin = (CGFloat(size) - unit * 5) / 2
      context.translateBy(x: margin, y: margin - 5)
      for (index, piece) in TilePoint.emblem.enumerated() {
        let path = TileContour(piece).path(unit: unit, gap: 2, radius: 38)
        let frame = path.boundingBoxOfPath
        context.saveGState()
        context.setShadow(
          offset: .init(width: 0, height: -13), blur: 20, color: color(0x091530, opacity: 0.19))
        context.addPath(path)
        context.setFillColor(color(0x192440, opacity: 0.56))
        context.fillPath()
        context.restoreGState()
        context.saveGState()
        context.addPath(path)
        context.clip()
        let ends = appearance == .tinted ? (gray[index], gray[index] - 0x151515) : colors[index]
        wash(ends.0, ends.1, from: frame.minY, to: frame.maxY)
        context.addPath(path)
        context.setStrokeColor(color(0xffffff, opacity: 0.30))
        context.setLineWidth(6)
        context.strokePath()
        context.restoreGState()
      }
      let destination = CGImageDestinationCreateWithURL(
        file as CFURL, UTType.png.identifier as CFString, 1, nil)!
      CGImageDestinationAddImage(destination, context.makeImage()!, nil)
      guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
  }
}
