import KadoAI

enum BoardTensor {
  static let stride = PositionFeatures.planes * PositionFeatures.area

  static func write(_ sample: PositionFeatures, into destination: UnsafeMutablePointer<Float>) {
    sample.cells.withUnsafeBytes { source in
      let output = UnsafeMutableRawPointer(destination)
      for plane in 0..<PositionFeatures.planes {
        let base = plane * PositionFeatures.area
        for first in Swift.stride(from: 0, to: PositionFeatures.area, by: 16) {
          let bits = source.loadUnaligned(
            fromByteOffset: first * MemoryLayout<UInt32>.stride, as: SIMD16<UInt32>.self)
          let values = SIMD16<Float>((bits &>> UInt32(plane)) & 1)
          output.storeBytes(of: values, toByteOffset: (base + first) * MemoryLayout<Float>.stride,
                            as: SIMD16<Float>.self)
        }
      }
    }
  }
}
