import KadoRules
import SwiftUI

extension Color {
  init(rgb: Int) {
    self.init(
      .sRGB, red: Double((rgb >> 16) & 255) / 255,
      green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
  }

  init(day: Int, night: Int) {
    let light = UIColor(Color(rgb: day))
    let dark = UIColor(Color(rgb: night))
    self.init(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
  }
}

enum Palette {
  static let paper = Color("Paper")
  static let ink = Color(day: 0x19263c, night: 0xf4f5fa)
  static let muted = Color(day: 0x606b7c, night: 0xadb8c9)
  static let line = Color(day: 0xdddcd5, night: 0x303949)
  static let surface = Color(day: 0xfffefa, night: 0x1c2331)
  static let board = Color(day: 0xefeee8, night: 0x1c2431)
  static let grid = Color(day: 0xd9d8d1, night: 0x313c4c)
  static let tint = Color(day: 0x174fb8, night: 0x174db5)
  static let destructive = Color(rgb: 0xa41f34)
  static let primaryText = Color(day: 0x1858c5, night: 0x92baff)
  static let warning = Color(day: 0xc1323a, night: 0xff776f)
  static let gain = Color(day: 0x087558, night: 0x56dbb4)
  static let medal = Color(day: 0xb5760b, night: 0xf5c451)

  static func delta(_ change: Int) -> Color {
    if change == 0 { return muted }
    return change < 0 ? warning : gain
  }
}

extension Player {
  var pigment: Color {
    switch self {
    case .blue: Color(day: 0x316fe9, night: 0x5792ff)
    case .yellow: Color(day: 0xf1ae20, night: 0xfbc648)
    case .red: Color(day: 0xe94e52, night: 0xf96c65)
    case .green: Color(day: 0x119776, night: 0x31bc94)
    }
  }

  var badge: Color {
    switch self {
    case .blue: Color(rgb: 0x144aaa)
    case .yellow: Color(rgb: 0x805100)
    case .red: Color(rgb: 0xb42e37)
    case .green: Color(rgb: 0x00664b)
    }
  }

  var accent: Color {
    switch self {
    case .blue: Palette.primaryText
    case .yellow: Color(day: 0x955d00, night: 0xffcc61)
    case .red: Color(day: 0xae2934, night: 0xff898d)
    case .green: Palette.gain
    }
  }

  var highlight: Color {
    switch self {
    case .blue: Color(day: 0x508dff, night: 0x72aaff)
    case .yellow: Color(day: 0xffce4a, night: 0xffdb68)
    case .red: Color(day: 0xff7265, night: 0xff8479)
    case .green: Color(day: 0x2ab68d, night: 0x52d4ac)
    }
  }

  var symbol: String {
    switch self {
    case .blue: "circle.fill"
    case .yellow: "diamond.fill"
    case .red: "triangle.fill"
    case .green: "square.fill"
    }
  }
}

enum Spacing {
  static let hair: CGFloat = 4
  static let small: CGFloat = 8
  static let medium: CGFloat = 12
  static let regular: CGFloat = 16
  static let large: CGFloat = 24
  static let roomy: CGFloat = 32
}

extension Animation {
  static let settle = Animation.spring(duration: 0.34, bounce: 0.24)
  static let slide = Animation.spring(duration: 0.44, bounce: 0.12)
}

extension View {
  func compactLine() -> some View {
    lineLimit(1).minimumScaleFactor(0.60).allowsTightening(true)
  }
}
