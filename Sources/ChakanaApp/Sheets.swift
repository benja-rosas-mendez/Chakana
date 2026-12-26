import AFPClient
import SwiftUI

// Sheet state lives in small ObservableObjects instead of State wrapper: in the macOS 27 SDK, State wrapper
// is a macro whose plugin ships only with Xcode, so it does not build with the Command Line Tools.

@MainActor
final class ConnectForm: ObservableObject {
    @Published var host = ""
    @Published var user = "mac"
    @Published var password = ""
    @Published var remember = true
    @Published var isConnecting = false
    @Published var error: String?
}

@MainActor
final class RenameForm: ObservableObject {
    @Published var name = ""
    @Published var error: String?
}

/// A name the user typed for a new or renamed item: not empty, and no "/" or ":".
func isValidItemName(_ raw: String) -> Bool {
    let name = raw.trimmingCharacters(in: .whitespaces)
    return !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains(":")
}

@MainActor
final class NewFolderForm: ObservableObject {
    @Published var name = ""
    @Published var error: String?
}

struct ConnectView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = ConnectForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized("Connect to Time Capsule", es: "Conectar al Time Capsule")).font(.headline)
            Form {
                TextField(localized("Address", es: "Dirección"), text: $form.host, prompt: Text("192.0.2.10"))
                TextField(localized("User", es: "Usuario"), text: $form.user)
                SecureField(localized("Password", es: "Contraseña"), text: $form.password)
                Toggle(localized("Remember password in Keychain", es: "Recordar la contraseña en el Llavero"), isOn: $form.remember)
            }
            Text(localized("Sign-in uses SRP: your password never travels over the network. File contents are not encrypted, so use Chakana on your own network.",
                           es: "El acceso usa SRP: tu contraseña nunca viaja por la red. El contenido de los archivos no va cifrado, así que usa Chakana en tu propia red."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = form.error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            HStack {
                if form.isConnecting { ProgressView().controlSize(.small) }
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Connect", es: "Conectar")) { connect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(form.host.trimmingCharacters(in: .whitespaces).isEmpty || form.password.isEmpty || form.isConnecting)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            form.host = model.lastHost
            form.user = model.lastUser
            if !form.host.isEmpty, let saved = Keychain.password(host: form.host, user: form.user) {
                form.password = saved
            }
        }
    }

    private func connect() {
        let form = form
        form.isConnecting = true
        form.error = nil
        let host = form.host.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await model.connect(host: host, user: form.user, password: form.password, remember: form.remember)
                dismiss()
            } catch {
                form.error = error.localizedDescription
            }
            form.isConnecting = false
        }
    }
}

struct CopyConfirmView: View {
    let pending: AppModel.PendingCopy
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("Copy \(pending.items.count) item(s) to:", es: "¿Copiar \(pending.items.count) elemento(s) a:"))
                .font(.headline)
            Text(pending.destination).lineLimit(2).truncationMode(.head)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(pending.items.prefix(6)) { item in
                    Label(item.name, systemImage: item.isDirectory ? "folder" : "doc").lineLimit(1)
                }
                if pending.items.count > 6 {
                    Text(localized("and \(pending.items.count - 6) more", es: "y \(pending.items.count - 6) más"))
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            if pending.from == .left {
                Toggle(localized("Verify uploads by reading them back (slower, safer)",
                                 es: "Verificar lo subido releyéndolo (más lento, más seguro)"),
                       isOn: $model.verifyUploads)
            }
            Text(localized("Files that already exist are skipped, never replaced.",
                           es: "Los archivos que ya existen se omiten, nunca se reemplazan."))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Copy", es: "Copiar")) {
                    model.startCopy(pending)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct NewFolderView: View {
    let side: AppModel.Side
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = NewFolderForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("New folder in:", es: "Nueva carpeta en:")).font(.headline)
            Text(model.pane(side).title).lineLimit(1).truncationMode(.head)
            TextField(localized("Name", es: "Nombre"), text: $form.name)
            if let error = form.error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Create", es: "Crear")) { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValidItemName(form.name))
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func create() {
        let form = form
        let name = form.name.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await model.pane(side).createFolder(named: name)
                dismiss()
            } catch {
                form.error = error.localizedDescription
            }
        }
    }
}

