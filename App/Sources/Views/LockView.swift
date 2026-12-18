import SwiftUI

/// Shown instead of the notes while they are locked.
struct LockView: View {
    let model: AppModel
    @State private var password = ""
    @State private var error: String?
    @State private var working = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("MeiMemo is locked")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(Theme.primaryText))
            HStack(spacing: 8) {
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .focused($focused)
                    .onSubmit(unlock)
                Button("Unlock", action: unlock)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty || working)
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
            focused = true
            if model.lock.touchIDEnabled, LockController.biometryAvailable {
                Task { await model.unlockWithTouchID() }
            }
        }
    }

    private func unlock() {
        guard !password.isEmpty else { return }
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
