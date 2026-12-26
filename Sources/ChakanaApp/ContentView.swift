import AFPClient
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var focus: AppModel.Side?

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                PaneView(pane: model.left, side: .left, focus: $focus)
                PaneView(pane: model.right, side: .right, focus: $focus)
            }
            if let job = model.job {
                Divider()
                CopyProgressView(job: job)
            }
            Divider()
            FunctionKeyBar()
        }
        .onChange(of: focus) { _, side in
            if let side { model.active = side }
        }
        .onAppear {
            focus = .left
            Task { await model.left.reload() }
            model.connectAtLaunch()
        }
        .sheet(isPresented: $model.showConnect) { ConnectView() }
        .sheet(item: $model.pendingCopy) { CopyConfirmView(pending: $0) }
        .sheet(item: $model.newFolderSide) { NewFolderView(side: $0) }
        .sheet(item: $model.pendingRename) { RenameView(pending: $0) }
        .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        }
    }
}

extension AppModel.Side: Identifiable {
    var id: Self { self }
}

struct PaneView: View {
    @ObservedObject var pane: PaneModel
    let side: AppModel.Side
    var focus: FocusState<AppModel.Side?>.Binding
    @EnvironmentObject private var model: AppModel

    private var isActive: Bool { model.active == side }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if pane.kind == .remote && pane.connection == nil {
                notConnected
            } else {
                table
            }
            Divider()
            footer
        }
        .frame(minWidth: 380)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: pane.kind == .local ? "laptopcomputer" : "externaldrive.connected.to.line.below")
            Text(pane.title)
                .lineLimit(1)
                .truncationMode(.head)
                .help(pane.title)
            Spacer()
            if pane.isLoading { ProgressView().controlSize(.small) }
            if let connection = pane.connection {
                if connection.volumeNames.count > 1 {
                    Picker("", selection: Binding(get: { pane.volumeName ?? "" },
                                                  set: { name in Task { await pane.selectVolume(name) } })) {
                        ForEach(connection.volumeNames, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Button(localized("Disconnect", es: "Desconectar")) { model.disconnect() }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
    }

    private var table: some View {
        Table(pane.items, selection: $pane.selection, sortOrder: $pane.sortOrder) {
            TableColumn(localized("Name", es: "Nombre"), value: \.name, comparator: .localizedStandard) { item in
                Label(item.name, systemImage: item.isParent ? "arrow.turn.left.up"
                                            : item.isDirectory ? "folder" : "doc")
            }
            TableColumn(localized("Size", es: "Tamaño"), value: \.size) { item in
                Text(item.isDirectory ? "<DIR>" : formatBytes(item.size))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90, max: 130)
            TableColumn(localized("Modified", es: "Modificado"), value: \.dateSortKey) { item in
                Text(item.modified?.formatted(date: .numeric, time: .shortened) ?? "")
                    .monospacedDigit()
            }
            .width(min: 110, ideal: 140, max: 200)
        }
        .focused(focus, equals: side)
        .contextMenu(forSelectionType: FileItem.ID.self) { _ in
            EmptyView()
        } primaryAction: { ids in
            guard let id = ids.first, let item = pane.items.first(where: { $0.id == id }) else { return }
            Task { await pane.open(item) }
        }
        .onKeyPress(.return) {
            guard pane.selection.count == 1, let item = pane.items.first(where: { pane.selection.contains($0.id) }) else {
                return .ignored
            }
            Task { await pane.open(item) }
            return .handled
        }
        .onKeyPress(.delete) {
            // Backspace goes up a folder, as in Total Commander. It never deletes anything.
            Task { await pane.goUp() }
            return .handled
        }
        .overlay(alignment: .bottom) {
            if let message = pane.errorMessage {
                Text(message)
                    .font(.callout)
                    .padding(8)
                    .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(.white)
                    .padding()
            }
        }
    }

    private var notConnected: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(localized("Not connected to a Time Capsule", es: "Sin conexión con un Time Capsule"))
                .foregroundStyle(.secondary)
            Button(localized("Connect…", es: "Conectar…")) { model.showConnect = true }
                .keyboardShortcut("k", modifiers: .command)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        let selected = pane.selectedItems
        let bytes = selected.reduce(UInt64(0)) { $0 + $1.size }
        let total = pane.items.filter { !$0.isParent }.count
        return HStack {
            Text(localized("\(selected.count) of \(total) selected, \(formatBytes(bytes))",
                           es: "\(selected.count) de \(total) seleccionados, \(formatBytes(bytes))"))
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}

struct FunctionKeyBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 1) {
            key("F5", localized("Copy", es: "Copiar")) { model.prepareCopy() }
            key("⇧F6", localized("Rename", es: "Renombrar")) { model.prepareRename() }
            key("F7", localized("New Folder", es: "Nueva carpeta")) { model.prepareNewFolder() }
            key("⌘R", localized("Refresh", es: "Actualizar")) { model.refreshBoth() }
            key("⌘K", localized("Connect", es: "Conectar")) { model.showConnect = true }
            key("⇥", localized("Switch Pane", es: "Cambiar panel")) { model.active = model.other(model.active) }
        }
        .padding(4)
    }

    private func key(_ shortcut: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(shortcut).bold().monospaced()
                Text(title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .focusable(false)
    }
}
