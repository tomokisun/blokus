import KadoRules
import SwiftUI

struct GameView: View {
  let model: GameModel
  let match: Match
  @State private var draft: PlacementModel
  @State private var menu = false
  @Namespace private var inspector
  @State private var details: DetailDestination?
  @State private var confirming = false
  @State private var animatedFrom: Int
  @State private var entered: Bool
  @State private var litCorners: Int
  @State private var entry: BoardEntry?
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.reduceGameMotion) private var reduceMotion

  init(model: GameModel, match: Match) {
    self.model = model
    self.match = match
    _draft = State(initialValue: model.draft)
    _animatedFrom = State(initialValue: match.history.count)
    let opening = model.page == .game ? model.entrance : nil
    _entry = State(initialValue: opening)
    _entered = State(initialValue: opening == nil)
    _litCorners = State(initialValue: opening?.lightsCorners == true ? 0 : 4)
  }

  var body: some View {
    GeometryReader { proxy in
      let layout = PlayLayout(size: proxy.size, expanded: typeSize.isAccessibilitySize)
      let boardOnly = model.page == .result
      VStack(spacing: layout.gap) {
        if !boardOnly {
          PlayersHeader(
            model: model, live: match, speed: model.preferences.speed, compact: layout.width < 370,
            inspector: inspector,
            details: { player in
              model.haptics.play(.panel)
              details = .player(player)
            }
          ) {
            model.haptics.play(.panel)
            menu = true
          }
          .frame(height: layout.header)
          .rotation3DEffect(
            .degrees(
              reduceMotion ? 0 : model.clearing ? 89 : !entered && entry?.source == .again ? -89 : 0
            ), axis: (0, 1, 0)
          )
          .opacity(model.clearing || !entered ? 0 : 1)
          .animation(Motion.turn.animation(reduced: reduceMotion), value: model.clearing)
          .animation(Motion.travel.animation(reduced: reduceMotion), value: entered)
          .transition(.opacity.animation(Motion.dissolve.animation))
        }
        PlayBoard(
          match: match, draft: draft, side: layout.side, enabled: model.canPrepare,
          hints: model.preferences.hints, animatedFrom: animatedFrom,
          speed: model.preferences.speed, explore: { details = .squares }, model: model,
          litCorners: litCorners
        )
        .modifier(
          BoardGrowth(
            entry: entry, board: layout.board, screen: proxy.frame(in: .global), open: entered)
        )
        .zIndex(1)
        if !boardOnly {
          if let reason = match.skippableExit, typeSize >= .xxLarge {
            PlayoutNotice(model: model, reason: reason, stacked: true)
              .frame(height: layout.controls + layout.gap + layout.tray)
          } else {
            ActionStrip(model: model, match: match, draft: draft, layout: layout) {
              model.haptics.play(.panel)
              details = match.latestSoloMove.map { .move($0.id) } ?? .moves
            }
            .opacity(entered && !model.clearing ? 1 : 0)
            .transition(.opacity.animation(Motion.dissolve.animation))
            .animation(Motion.travel.animation(reduced: reduceMotion), value: entered)
            ZStack {
              if draft.adjusting, draft.preview != nil, model.canPrepare {
                NudgePad(draft: draft, position: match.board)
              } else {
                PieceTray(match: match, model: model, draft: draft, layout: layout)
              }
            }
            .frame(height: layout.tray)
            .animation(Motion.dissolve.animation, value: draft.adjusting)
            .offset(y: !entered && !reduceMotion ? 16 : 0)
            .opacity(entered && !model.clearing ? 1 : 0)
            .transition(.opacity.animation(Motion.dissolve.animation))
            .animation(Motion.travel.animation(reduced: reduceMotion), value: entered)
          }
        }
      }
      .frame(width: layout.width)
      .padding(.top, layout.top)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      .overlay(alignment: .topLeading) {
        DragLayer(draft: draft, layout: layout, position: match.board, reduced: reduceMotion)
      }
      .coordinateSpace(name: "playfield")
      .task { await arrive() }
      .task(id: draft.followingTouch) { await followEdges(layout: layout) }
      .task(id: draft.lift?.returning) {
        guard draft.lift?.returning == true else { return }
        let motion: Motion = reduceMotion ? .dissolve : .settle
        do { try await Task.sleep(for: motion.duration) } catch { return }
        draft.returned()
      }
      .task(id: scenePhase) {
        guard scenePhase == .active else { return }
        await Task.yield()
        if !Task.isCancelled { await preparePreview(layout) }
      }
    }
    .onChange(of: model.canPrepare) { _, allowed in
      if !allowed && draft.followingTouch { draft.cancel() }
    }
    .onChange(of: match.isHumanTurn) { _, ready in
      if ready, let plan = draft.preview, match.board.isLegal(plan) {
        AccessibilityNotification.Announcement(Words.planReady).post()
      }
    }
    .task(id: draft.reminder) {
      guard let notice = draft.reminder else { return }
      AccessibilityNotification.Announcement(Words.reason(notice.problem)).post()
      do { try await Task.sleep(until: notice.issued + Rhythm.reminder, clock: .continuous) } catch
      { return }
      draft.dismissReminder(notice)
    }
    .task(id: draft.blocked) {
      guard draft.blocked != nil else { return }
      AccessibilityNotification.Announcement(Words.planBlocked).post()
      do { try await Task.sleep(for: .milliseconds(Rhythm.planNotice)) } catch { return }
      draft.clearBlockedMove()
    }
    .onChange(of: match.history.last) { _, ply in
      guard let ply else { return }
      model.displayLanding(ply)
      if ply.player == match.human {
        withAnimation(reduceMotion ? nil : Motion.travel.animation) {
          draft.viewport = BoardViewport()
        }
      }
    }
    .onChange(of: menu || confirming || details != nil) { _, presented in model.setMenu(presented) }
    #if DEBUG
      .onChange(of: menu) { _, open in
        MotionTrace.current?.mark(open ? "menu-open" : "menu-close", .travel)
      }
      .onChange(of: confirming) { _, open in
        MotionTrace.current?.mark(open ? "confirmation-open" : "confirmation-close", .travel)
      }
      .onChange(of: draft.preview) { _, move in
        if let move, !match.contacts(at: move).isEmpty {
          MotionTrace.current?.mark(
            "contact", .magnet, detail: String(match.contacts(at: move).count))
        }
      }
    #endif
    .sheet(item: $details) { section in
      BoardDetails(match: match, draft: draft, destination: section)
        .expanding(
          from: section, in: inspector, reduced: reduceMotion || section.selectedPlayer == nil)
    }
    .confirmationDialog(Words.menu, isPresented: $menu) {
      Button(Words.home) { model.home() }
      if !match.board.isFinished {
        Button(Words.resign, role: .destructive) { confirming = true }
      }
      Button(Words.cancel, role: .cancel) {}
    }
    .sheet(isPresented: $confirming) {
      DestructiveConfirmation(
        title: Words.resignTitle, message: Words.resignBody,
        action: Words.resign, confirm: model.resign
      )
      .expanding(from: "game.menu", in: inspector, reduced: reduceMotion)
    }
  }

  private func arrive() async {
    guard !entered, let entry else { return }
    let start = ContinuousClock.now
    #if DEBUG
      MotionTrace.current?.mark("unfold", .travel, detail: String(describing: entry.source))
    #endif
    entered = true
    guard entry.lightsCorners else { return }
    model.haptics.play(.board)
    do {
      for index in 0..<4 {
        try await Task.sleep(
          until: start + .milliseconds(Rhythm.openingCorner(index)), clock: .continuous)
        #if DEBUG
          MotionTrace.current?.mark("corner", .lift, detail: String(index))
        #endif
        litCorners = index + 1
      }
      try await Task.sleep(until: start + .milliseconds(Rhythm.firstTurn), clock: .continuous)
      if model.humanTurn && model.match?.history.isEmpty == true { model.haptics.play(.yourTurn) }
    } catch { litCorners = 4 }
  }

  private func followEdges(layout: PlayLayout) async {
    guard draft.followingTouch, draft.viewport.scale > 1 else { return }
    let display = DisplayPulses()
    defer { display.stop() }
    for await elapsed in display.start() {
      guard draft.followingTouch, model.canPrepare, let live = model.match else { break }
      draft.followEdge(board: layout.board, position: live.board, elapsed: elapsed)
    }
  }

  private func preparePreview(_ layout: PlayLayout) async {
    #if DEBUG
      guard let move = model.previewMove, match.board.canPlace(move, for: match.human) else {
        return
      }
      defer { model.previewMove = nil }
      guard model.previewLifted else {
        draft.show(move, in: match.board)
        if model.runningScenario, model.humanTurn {
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          guard draft.preview == move, !draft.followingTouch, model.match?.id == match.id else {
            return
          }
          draft.submit(.confirm(side: layout.side), to: model)
        }
        return
      }
      let geometry = draft.geometry(side: layout.side)
      let contact = geometry.touchForPreview(of: move)
      let finger = CGPoint(x: layout.board.minX + contact.x, y: layout.board.minY + contact.y)
      draft.drag(
        facing: move.orientation, source: .zero, finger: finger, board: layout.board,
        position: match.board)
    #endif
  }
}

