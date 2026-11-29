import SwiftUI

struct TimeMachineView: View {
    @EnvironmentObject private var tm: TimeMachineModel
    @EnvironmentObject private var model: AppModel

    private enum PendingAction: Identifiable {
        case snapshot(APFSSnapshot), allSnapshots, thin, trash(BackupItem)
        var id: String {
            switch self {
            case .snapshot(let s): "s:" + s.id
            case .allSnapshots: "all"
            case .thin: "thin"
            case .trash(let b): "t:" + b.id
            }
        }
    }

    @State private var pending: PendingAction?

    var body: some View {
        List {
            summary
            snapshotsSection
            destinationsSection
            if !tm.deviceBackups.isEmpty || !tm.deviceBackupsReadable {
                deviceBackupsSection
            }
        }
        .navigationTitle("Time Machine e backup")
        .toolbar {
            Button { tm.refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(tm.isLoading || tm.busy)
        }
        .onAppear { if tm.lastUpdate == nil { tm.refresh() } }
        .overlay(alignment: .bottom) {
            if tm.busy {
                HStack { ProgressView().controlSize(.small); Text("Operazione in corso…") }
                    .padding(10).background(.regularMaterial, in: Capsule()).padding()
            }
        }
        .confirmationDialog(dialogTitle, isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible) {
            Button(confirmLabel, role: .destructive) { confirm() }
            Button("Annulla", role: .cancel) { pending = nil }
        } message: {
            Text(dialogMessage)
        }
        .alert("Time Machine", isPresented: Binding(
            get: { tm.message != nil }, set: { if !$0 { tm.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tm.message ?? "")
        }
    }

    // MARK: - Sezioni

    private var summary: some View {
        Section {
            HStack(spacing: 16) {
                Image(systemName: "clock.arrow.circlepath").font(.largeTitle).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tm.hasDestinations ? "Time Machine configurato" : "Time Machine non configurato")
                        .font(.headline)
                    Text("\(tm.timeMachineSnapshots.count) snapshot locali di Time Machine · \(tm.snapshots.count) snapshot APFS in totale")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Spazio che macOS può liberare da solo: \(formatBytes(tm.purgeable))")
                        .font(.callout)
                        .help("Differenza tra lo spazio libero «per uso importante» e quello libero subito: snapshot eliminabili, cache di iCloud e simili.")
                }
                Spacer()
                if tm.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.vertical, 6)
        }
    }

    private var snapshotsSection: some View {
        Section {
            if tm.snapshots.isEmpty {
                Text(tm.isLoading ? "Lettura…" : "Nessuno snapshot sul disco interno").foregroundStyle(.secondary)
            }
            ForEach(tm.snapshots) { s in
                HStack(spacing: 12) {
                    Image(systemName: icon(for: s)).frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.kindLabel).font(.body.bold())
                        Text(s.name).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        if !s.isDeletable {
                            Text("Gestito da macOS: viene rimosso automaticamente dopo l'aggiornamento.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let date = s.date {
                        Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(s.purgeable ? "Eliminabile" : "Non eliminabile")
                        .font(.caption)
                        .foregroundStyle(s.purgeable ? .green : .secondary)
                    Button(L("Elimina"), role: .destructive) { pending = .snapshot(s) }
                        .disabled(!s.isDeletable || tm.busy)
                        .frame(width: 80)
                }
                .padding(.vertical, 2)
            }
        } header: {
            HStack {
                Text("Snapshot locali")
                Spacer()
                Button("Lascia liberare a macOS") { pending = .thin }
                    .disabled(tm.timeMachineSnapshots.isEmpty || tm.busy)
                Button("Elimina snapshot Time Machine", role: .destructive) { pending = .allSnapshots }
                    .disabled(tm.timeMachineSnapshots.isEmpty || tm.busy)
            }
            .textCase(nil)
        } footer: {
            Text("APFS non indica quanto occupa ogni singolo snapshot: lo spazio torna disponibile dopo l'eliminazione. Gli snapshot di Time Machine non sono backup completi, ma copie locali tra un backup e l'altro.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var destinationsSection: some View {
        Section("Dischi e immagini di backup") {
            if tm.destinations.isEmpty && tm.bundles.isEmpty {
                Text("Nessun disco di Time Machine configurato o collegato").foregroundStyle(.secondary)
            }
            ForEach(tm.destinations + tm.bundles) { item in
                BackupRow(item: item, onTrash: nil)
            }
        }
    }

    private var deviceBackupsSection: some View {
        Section {
            if !tm.deviceBackupsReadable {
                Label("Cartella non leggibile: concedi l'Accesso completo al disco a MacSciriat.",
                      systemImage: "lock.fill").foregroundStyle(.orange)
            }
            ForEach(tm.deviceBackups) { item in
                BackupRow(item: item) { pending = .trash(item) }
            }
        } header: {
            Text("Backup di iPhone e iPad")
        }
    }

    private func icon(for s: APFSSnapshot) -> String {
        switch s.kind {
        case .timeMachine: "clock.arrow.circlepath"
        case .osUpdate: "gearshape.arrow.triangle.2.circlepath"
        case .thirdParty: "externaldrive.badge.timemachine"
        case .other: "camera.viewfinder"
        }
    }

    // MARK: - Conferme

    private var dialogTitle: String {
        switch pending {
        case .snapshot(let s): L("Eliminare lo snapshot «\(s.timeMachineDateString ?? s.name)»?")
        case .allSnapshots: L("Eliminare tutti gli snapshot locali di Time Machine (\(tm.timeMachineSnapshots.count))?")
        case .thin: L("Far liberare a macOS lo spazio degli snapshot?")
        case .trash(let b):
            if let size = b.size {
                L("Spostare nel Cestino il backup di «\(b.title)» (\(formatBytes(size)))?")
            } else {
                L("Spostare nel Cestino il backup di «\(b.title)»?")
            }
        case nil: ""
        }
    }

    private var confirmLabel: String {
        switch pending {
        case .thin: L("Libera spazio")
        case .trash: L("Sposta nel Cestino")
        default: L("Elimina")
        }
    }

    private var dialogMessage: String {
        switch pending {
        case .snapshot, .allSnapshots:
            L("Non potrai più ripristinare file da questi snapshot. I backup sul disco di Time Machine non vengono toccati. Potrebbe essere richiesta la password di amministratore.")
        case .thin:
            L("macOS elimina gli snapshot più vecchi fino a liberare quanto più spazio possibile (tmutil thinlocalsnapshots).")
        case .trash:
            L("Non potrai più ripristinare il dispositivo da questo backup finché resta nel Cestino o dopo averlo svuotato.")
        case nil:
            ""
        }
    }

    private func confirm() {
        switch pending {
        case .snapshot(let s): tm.delete(s)
        case .allSnapshots: tm.deleteAllTimeMachineSnapshots()
        case .thin: tm.thinSnapshots()
        case .trash(let b): tm.trash(b)
        case nil: break
        }
        pending = nil
        model.refreshVolume()
    }
}

private struct BackupRow: View {
    let item: BackupItem
    let onTrash: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: onTrash == nil ? "externaldrive.badge.timemachine" : "iphone")
                .frame(width: 24).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body.bold())
                Text(item.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let date = item.date {
                Text(date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
            }
            Text(item.size.map(formatBytes) ?? "—").fontWeight(.semibold).monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            if let onTrash {
                Button(L("Elimina"), role: .destructive, action: onTrash).frame(width: 80)
            } else {
                Button("Mostra") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }.frame(width: 80)
            }
        }
        .padding(.vertical, 2)
    }
}
