import Foundation
import KadoRules

enum Words {
  static let planningHelp = String(
    localized:
      "While an opponent thinks, you can line up your next move. Confirm it on your turn if the space is still open."
  )
  static let thinkingHelp = String(
    localized:
      "Faint pieces show moves the computer is considering. Tap the board with no piece selected to speed things up."
  )
  static let fullHaptics = String(localized: "Full")
  static let subtleHaptics = String(localized: "Subtle")
  static let off = String(localized: "Off")
  static let planPrompt = String(localized: "Plan your next move")
  static let planning = String(localized: "Planned")
  static let planRelease = String(localized: "Release to plan")
  static let planBlocked = String(localized: "That space was taken")
  static let planReady = String(localized: "Your turn. Place or adjust your plan.")
  static let planHint = String(
    localized: "Choose a piece to plan a move. You can place it on your turn.")
  static let planCycle = String(localized: "Swipe up or down to plan a move. Confirm on your turn.")
  static let hurry = String(localized: "Hurry this round")
  static let hurryHint = String(localized: "Tap the board to speed up the other turns.")
  static let otherMoves = String(localized: "Other moves")
  static let zeroDelta = String(localized: "±0")
  static let unchanged = String(localized: "No change")
  static let dragPrompt = String(localized: "Drag onto the board")
  static let seatCycle = String(localized: "Upcoming colors")
  static let lastMove = String(localized: "Last move")
  static let reviewBoard = String(localized: "View board")
  static let notMeasured = String(
    localized: "Not measured. Fewer than 8 eligible moves were analyzed.")
  static let resignResult = String(localized: "Fourth by resignation")
  static let jointThird = String(localized: "Tied for third")
  static let jointSecond = String(localized: "Tied for second")
  static let jointFirst = String(localized: "Tied for first")
  static let boardHint = String(localized: "Explore the board or choose a piece.")
  static let noTurns = String(localized: "No moves yet")
  static func choices(_ number: Int) -> String { String(localized: "Legal positions · \(number)") }
  static let tryHere = String(localized: "Preview here")
  static func column(_ number: Int) -> String { String(localized: "Column \(number)") }
  static func row(_ number: Int) -> String { String(localized: "Row \(number)") }
  static let neighbors = String(localized: "Surrounding squares")
  static let connects = String(localized: "Connects to your pieces at")
  static let openCorner = String(localized: "Open corner for your piece")
  static let empty = String(localized: "Empty")
  static let explore = String(localized: "Explore the board")
  static let squares = String(localized: "Squares")
  static let turns = String(localized: "Moves")
  static let players = String(localized: "Players")
  static func moveNumber(_ number: Int) -> String { String(localized: "Move \(number)") }
  static let recentTurns = String(localized: "Recent opponent moves")
  static let sharedRivalHelp = String(localized: "The star marks your rival for this game.")
  static let rivalHelp = String(localized: "The star marks your strongest opponent.")
  static let headerLegend = String(
    localized: "The bar fills as you cover squares. The number shows pieces left.")
  static let showDetails = String(localized: "Show game details")
  static let details = String(localized: "Game details")
  static func remaining(_ number: Int) -> String { String(localized: "\(number) left") }
  static let allShort = String(localized: "All in")
  static let outShort = String(localized: "Out")
  static let usedAll = String(localized: "All pieces placed!")
  static let zoomHelp = String(localized: "Pinch to zoom. Drag to move around the enlarged board.")
  static let scopeHelp = String(
    localized: "Browse possible moves, starting with the current orientation.")
  static let flipHelp = String(localized: "Flip the piece horizontally.")
  static let rotateHelp = String(localized: "Tap the selected piece to turn it clockwise.")
  static let tapHelp = String(
    localized: "Or tap a piece, then tap the board. Adjust its position and tap ✓ to place it.")
  static let dragHelp = String(
    localized: "Drag a piece onto the board. Lift your finger when you see a checkmark.")
  static let placingHelp = String(localized: "Moves and controls")
  static let scopePrompt = String(localized: "Find a legal position")
  static let releasePrompt = String(localized: "Release to place the piece")
  static let confirmPrompt = String(localized: "Tap ✓ to place the piece")
  static let tapPrompt = String(localized: "Tap the board to preview a move")
  static let dragStart = String(localized: "Drag a piece to the bottom left")
  static let flipToFit = String(localized: "Flip this piece, then rotate if needed")
  static let turnToFit = String(localized: "Rotate this piece to make it fit")
  static let firstUnavailable = String(localized: "This piece can’t start the game")
  static func candidateNumber(_ index: Int, _ count: Int) -> String {
    String(localized: "Position \(index) of \(count)")
  }
  static let zoom = String(localized: "Zoom in")
  static let turnedForFit = String(localized: "Orientation changed")
  static let nextPosition = String(localized: "Next position")
  static let offscreen = String(localized: "Bring the piece back before placing")
  static let returnToPreview = String(localized: "Show the whole piece")
  static let needsCorner = String(localized: "Touch one of your corners")
  static let blockedEdge = String(localized: "Your pieces can’t share an edge")
  static let outside = String(localized: "Keep the piece on the board")
  static let overlap = String(localized: "Overlaps another piece")
  static let supportAddress = "developertomokisun@gmail.com"
  static let contact = String(localized: "Contact")
  static let deletionBody = String(
    localized:
      "In Settings, Reset progress clears games, move evaluations, history, upcoming colors and recovery copies. Speed, haptics and hints stay as set. Delete the app to remove all local data."
  )
  static let retention = String(localized: "Keeping and deleting data")
  static let repairFailed = String(
    localized: "Couldn’t complete recovery. Try reading the original again.")
  static let retryFailed = String(
    localized: "Still unable to read the save. The original is unchanged.")
  static let recordData = String(localized: "Rating and placement history")
  static let gameData = String(localized: "Saved game")
  static let repair = String(localized: "Reset affected items")
  static let discardMatch = String(localized: "Discard this game")
  static let backupNotice = String(
    localized:
      "The original file will be backed up on this device. The following data will be removed from play."
  )
  static let recoverQuestion = String(localized: "Reset these items?")
  static let recoverBody = String(
    localized:
      "These items could not be read. Retry or reset only these items. Everything else will be kept."
  )
  static let recoverTitle = String(localized: "Recover your save")
  static let name = String(localized: "Kado")
  static let play = String(localized: "Play")
  static let resume = String(localized: "Resume")
  static let again = String(localized: "Play again")
  static let home = String(localized: "Home")
  static let instructions = String(localized: "How to play")
  static let settings = String(localized: "Settings")
  static let close = String(localized: "Close")
  static let done = String(localized: "Done")
  static let cancel = String(localized: "Cancel")
  static let menu = String(localized: "Game menu")
  static let resign = String(localized: "Resign")
  static let resignTitle = String(localized: "Resign this game?")
  static let resignBody = String(localized: "You’ll finish in fourth place.")
  static let resigned = String(localized: "Resigned")
  static let you = String(localized: "You")
  static let yourTurn = String(localized: "Your turn")
  static let thinking = String(localized: "Thinking")
  static let out = String(localized: "Out of moves")
  static let noMoves = String(localized: "You have no moves left")
  static let skip = String(localized: "Skip to results")
  static let rival = String(localized: "Rival")
  static let nextTable = String(localized: "Next opponents")
  static let thisTable = String(localized: "Current opponents")
  static let measuring = String(localized: "Measuring")
  static let rating = String(localized: "Rating")
  static let first = String(localized: "1st")
  static let second = String(localized: "2nd")
  static let third = String(localized: "3rd")
  static let fourth = String(localized: "4th")
  static let firstPlace = String(localized: "First place!")
  static let secondPlace = String(localized: "Second place")
  static let thirdPlace = String(localized: "Third place")
  static let fourthPlace = String(localized: "Fourth place")
  static let results = String(localized: "Results")
  static let allBonus = String(localized: "All pieces +15")
  static let lastBonus = String(localized: "Single square last +5")
  static let turn = String(localized: "Current turn")
  static let blue = String(localized: "Blue circle")
  static let yellow = String(localized: "Yellow diamond")
  static let red = String(localized: "Red triangle")
  static let green = String(localized: "Green square")
  static let board = String(localized: "Board")
  static let tray = String(localized: "Your pieces")
  static let choose = String(localized: "Choose a piece")
  static let place = String(localized: "Place piece")
  static let rotate = String(localized: "Rotate right")
  static let flip = String(localized: "Flip horizontally")
  static let adjust = String(localized: "Adjust position")
  static let up = String(localized: "Move up")
  static let down = String(localized: "Move down")
  static let left = String(localized: "Move left")
  static let right = String(localized: "Move right")
  static let valid = String(localized: "Can place here")
  static let invalid = String(localized: "Can’t place here")
  static let unavailable = String(localized: "No legal positions")
  static let cycle = String(localized: "Find a position")
  static let cycleHint = String(
    localized: "Swipe up or down to browse legal positions. Confirm with Place piece.")
  static let selectHint = String(
    localized: "Select a piece, then adjust its position on the board.")
  static let selected = String(localized: "Selected piece")
  static let startHint = String(localized: "Cover the bottom-left corner")
  static let cornerHint = String(localized: "Join your pieces at a corner")
  static let edgeHint = String(localized: "Keep your pieces’ edges apart")
  static let zoomReset = String(localized: "Reset zoom")
  static let single = String(localized: "Single square")
  static let domino = String(localized: "Domino")
  static let speed = String(localized: "Computer speed")
  static let normal = String(localized: "Normal")
  static let fast = String(localized: "Fast")
  static let haptics = String(localized: "Haptics")
  static let hints = String(localized: "Placement hints")
  static let hintsBody = String(localized: "Show open corners and dim pieces that can’t be placed.")
  static let reset = String(localized: "Reset progress")
  static let resetTitle = String(localized: "Reset progress?")
  static let resetBody = String(
    localized:
      "Delete your rating, history, games and recovery copies? Settings will be kept. This cannot be undone."
  )
  static let privacy = String(localized: "Privacy policy")
  static let version = String(localized: "Version")
  static let local = String(localized: "On this device")
  static let localBody = String(
    localized:
      "Kado stores games, move evaluations, ratings, placements, streaks, upcoming colors, tips and settings on this device. No account is needed."
  )
  static let offline = String(localized: "Offline play")
  static let offlineBody = String(
    localized:
      "Kado works offline. It collects no personal data, sends no game data to a server and uses no tracking, ads or analytics."
  )
  static let lessonStart = String(localized: "Start in your corner")
  static let startBody = String(
    localized:
      "Your first piece must cover the bottom-left square. Colors change each game. Blue starts, followed by yellow, red and green."
  )
  static let lessonCorner = String(localized: "Connect at a corner")
  static let cornerBody = String(
    localized: "From your second turn on, touch a corner of one of your own pieces.")
  static let lessonEdge = String(localized: "No shared edges")
  static let edgeBody = String(
    localized: "Pieces of your color can’t share an edge, even if their corners touch too.")
  static let lessonOthers = String(localized: "Other colors can touch")
  static let othersBody = String(
    localized:
      "You can touch any side or corner of another color. Stay on the board and never overlap a piece."
  )
  static let lessonScore = String(localized: "Scoring")
  static let scoreBody = String(
    localized:
      "When no one can play, lose 1 point per unused square. Place all 21 pieces for 15 points, or 20 if the single square goes last. Highest score wins. Ties share a place."
  )
  static let retry = String(localized: "Try again")
  static let loadError = String(localized: "Couldn’t open the saved game.")
  static let saveError = String(localized: "Couldn’t save your progress.")
  static let moveError = String(localized: "The computer couldn’t finish its turn.")
  static let ratingChange = String(localized: "Rating change")
  static func progress(_ played: Int, _ total: Int) -> String {
    String(localized: "\(played)/\(total)")
  }