struct RenameView: View {
    let pending: AppModel.PendingRename
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = RenameForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("Rename “\(pending.item.name)” to:", es: "Renombrar “\(pending.item.name)” como:"))
                .font(.headline).lineLimit(2).truncationMode(.middle)
            TextField(localized("Name", es: "Nombre"), text: $form.name)
            Text(localized("If the name is already taken, nothing is renamed.",
                           es: "Si el nombre ya existe, no se renombra nada."))
                .font(.caption).foregroundStyle(.secondary)
            if let error = form.error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Rename", es: "Renombrar")) { rename() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValidItemName(form.name) || form.name.trimmingCharacters(in: .whitespaces) == pending.item.name)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { form.name = pending.item.name }
    }

    private func rename() {
        let form = form
        let name = form.name.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await model.pane(pending.side).rename(pending.item, to: name)
                dismiss()
            } catch {
                form.error = error.localizedDescription
            }
        }
    }
}

@MainActor
final class DeleteForm: ObservableObject {
    @Published var isDeleting = false
    @Published var error: String?
    let flag = CancelFlag()
}

struct DeleteConfirmView: View {
    let pending: AppModel.PendingDelete
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = DeleteForm()

    private var isRemote: Bool { model.pane(pending.side).kind == .remote }

    var body: some View {
        let count = pending.items.count
        VStack(alignment: .leading, spacing: 12) {
            Label(isRemote
                  ? localized("Delete \(count) item(s) permanently?", es: "¿Borrar \(count) elemento(s) para siempre?")
                  : localized("Move \(count) item(s) to the Trash?", es: "¿Mover \(count) elemento(s) a la Papelera?"),
                  systemImage: isRemote ? "exclamationmark.triangle.fill" : "trash")
                .font(.headline)
                .foregroundStyle(isRemote ? .red : .primary)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(pending.items.prefix(6)) { item in
                    let kind = FileKind(item)
                    Label(item.name, systemImage: kind.symbol).lineLimit(1).truncationMode(.middle)
                }
                if count > 6 {
                    Text(localized("and \(count - 6) more", es: "y \(count - 6) más")).foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            Text(isRemote
                 ? localized("The Time Capsule has no Trash: this cannot be undone. Folders are deleted with everything inside them.",
                             es: "El Time Capsule no tiene Papelera: esto no se puede deshacer. Las carpetas se borran con todo lo que contienen.")
                 : localized("You can get them back from the Trash.", es: "Puedes recuperarlos desde la Papelera."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = form.error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                if form.isDeleting { ProgressView().controlSize(.small) }
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) {
                    if form.isDeleting { form.flag.cancel() } else { dismiss() }
                }
                .keyboardShortcut(.cancelAction)
                // Deliberately not the default button: Return must never delete.
                Button(isRemote ? localized("Delete Permanently", es: "Borrar para siempre")
                                : localized("Move to Trash", es: "Mover a la Papelera"), role: .destructive) { delete() }
                    .disabled(form.isDeleting)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func delete() {
        let form = form
        form.isDeleting = true
        form.error = nil
        Task {
            do {
                try await model.pane(pending.side).delete(pending.items, flag: form.flag)
                dismiss()
            } catch {
                form.error = error.localizedDescription
            }
            form.isDeleting = false
        }
    }
}

struct CopyProgressView: View {
    @ObservedObject var job: CopyJob
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(job.title).font(.callout).lineLimit(1).truncationMode(.middle)
                Spacer()
                if job.isFinished {
                    Button(localized("Close", es: "Cerrar")) { model.job = nil }
                } else {
                    Button(localized("Cancel", es: "Cancelar"), role: .cancel) { job.cancel() }
                }
            }
            if job.isFinished {
                Text(job.outcome ?? "").foregroundStyle(job.failed ? .red : .primary).font(.callout)
            } else {
                ProgressView(value: Double(job.progress.bytesDone), total: Double(max(job.progress.bytesTotal, 1)))
                HStack {
                    Text(job.progress.currentName).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(localized("\(job.progress.filesDone) of \(job.progress.filesTotal) files",
                                   es: "\(job.progress.filesDone) de \(job.progress.filesTotal) archivos"))
                    Text("\(formatBytes(UInt64(job.bytesPerSecond)))/s").monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
    }
}
