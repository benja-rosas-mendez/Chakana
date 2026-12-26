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
