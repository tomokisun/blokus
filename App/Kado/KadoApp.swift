import SwiftUI

@main
struct KadoApp: App {
  @State private var model: GameModel

  init() {
    #if DEBUG
      NeuralTrace.record("launch")
      MotionTrace.current?.mark("launch")
      _model = State(initialValue: GameModel.launch(arguments: ProcessInfo.processInfo.arguments))
    #else
      _model = State(initialValue: GameModel())
    #endif
  }

  var body: some Scene {
    WindowGroup { RootView(model: model) }
  }
}

private struct RootView: View {
  @Bindable var model: GameModel
  @Namespace private var shortcuts
  @State private var artwork = BoardArtwork()
  @Environment(\.reduceGameMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ZStack {
      Palette.paper.ignoresSafeArea().zIndex(-1)
      if let failure = model.failure {
        RecoveryView(model: model, failure: failure)
      } else if model.page == .home {
        HomeView(model: model, shortcuts: shortcuts)
          .transition(.opacity.animation(Motion.dissolve.animation))
      } else if let match = model.match, model.page == .finalBoard {
        FinalBoardView(match: match, haptics: model.haptics, finish: model.returnToResult)
          .transition(.opacity)
      } else if let match = model.match {
        ZStack {
          GameView(model: model, match: match)
            .id(match.id)
            .id(reduceMotion && model.page == .result)
            .transition(reduceMotion ? .opacity : .identity)
        }
        .transition(.asymmetric(insertion: .identity, removal: .opacity))
        .accessibilityHidden(model.page == .result)
        .allowsHitTesting(model.page == .game)
        if model.page == .result, !model.clearing, let finish = match.finish {
          ResultView(model: model, match: match, finish: finish)
            .resultTransition(reduced: reduceMotion)
            .zIndex(2)
        }
      }
    }
    #if DEBUG
      .onAppear { MotionTrace.current?.attach() }
      .onChange(of: model.panel) { _, panel in
        MotionTrace.current?.mark("sheet", .travel, detail: panel?.rawValue ?? "closed")
      }
      .onChange(of: scenePhase) { _, phase in MotionTrace.current?.running(phase == .active) }
      .onChange(of: model.humanTurn, initial: true) { _, ready in
        if ready, let current = model.match {
          MotionTrace.current?.mark("input", detail: String(current.history.count))
          NeuralTrace.record("input ready seat=\(current.human) moves=\(current.history.count)")
        }
      }
      .onChange(of: model.page, initial: true) { _, page in
        MotionTrace.current?.mark("screen", .travel, detail: String(describing: page))
        NeuralTrace.record("screen=\(page) humanTurn=\(model.humanTurn)")
      }
    #endif
    .environment(artwork)
    .onChange(of: model.match?.id) { artwork.clear() }
    .onReceive(
      NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
    ) { _ in
      artwork.clear()
    }
    .onAppear { model.syncHaptics() }
    .task(id: scenePhase == .background, priority: .utility) {
      if scenePhase != .background { await ComputerEngine.prepare() }
    }
    .fontDesign(.rounded)
    .foregroundStyle(Palette.ink)
    .tint(Palette.primaryText)
    .animation(Motion.travel.animation(reduced: reduceMotion), value: model.page)
    .animation(Motion.lift.animation(reduced: reduceMotion), value: model.clearing)
    .sheet(item: $model.practiceSetup) { setup in
      PracticeView(setup: setup, model: model)
        .expanding(from: "home.practice", in: shortcuts, reduced: reduceMotion)
    }
    .sheet(item: $model.panel) { panel in
      PanelView(panel: panel, model: model)
        .expanding(from: panel, in: shortcuts, reduced: reduceMotion || panel == .privacy)
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      if phase == .background { ComputerEngine.suspend() }
      model.setActive(phase == .active)
    }
  }
}
