import SwiftUI

/// Keep short choices close to their request. When the row won't fit, show a readable list in a sheet.
struct CardChoices: View {
    let title: String
    let actions: [RichCard.Action]
    let primary: RichCard.Action?
    let choose: (RichCard.Action) -> Void
    var alternative: (() -> Void)? = nil
    @State private var expanded = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { choices(fullWidth: false) }
                .fixedSize(horizontal: true, vertical: false)
            DecisionChoiceButton(title: "Choose an option", primary: true) { expanded = true }
        }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(title).font(.system(size: scaled(20), weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        choices(fullWidth: true)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Theme.background)
                .foregroundStyle(Theme.primary)
                .navigationTitle("Choose an option")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { expanded = false } } }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private func choices(fullWidth: Bool) -> some View {
        ForEach(actions, id: \.self) { action in
            DecisionChoiceButton(title: action.label, primary: action == primary || action.style == "option", fullWidth: fullWidth) {
                expanded = false
                choose(action)
            }
        }
        if let alternative {
            DecisionChoiceButton(title: "Something else", primary: false, fullWidth: fullWidth) {
                expanded = false
                alternative()
            }
        }
    }
}

struct DecisionChoiceButton: View {
    let title: String
    let primary: Bool
    var fullWidth = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: scaled(15), weight: .semibold))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(primary ? Theme.pillText : Theme.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44, alignment: .leading)
                .background(primary ? Theme.pill : Theme.fill, in: RoundedRectangle(cornerRadius: 22))
                .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.pressable)
    }
}

/// Direct dismissal, with an optional confirmation shared by every decision surface.
struct RequestDismissButton: View {
    let dismiss: () -> Void
    @AppStorage(Decisions.confirmDismissalKey) private var confirmDismissal = true
    @State private var confirming = false

    var body: some View {
        Button {
            Haptics.tap()
            if confirmDismissal { confirming = true } else { dismiss() }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: scaled(16), weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss: not needed")
        .help("Mark as not needed")
        .confirmationDialog("Mark this request as not needed?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Mark as not needed", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It will leave Waiting on You on all your devices.")
        }
    }
}
