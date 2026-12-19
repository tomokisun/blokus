import SwiftUI

struct RecoveryView: View {
  let model: GameModel
  let failure: SessionFailure
  @State private var confirming = false

  var body: some View {
    ScrollView {
      VStack(spacing: 20) {
        Emblem(side: 76).padding(.top, 32)
        Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
        if let issue = model.recovery {
          Text(Words.recoverBody).foregroundStyle(Palette.muted)
          Text(issue.items).font(.headline).frame(maxWidth: .infinity)
            .padding().background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityIdentifier("recovery.parts")
        }
        if let note = model.recoveryNote {
          Text(note).foregroundStyle(Palette.muted).accessibilityIdentifier("recovery.notice")
        }
        PrimaryButton(title: Words.retry, symbol: "arrow.clockwise") { model.retry() }
          .accessibilityIdentifier("recovery.retry")
        if let issue = model.recovery {
          Button(issue.action, role: .destructive) { confirming = true }
            .font(.headline).foregroundStyle(Palette.warning)
            .frame(minHeight: 44)
            .accessibilityIdentifier("recovery.repair")
            .sheet(isPresented: $confirming) {
              DestructiveConfirmation(
                title: Words.recoverQuestion,
                message: [Words.backupNotice, issue.items].joined(separator: "\n\n"),
                action: issue.action, confirm: model.repairSave)
            }
        } else if failure == .computer {
          Button(Words.home) { model.leaveAfterComputerError() }
        }
      }
      .multilineTextAlignment(.center)
      .padding(24)
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private var title: String {
    switch failure {
    case .load: model.recovery == nil ? Words.loadError : Words.recoverTitle
    case .save, .reset: Words.saveError
    case .computer: Words.moveError
    }
  }
}

extension Recovery {
  fileprivate var items: String {
    Part.allCases.filter(damaged.contains).map { part in
      switch part {
      case .profile: Words.recordData
      case .seatCycle: Words.seatCycle
      case .preferences: Words.settings
      case .match: Words.gameData
      case .orientations: Words.orientations
      case .hand: Words.draggingHand
      case .lift: Words.dragHeight
      case .tempo: Words.playingTempo
      case .guidance: Words.reminders
      }
    }.joined(separator: "\n")
  }
  fileprivate var action: String { damaged == [.match] ? Words.discardMatch : Words.repair }
}
