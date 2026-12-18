import SwiftUI
import AppKit

/// Layout "A2.1": the editor on the left, the note list on the right, no sidebar.
struct MainView: View {
    @Bindable var model: AppModel
    @AppStorage("listWidth") private var listWidth: Double = 340

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(model: model)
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
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 760, minHeight: 420)
        .background(Color(Theme.editorBackground))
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

    var body: some View {
        HStack(spacing: 12) {
            Text("MeiMemo")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(Theme.primaryText))
            Label("Local only · iCloud sync coming", systemImage: "icloud.slash")
                .font(.system(size: 11))
                .foregroundStyle(Color(Theme.secondaryText))
                .help("iCloud sync arrives in a later version. Notes are stored on this Mac.")
            Spacer()
            Button {
                model.newNote()
            } label: {
                Label("New Note", systemImage: "square.and.pencil")
            }
            .buttonStyle(TitleBarButtonStyle())
            .help("New note (⌘N)")
            Button {} label: {
                Image(systemName: "lock.open")
            }
            .buttonStyle(TitleBarButtonStyle())
            .disabled(true)
            .help("Lock with password and Touch ID: coming soon")
        }
        .padding(.leading, 84)   // room for the window buttons
        .padding(.trailing, 12)
        .frame(height: 38)
        .background(Color(Theme.titleBar))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(Theme.divider)).frame(height: 1) }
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
    @AppStorage(SettingsKey.fontName) private var fontName = EditorFont.defaultName
    @AppStorage(SettingsKey.fontSize) private var fontSize = EditorFont.defaultSize

    var body: some View {
        HStack(spacing: 18) {
            if model.current != nil {
                Text("Line \(model.cursor.line), Column \(model.cursor.column)")
            }
            Spacer()
            Text("\(EditorFont.font(name: fontName, size: fontSize).familyName ?? fontName) \(fontSize.formatted())")
            Text("Plain Text")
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
