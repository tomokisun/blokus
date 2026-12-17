import SwiftUI

@main
struct KadoApp: App {
  @State private var model: GameModel

  init() {
    #if DEBUG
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
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ZStack {
      Palette.paper.ignoresSafeArea()
      if model.page == .home {
        HomeView(model: model).transition(.opacity)
      } else if let match = model.match {
        GameView(model: model, match: match)
          .id(match.seed)
          .accessibilityHidden(model.page == .result)
          .allowsHitTesting(model.page == .game)
        if model.page == .result, let finish = match.finish {
          ResultView(model: model, match: match, finish: finish)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
      }
    }
    .fontDesign(.rounded)
    .foregroundStyle(Palette.ink)
    .tint(Palette.tint)
    .animation(reduceMotion ? nil : .slide, value: model.page)
    .sheet(item: $model.panel) { panel in PanelView(panel: panel, model: model) }
    .onChange(of: scenePhase, initial: true) { _, phase in model.setActive(phase == .active) }
    .alert(failureMessage, isPresented: Binding(get: { model.failure != nil }, set: { _ in })) {
      Button(Words.retry) { model.retry() }
      if model.failure == .load {
        Button(Words.reset, role: .destructive) { model.resetProgress() }
      }
    }
  }

  private var failureMessage: String {
    switch model.failure {
    case .load: Words.loadError
    case .save: Words.saveError
    case .computer: Words.moveError
    case nil: ""
    }
  }
}
