import SwiftUI
import AppKit

/// Layout "A2.1": the editor on the left, the note list on the right, no sidebar.
struct MainView: View {
    @Bindable var model: AppModel
    @AppStorage("listWidth") private var listWidth: Double = 340

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(model: model)
            if model.isLocked {
                LockView(model: model)
            } else {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    EditorPane(model: model)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    SplitHandle(width: $listWidth, maxWidth: max(260, geo.size.width - 380))
                    NoteListPane(model: model)
                        .frame(width: min(max(listWidth, 260), max(260, geo.size.width - 380)))
                        .frame(maxHeight: .infinity)
                }
            }
            StatusBar(model: model)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 760, minHeight: 420)
        .background(Color(Theme.editorBackground))
        .background(WindowFrameKeeper())
        #if DEBUG
        .task { await DebugSnapshot.runIfRequested(model: model) }
        #endif
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.clearError() } })) {
            Button("OK") { model.clearError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct TitleBar: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 12) {
            Text("MeiMemo")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(Theme.primaryText))
            SyncBadge(model: model)
            Spacer()
            if !model.isLocked {
                Button {
                    model.newNote()
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                }
                .buttonStyle(TitleBarButtonStyle())
                .help("New note (⌘N)")
            }
            Button {
                if model.lock.hasPassword {
                    model.lockNow()
                } else {
                    UserDefaults.standard.set("security", forKey: "settingsTab")
                    openSettings()
                }
            } label: {
                Image(systemName: model.isLocked ? "lock.fill" : "lock.open")
            }
            .buttonStyle(TitleBarButtonStyle())
            .disabled(model.isLocked)
            .help(model.lock.hasPassword ? "Lock now (⌃⌘L)" : "Protect your notes with a password…")
        }
        .padding(.leading, 84)   // room for the window buttons
        .padding(.trailing, 12)
        .frame(height: 38)
        .background(Color(Theme.titleBar))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Theme.divider)).frame(height: 1) }
    }
}

struct SyncBadge: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let status = model.sync.status
        let icon: String = switch status {
        case .off: "icloud.slash"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .idle: "checkmark.icloud"
        case .unavailable, .failed, .needsPassword: "exclamationmark.icloud"
        }
        Button {
            UserDefaults.standard.set("sync", forKey: "settingsTab")
            openSettings()
        } label: {
            Label(model.isLocked ? "Locked" : model.sync.statusText, systemImage: model.isLocked ? "lock" : icon)
                .font(.system(size: 11))
                .foregroundStyle(Color(problem(status) ? Theme.matchLabel : Theme.secondaryText))
        }
        .buttonStyle(.plain)
        .help(helpText(status))
    }

    private func problem(_ s: SyncEngine.Status) -> Bool {
        switch s {
        case .unavailable, .failed, .needsPassword: true
        default: false
        }
    }

    private func helpText(_ s: SyncEngine.Status) -> String {
        switch s {
        case .off: "Notes are only on this Mac. Click to set up iCloud sync."
        case .unavailable(let why), .failed(let why): why
        case .needsPassword: "Enter the password of your notes in iCloud (Settings > Sync)."
        default: "Notes sync through iCloud Drive. Click for sync settings."
        }
    }
}

struct TitleBarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(Color(Theme.primaryText).opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.15 : 0.06)))
    }
}

struct StatusBar: View {
    let model: AppModel

    var body: some View {
        HStack {
            if model.current != nil {
                Text("Line \(model.cursor.line), Column \(model.cursor.column)")
            }
            Spacer()
        }
        .font(.system(size: 11))
        .foregroundStyle(Color(Theme.secondaryText))
        .padding(.horizontal, 12)
        .frame(height: 22)
        .background(Color(Theme.statusBar))
        .overlay(alignment: .top) { Rectangle().fill(Color(Theme.divider)).frame(height: 1) }
    }
}

/// The divider between editor and list; drag it to resize the list (the width is remembered).
struct SplitHandle: View {
    @Binding var width: Double
    let maxWidth: Double
    @State private var startWidth: Double?

    var body: some View {
        Rectangle()
            .fill(Color(Theme.divider))
            .frame(width: 1)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = startWidth ?? width
                    startWidth = start
                    width = min(max(start - value.translation.width, 260), min(620, maxWidth))
                }
                .onEnded { _ in startWidth = nil })
            .padding(.horizontal, -3)
    }
}
