import SwiftUI

struct HomebrewView: View {
    @EnvironmentObject private var brew: HomebrewModel
    @EnvironmentObject private var model: AppModel

    private enum Filter: String, CaseIterable, Identifiable {
        case requested, dependencies, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .requested: L("Installate da te")
            case .dependencies: L("Dipendenze")
            case .all: L("Tutte")
            }
        }
    }

    private enum PendingAction: Identifiable {
        case cleanup, autoremove, formula(BrewFormula), cask(BrewCask)
        var id: String {
            switch self {
            case .cleanup: "cleanup"
            case .autoremove: "autoremove"
            case .formula(let f): "f:" + f.id
            case .cask(let c): "c:" + c.id
            }
        }
    }

    @State private var filter: Filter = .requested
    @State private var search = ""
    @State private var pending: PendingAction?

    var body: some View {
        Group {
            switch brew.availability {
            case .unknown:
                ProgressView("Lettura dei pacchetti Homebrew…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missing:
                ContentUnavailableView(
                    "Homebrew non trovato", systemImage: "mug",
                    description: Text("Non è stato trovato il comando brew in /opt/homebrew o /usr/local."))
            case .available(let version):
                list(version: version)
            }
        }
        .navigationTitle("Homebrew")
        .toolbar {
            Button { brew.refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(brew.isLoading || brew.busy)
        }
        .onAppear { if brew.lastUpdate == nil { brew.refresh() } }
        .overlay(alignment: .bottom) {
            if brew.busy {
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
        .alert("Homebrew", isPresented: Binding(
            get: { brew.message != nil }, set: { if !$0 { brew.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(brew.message ?? "")
        }
    }

    // MARK: - Elenco

    private var visibleFormulae: [BrewFormula] {
        brew.formulae.filter { f in
            let kind = switch filter {
            case .requested: f.installedOnRequest
            case .dependencies: !f.installedOnRequest
            case .all: true
            }
            return kind && matches(f.name, f.desc)
        }
    }

    private var visibleCasks: [BrewCask] {
        brew.casks.filter { matches($0.token, $0.name, $0.desc) }
    }

    private func matches(_ fields: String...) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    private func list(version: String) -> some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "mug.fill").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Homebrew \(version)").font(.headline)
                        Text(formatBytes(brew.formulaeSize + brew.casksSize + brew.cacheSize))
                            .font(.title.bold().monospacedDigit())
                        Text("Formule \(formatBytes(brew.formulaeSize)) · cask \(formatBytes(brew.casksSize)) · download in cache \(formatBytes(brew.cacheSize))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if brew.isLoading { ProgressView().controlSize(.small) }
                }
                .padding(.vertical, 6)
            }

            reclaimableSection

            Section {
                if visibleFormulae.isEmpty {
                    Text("Nessuna formula").foregroundStyle(.secondary)
                }
                ForEach(visibleFormulae) { f in
                    FormulaRow(formula: f, unneeded: brew.unneeded.contains(f.name), busy: brew.busy) {
                        pending = .formula(f)
                    }
                }
            } header: {
                HStack {
                    Text("Formule (\(brew.formulae.count))")
                    Spacer()
                    Picker("Mostra", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .textCase(nil)
            } footer: {
                Text("Le formule sono programmi a riga di comando e librerie. Una dipendenza ancora usata da altre formule non può essere disinstallata.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if visibleCasks.isEmpty {
                    Text("Nessun cask").foregroundStyle(.secondary)
                }
                ForEach(visibleCasks) { c in
                    CaskRow(cask: c, busy: brew.busy) { pending = .cask(c) }
                }
            } header: {
                Text("Cask (\(brew.casks.count))")
            } footer: {
                Text("I cask installano app e strumenti già compilati. La dimensione comprende l'app in Applicazioni.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: Text("Cerca pacchetti"))
    }

    private var reclaimableSection: some View {
        Section("Spazio recuperabile") {
            if let plan = brew.cleanup {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Versioni vecchie e download").font(.body.bold())
                        Text(plan.isEmpty ? L("Niente da pulire: nessuna versione vecchia né download in cache.")
                             : L("\(plan.oldVersions.count) versioni vecchie \(formatBytes(plan.oldVersionsSize)) · download in cache \(formatBytes(plan.downloadsSize)) · altro \(formatBytes(plan.otherSize))"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(formatBytes(plan.totalSize)).fontWeight(.semibold).monospacedDigit()
                        .frame(width: 90, alignment: .trailing)
                    Button("Pulisci…") { pending = .cleanup }
                        .disabled(plan.isEmpty || brew.busy)
                        .frame(width: 110)
                }
                .padding(.vertical, 2)

                HStack(spacing: 12) {
                    Image(systemName: "link.badge.plus").frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dipendenze non più necessarie").font(.body.bold())
                        Text(brew.unneeded.isEmpty ? L("Nessuna: ogni dipendenza è usata da una formula installata.")
                                                   : brew.unneeded.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(2).truncationMode(.tail)
                    }
                    Spacer()
                    Text(formatBytes(brew.unneededSize)).fontWeight(.semibold).monospacedDigit()
                        .frame(width: 90, alignment: .trailing)
                    Button("Rimuovi…") { pending = .autoremove }
                        .disabled(brew.unneeded.isEmpty || brew.busy)
                        .frame(width: 110)
                }
                .padding(.vertical, 2)
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Calcolo dello spazio recuperabile…").foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Conferme

    private var dialogTitle: String {
        switch pending {
        case .cleanup:
            L("Eseguire «brew cleanup» (\(formatBytes(brew.cleanup?.totalSize ?? 0)))?")
        case .autoremove:
            L("Rimuovere \(brew.unneeded.count) dipendenze non più necessarie (\(formatBytes(brew.unneededSize)))?")
        case .formula(let f):
            L("Disinstallare «\(f.name)» (\(formatBytes(f.sizeBytes)))?")
        case .cask(let c):
            L("Disinstallare «\(c.name)» (\(formatBytes(c.sizeBytes)))?")
        case nil: ""
        }
    }

    private var confirmLabel: String {
        switch pending {
        case .cleanup: L("Pulisci")
        case .autoremove: L("Rimuovi")
        default: L("Disinstalla")
        }
    }

    private var dialogMessage: String {
        switch pending {
        case .cleanup:
            L("Elimina definitivamente le versioni vecchie delle formule e tutti i pacchetti scaricati in cache. Le versioni in uso restano; Homebrew riscarica i pacchetti quando servono.")
        case .autoremove:
            L("Sono formule installate solo come dipendenze di pacchetti che non ci sono più. Vengono disinstallate definitivamente con «brew autoremove».")
        case .formula:
            L("La formula viene disinstallata definitivamente con «brew uninstall». Potrai reinstallarla con «brew install». Le sue dipendenze restano: se non servono più compariranno tra le dipendenze non più necessarie.")
        case .cask(let c):
            L("L'app «\(c.name)» viene eliminata definitivamente con «brew uninstall --cask», senza passare dal Cestino. Le sue impostazioni restano.")
        case nil:
            ""
        }
    }

    private func confirm() {
        let done: @MainActor @Sendable () -> Void = { [model] in model.refreshVolume() }
        switch pending {
        case .cleanup: brew.runCleanup(onDone: done)
        case .autoremove: brew.autoremove(onDone: done)
        case .formula(let f): brew.uninstall(f, onDone: done)
        case .cask(let c): brew.uninstall(c, onDone: done)
        case nil: break
        }
        pending = nil
    }
}

private struct FormulaRow: View {
    let formula: BrewFormula
    let unneeded: Bool
    let busy: Bool
    let onUninstall: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: formula.installedOnRequest ? "terminal" : "puzzlepiece.extension")
                .frame(width: 24).foregroundStyle(formula.installedOnRequest ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(formula.name).font(.body.bold())
                    Text(formula.versionLabel).font(.caption.monospaced()).foregroundStyle(.secondary)
                    if formula.versions.count > 1 { Badge(text: L("\(formula.versions.count) versioni"), color: .orange) }
                    if formula.outdated { Badge(text: L("aggiornabile"), color: .blue) }
                    if formula.pinned { Badge(text: L("bloccata"), color: .gray) }
                    if unneeded { Badge(text: L("non necessaria"), color: .orange) }
                }
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            Text(formatBytes(formula.sizeBytes)).fontWeight(.semibold).monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            UninstallButton(disabledReason: disabledReason, action: onUninstall)
        }
        .padding(.vertical, 2)
    }

    private var disabledReason: String? {
        let deps = formula.dependents
        if !deps.isEmpty {
            // Alcune librerie sono usate da decine di formule: se ne elencano le prime.
            let shown = deps.prefix(8).joined(separator: ", ")
            let list = deps.count > 8 ? L("\(shown) e altre \(deps.count - 8)") : shown
            return deps.count == 1
                ? L("Non si può disinstallare: è usata da \(list). Disinstalla prima quella formula.")
                : L("Non si può disinstallare: è usata da \(deps.count) formule (\(list)). Disinstalla prima quelle formule.")
        }
        return busy ? UninstallButton.busyReason : nil
    }

    private var caption: String {
        let usedBy = formula.dependents.isEmpty ? nil
            : formula.dependents.count == 1 ? L("usata da \(formula.dependents[0])")
            : L("usata da \(formula.dependents.count) formule")
        return [formula.desc, usedBy].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct CaskRow: View {
    let cask: BrewCask
    let busy: Bool
    let onUninstall: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            appIcon.frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cask.name).font(.body.bold())
                    Text(cask.version).font(.caption.monospaced()).foregroundStyle(.secondary)
                    if cask.outdated { Badge(text: L("aggiornabile"), color: .blue) }
                }
                Text([cask.token, cask.desc].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            Text(formatBytes(cask.sizeBytes)).fontWeight(.semibold).monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            UninstallButton(disabledReason: busy ? UninstallButton.busyReason : nil, action: onUninstall)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var appIcon: some View {
        if let path = cask.appPaths.first, FileManager.default.fileExists(atPath: path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: "shippingbox").foregroundStyle(.tint)
        }
    }
}

/// Pulsante Disinstalla che, quando è disattivato, spiega il motivo al passaggio del mouse.
private struct UninstallButton: View {
    static var busyReason: String { L("Attendi la fine dell'operazione in corso.") }

    let disabledReason: String?
    let action: () -> Void

    var body: some View {
        Button(L("Disinstalla"), role: .destructive, action: action)
            .disabled(disabledReason != nil)
            // I controlli disattivati non mostrano il suggerimento: lo porta un livello trasparente sopra.
            .overlay {
                if let reason = disabledReason {
                    Color.clear.contentShape(Rectangle()).help(reason)
                }
            }
            .frame(width: 110)
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text).font(.caption2.bold())
            .padding(.horizontal, 5).padding(.vertical, 1)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }
}
