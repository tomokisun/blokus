import SwiftUI

struct DestructiveConfirmation: View {
  let title: String
  let message: String
  let action: String
  let confirm: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  @State private var height: CGFloat = 280

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        Text(title).font(.title2.bold())
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("confirmation.title")
        Text(message).font(.body)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("confirmation.body")
        Button(role: .destructive) {
          dismiss()
          confirm()
        } label: {
          Text(action)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.destructive)
        .accessibilityIdentifier("confirmation.accept")
        Button(role: .cancel) {
          dismiss()
        } label: {
          Text(Words.cancel)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier("confirmation.cancel")
      }
      .font(.headline)
      .fontDesign(.rounded)
      .foregroundStyle(Palette.ink)
      .multilineTextAlignment(.center)
      .controlSize(.large)
      .padding(.horizontal, 24)
      .padding(.top, 32)
      .padding(.bottom, 24)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        height = $0
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .presentationDetents(size.isAccessibilitySize ? [.large] : [.height(height)])
    .presentationDragIndicator(.visible)
    .presentationBackground(Palette.paper)
  }
}
