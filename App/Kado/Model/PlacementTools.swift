enum PlacementTool: Hashable {
  case cancel, locate, adjust, selected, reveal, hurry, confirm, rotate, flip

  static func row(
    thumb: ThumbSide, previewing: Bool, planning: Bool, offscreen: Bool
  ) -> [Self] {
    let tools: [Self]
    if !previewing {
      tools = [.cancel, .locate, .selected, .rotate, .flip]
    } else if planning {
      tools = [.cancel, offscreen ? .reveal : .hurry, .selected, .rotate, .flip]
    } else {
      tools = [
        .cancel, .locate, .adjust, .selected, offscreen ? .reveal : .confirm, .rotate, .flip,
      ]
    }
    return thumb == .right ? tools : tools.reversed()
  }
}
