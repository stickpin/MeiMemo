import SwiftUI

/// Shown instead of the notes while they are locked.
struct LockView: View {
    let model: AppModel
    @State private var password = ""
    @State private var error: String?
    @State private var working = false
    // Redraws the icon below when the appearance changes.
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: AppIcon.image)
                .resizable()
                .frame(width: 96, height: 96)
                .id(colorScheme)
            Text("MeiMemo is locked")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(Theme.primaryText))
            HStack(spacing: 8) {
                PasswordField(placeholder: "Password", text: $password, onSubmit: unlock, focusOnAppear: true)
                    .frame(width: 240)
                Button("Unlock") { commitFieldsThen(unlock) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working)
            }
            if model.lock.touchIDEnabled, LockController.biometryAvailable {
                Button {
                    Task { await model.unlockWithTouchID() }
                } label: {
                    Label("Unlock with Touch ID", systemImage: "touchid")
                }
                .buttonStyle(.link)
            }
            Text(error ?? " ")
                .font(.callout)
                .foregroundStyle(.red)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(Theme.editorBackground))
        .onAppear {
            if model.lock.touchIDEnabled, LockController.biometryAvailable {
                Task { await model.unlockWithTouchID() }
            }
        }
    }

    private func unlock() {
        guard !password.isEmpty else { error = "Enter your password."; return }
        working = true
        defer { working = false }
        do {
            try model.unlock(password: password)
            password = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
            password = ""
        }
    }
}
