import SwiftUI

struct SimulatorsView: View {
    @EnvironmentObject private var sims: SimulatorsModel
    @EnvironmentObject private var model: AppModel

    private enum PendingAction: Identifiable {
        case runtime(SimRuntime), device(SimDevice), erase(SimDevice), unavailable
        var id: String {
            switch self {
            case .runtime(let r): "r:" + r.id
            case .device(let d): "d:" + d.id
            case .erase(let d): "e:" + d.id
            case .unavailable: "u"
            }
        }
    }

    @State private var pending: PendingAction?

    var body: some View {
        Group {
            switch sims.availability {
            case .unknown:
                ProgressView("Lettura dei simulatori…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missing:
                ContentUnavailableView(
                    "Simulatori non disponibili", systemImage: "iphone.slash",
                    description: Text("Xcode non è installato oppure «xcrun simctl» non risponde."))
            case .available:
                list
            }
        }
        .navigationTitle("Simulatori Xcode")
        .toolbar {
            Button { sims.refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(sims.isLoading || sims.busy)
        }
        .onAppear { if sims.lastUpdate == nil { sims.refresh() } }
        .overlay(alignment: .bottom) {
            if sims.busy {
                HStack { ProgressView().controlSize(.small); Text("Operazione in corso…") }
                    .padding(10).background(.regularMaterial, in: Capsule()).padding()
            }
        }
        .confirmationDialog(dialogTitle, isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible) {
            Button(pending.map(confirmLabel) ?? "", role: .destructive) { confirm() }
            Button("Annulla", role: .cancel) { pending = nil }
        } message: {
            Text(dialogMessage)
        }
        .alert("Simulatori", isPresented: Binding(
            get: { sims.message != nil }, set: { if !$0 { sims.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sims.message ?? "")
        }
    }

    private var list: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "ipad.and.iphone").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spazio occupato dai simulatori").font(.headline)
                        Text(formatBytes(sims.runtimesSize + sims.devicesSize)).font(.title.bold().monospacedDigit())
                        Text("Runtime \(formatBytes(sims.runtimesSize)) · dati dei dispositivi \(formatBytes(sims.devicesSize))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if sims.isLoading { ProgressView().controlSize(.small) }
                }
                .padding(.vertical, 6)
            }

            Section {
                if sims.runtimes.isEmpty {
                    Text("Nessun runtime installato").foregroundStyle(.secondary)
                }
                ForEach(sims.runtimes) { r in
                    HStack(spacing: 12) {
                        Image(systemName: "shippingbox").frame(width: 24).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).font(.body.bold())
                            Text("Build \(r.build) · \(sims.devices(for: r).count) simulatori · \(r.state)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let date = r.lastUsed {
                            Text("usato \(date.formatted(.relative(presentation: .named)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(formatBytes(r.sizeBytes)).fontWeight(.semibold).monospacedDigit()
                            .frame(width: 90, alignment: .trailing)
                        Button(L("Elimina"), role: .destructive) { pending = .runtime(r) }
                            .disabled(!r.deletable || sims.busy)
                            .frame(width: 80)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Runtime installati")
            } footer: {
                Text("Ogni runtime è un'immagine disco con il sistema operativo del simulatore. Se ti serve di nuovo puoi riscaricarlo da Xcode › Impostazioni › Componenti.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(sims.devices) { d in
                    HStack(spacing: 12) {
                        Image(systemName: d.name.contains("iPad") ? "ipad" : d.name.contains("Watch") ? "applewatch" : "iphone")
                            .frame(width: 24).foregroundStyle(d.isAvailable ? Color.accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(.body.bold())
                            Text(d.isAvailable ? "\(d.runtimeLabel) · \(d.isBooted ? L("acceso") : L("spento"))"
                                               : "Non disponibile: \(d.availabilityError ?? L("runtime mancante"))")
                                .font(.caption).foregroundStyle(d.isAvailable ? Color.secondary : .orange)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        Spacer()
                        Text(formatBytes(d.dataSize)).fontWeight(.semibold).monospacedDigit()
                            .frame(width: 90, alignment: .trailing)
                        Menu("Azioni") {
                            Button("Inizializza (cancella app e dati)") { pending = .erase(d) }
                                .disabled(d.isBooted)
                            Button("Elimina simulatore", role: .destructive) { pending = .device(d) }
                        }
                        .disabled(sims.busy)
                        .frame(width: 80)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                HStack {
                    Text("Dispositivi simulati")
                    Spacer()
                    Button("Elimina non disponibili (\(sims.unavailableDevices.count))", role: .destructive) {
                        pending = .unavailable
                    }
                    .disabled(sims.unavailableDevices.isEmpty || sims.busy)
                }
                .textCase(nil)
            }
        }
    }

    // MARK: - Conferme

    private var dialogTitle: String {
        switch pending {
        case .runtime(let r): L("Eliminare il runtime \(r.title) (\(formatBytes(r.sizeBytes)))?")
        case .device(let d): L("Eliminare il simulatore «\(d.name)» (\(d.runtimeLabel))?")
        case .erase(let d): L("Inizializzare il simulatore «\(d.name)»?")
        case .unavailable:
            L("Eliminare \(sims.unavailableDevices.count) simulatori non disponibili (\(formatBytes(sims.unavailableDevices.reduce(0) { $0 + $1.dataSize })))?")
        case nil: ""
        }
    }

    private func confirmLabel(_ action: PendingAction) -> String {
        if case .erase = action { return L("Inizializza") }
        return L("Elimina")
    }

    private var dialogMessage: String {
        switch pending {
        case .runtime(let r):
            let n = sims.devices(for: r).count
            return L("I \(n) simulatori che lo usano resteranno elencati come «non disponibili» finché non reinstalli il runtime da Xcode.")
        case .device:
            return L("App e dati installati in questo simulatore verranno eliminati definitivamente. Xcode può ricrearlo quando serve.")
        case .erase:
            return L("Il simulatore resta, ma tornerà come appena creato: app, dati e impostazioni verranno cancellati.")
        case .unavailable:
            return L("Sono simulatori il cui runtime non è più installato: non possono essere avviati.")
        case nil:
            return ""
        }
    }

    private func confirm() {
        switch pending {
        case .runtime(let r): sims.delete(r)
        case .device(let d): sims.delete(d)
        case .erase(let d): sims.erase(d)
        case .unavailable: sims.deleteUnavailable()
        case nil: break
        }
        pending = nil
        model.refreshVolume()
    }
}