private struct DragLayer: View {
  let draft: PlacementModel
  let layout: PlayLayout
  let position: Position
  let reduced: Bool
  @State private var raised = false

  var body: some View {
    if let lift = draft.lift {
      let geometry = draft.geometry(side: layout.side)
      let center =
        draft.preview.map { move in
          let frame = geometry.viewport.frame(of: move, side: layout.side)
          return CGPoint(x: frame.midX, y: frame.midY)
        } ?? geometry.liftedCenter(at: draft.trace.point, facing: lift.facing)
      let location = CGPoint(x: layout.board.minX + center.x, y: layout.board.minY + center.y)
      let legal = draft.preview.map { position.canPlace($0, for: draft.human) }
      let returning = lift.returning
      let target = layout.unit(for: lift.facing, in: layout.slot(for: lift.facing.piece).size)
      let travel: Motion = returning ? .settle : .magnet
      PieceTile(orientation: lift.facing, player: draft.human, unit: geometry.unit)
        .shadow(
          color: .black.opacity(returning ? 0.05 : 0.23), radius: returning ? 2 : 7,
          y: returning ? 1 : 6
        )
        .scaleEffect(reduced ? 1 : returning ? target / geometry.unit : raised ? 1 : 0.67)
        .opacity(returning && reduced ? 0 : legal == nil ? 1 : legal == true ? 0.61 : 0.18)
        .animation(Motion.dissolve.animation, value: legal)
        .animation(Motion.lift.animation(reduced: reduced), value: raised)
        .position(returning && !reduced ? lift.source : location)
        .animation(reduced ? nil : travel.animation, value: draft.preview?.origin)
        .animation(Motion.settle.animation(reduced: reduced), value: returning)
        .onAppear { raised = true }
        .onDisappear { raised = false }
        .allowsHitTesting(false)
    }
  }
}
