#if targetEnvironment(simulator) || os(macOS)
  enum SimulatorParameters {
    struct Layer {
      let weights: Int
      let bias: Int
      let shape: [Int]
    }

    static let digest = "7f8e38afbe830dd25aa9a84a2ddd017ce02faceda33824140e97d09a5a3a555c"
    static let stem = Layer(weights: 25872, bias: 5063, shape: [48, 24, 3, 3])
    static let inventory = Layer(weights: 67360, bias: 5402, shape: [128, 208])
    static let broadcast = Layer(weights: 173872, bias: 5927, shape: [48, 128])
    static let tower = [
      (
        Layer(weights: 198464, bias: 4860, shape: [48, 48, 3, 3]),
        Layer(weights: 281424, bias: 4657, shape: [48, 48, 3, 3])
      ),
      (
        Layer(weights: 364384, bias: 4454, shape: [48, 48, 3, 3]),
        Layer(weights: 447344, bias: 4251, shape: [48, 48, 3, 3])
      ),
      (
        Layer(weights: 530304, bias: 4048, shape: [48, 48, 3, 3]),
        Layer(weights: 613264, bias: 3845, shape: [48, 48, 3, 3])
      ),
      (
        Layer(weights: 696224, bias: 3642, shape: [48, 48, 3, 3]),
        Layer(weights: 779184, bias: 3439, shape: [48, 48, 3, 3])
      ),
    ]
    static let spatial = Layer(weights: 862144, bias: 3332, shape: [24, 48, 1, 1])
    static let maps = Layer(weights: 6148, bias: 3310, shape: [3, 24, 1, 1])
    static let ownership = Layer(weights: 969728, bias: 3204, shape: [24, 48, 1, 1])
    static let owners = Layer(weights: 7091, bias: 3174, shape: [5, 24, 1, 1])
    static let summary = Layer(weights: 866768, bias: 6442, shape: [128, 176])
    static let pieces = Layer(weights: 956896, bias: 6966, shape: [21, 128])
    static let values = Layer(weights: 967664, bias: 7062, shape: [4, 128])
  }
#endif
