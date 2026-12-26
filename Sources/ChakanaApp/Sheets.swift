import AFPClient
import SwiftUI

struct ConnectView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var host = ""
    @State private var user = "admin"
    @State private var password = ""
    @State private var remember = true
    @State private var isConnecting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(localized("Connect to Time Capsule", es: "Conectar al Time Capsule")).font(.headline)
            Form {
                TextField(localized("Address", es: "Dirección"), text: $host, prompt: Text("192.0.2.10"))
                TextField(localized("User", es: "Usuario"), text: $user)
                SecureField(localized("Password", es: "Contraseña"), text: $password)
                Toggle(localized("Remember password in Keychain", es: "Recordar la contraseña en el Llavero"), isOn: $remember)
            }
            Text(localized("Sign-in uses SRP: your password never travels over the network. File contents are not encrypted, so use Chakana on your own network.",
                           es: "El acceso usa SRP: tu contraseña nunca viaja por la red. El contenido de los archivos no va cifrado, así que usa Chakana en tu propia red."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            HStack {
                if isConnecting { ProgressView().controlSize(.small) }
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Connect", es: "Conectar")) { connect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty || isConnecting)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            host = model.lastHost
            user = model.lastUser
            if !host.isEmpty, let saved = Keychain.password(host: host, user: user) { password = saved }
        }
    }

    private func connect() {
        isConnecting = true
        error = nil
        let host = host.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await model.connect(host: host, user: user, password: password, remember: remember)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isConnecting = false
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
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("New folder in:", es: "Nueva carpeta en:")).font(.headline)
            Text(model.pane(side).title).lineLimit(1).truncationMode(.head)
            TextField(localized("Name", es: "Nombre"), text: $name)
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
            HStack {
                Spacer()
                Button(localized("Cancel", es: "Cancelar")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localized("Create", es: "Crear")) { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || name.contains("/"))
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func create() {
        let name = name.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await model.pane(side).createFolder(named: name)
                dismiss()
            } catch {
                self.error = error.localizedDescription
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