  static let levelUnit = String(localized: "Lv")
  static func level(_ number: Int) -> String { String(localized: "Lv \(number)") }
  static func rowColumn(_ row: Int, _ column: Int) -> String {
    String(localized: "Row \(row), column \(column)")
  }
  static func size(_ width: Int, _ height: Int) -> String {
    String(localized: "\(width) wide, \(height) high")
  }
  static func shape(_ letter: String, _ count: Int) -> String {
    String(localized: "\(letter) piece, \(count) squares")
  }
  static func points(_ number: Int) -> String { String(localized: "\(number) points") }
  static func squaresLeft(_ number: Int) -> String { String(localized: "\(number) squares left") }
  static func piecesLeft(_ number: Int) -> String { String(localized: "\(number) pieces left") }
  static func games(_ number: Int) -> String { String(localized: "\(number) games") }
  static func times(_ number: Int) -> String { String(localized: "\(number) times") }

  static func instruction(for fit: PlayOptions.Fit) -> String? {
    switch fit {
    case .ready: nil
    case .turn: turnToFit
    case .reflect: flipToFit
    case .cannotStart: firstUnavailable
    case .unavailable: unavailable
    }
  }

  static func reason(_ violation: RuleViolation) -> String {
    switch violation {
    case .overlap: overlap
    case .outOfBounds: outside
    case .sharesEdge: blockedEdge
    case .missingCorner: needsCorner
    case .mustCoverStart: startHint
    case .gameOver, .pieceAlreadyUsed: unavailable
    }
  }

  static func rank(_ place: Place) -> String {
    switch place {
    case .first: first
    case .second: second
    case .third: third
    case .fourth: fourth
    }
  }

  static func heading(_ place: Place, shared: Bool = false) -> String {
    switch place {
    case .first: shared ? jointFirst : firstPlace
    case .second: shared ? jointSecond : secondPlace
    case .third: shared ? jointThird : thirdPlace
    case .fourth: fourthPlace
    }
  }

  static func label(_ player: Player) -> String {
    switch player {
    case .blue: blue
    case .yellow: yellow
    case .red: red
    case .green: green
    }
  }

  static func label(_ piece: Piece) -> String {
    switch piece {
    case .monomino: single
    case .domino: domino
    default: shape(String(describing: piece).prefix(1).uppercased(), piece.size)
    }
  }

  static func label(_ step: Step) -> String {
    switch step {
    case .left: left
    case .right: right
    case .up: up
    case .down: down
    }
  }
}
