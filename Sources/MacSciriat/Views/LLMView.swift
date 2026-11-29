import SwiftUI

struct LLMView: View {
    @EnvironmentObject private var llm: LLMModelsModel
    @EnvironmentObject private var model: AppModel
    @State private var pending: LLMModel?

    private var groups: [(source: LLMModel.Source, models: [LLMModel])] {
        LLMModel.Source.allCases.compactMap { source in
            let items = llm.models.filter { $0.source == source }
            return items.isEmpty ? nil : (source, items)
        }
    }

    var body: some View {
        Group {
            if llm.models.isEmpty && llm.isLoading {
                ProgressView("Ricerca dei modelli…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if llm.models.isEmpty {
                ContentUnavailableView(
                    "Nessun modello trovato", systemImage: "brain",
                    description: Text("Cercati Ollama, LM Studio, Hugging Face, GPT4All, Jan, Docker Model Runner e le cache più comuni. Dopo una scansione del disco vengono cercati anche i file .gguf e .safetensors sparsi."))
            } else {
                list
            }
        }
        .navigationTitle("Modelli LLM")
        .toolbar {
            Button { refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(llm.isLoading)
        }
        .onAppear { if llm.lastUpdate == nil { refresh() } }
        .confirmationDialog(pending.map { "Eliminare «\($0.name)» (\(formatBytes($0.reclaimable)))?" } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            if let m = pending {
                Button("Elimina", role: .destructive) {
                    llm.remove(m) {
                        model.syncWithDisk()
                        model.refreshVolume()
                    }
                    pending = nil
                }
            }
            Button("Annulla", role: .cancel) { pending = nil }
        } message: {
            if let m = pending {
                if case .ollama(let name) = m.removal {
                    Text("Il modello verrà eliminato definitivamente con «ollama rm». Potrai riscaricarlo con «ollama pull \(name)».")
                } else {
                    Text("Verrà spostato nel Cestino: svuotalo per liberare lo spazio.")
                }
            }
        }
        .alert("Modelli LLM", isPresented: Binding(
            get: { llm.message != nil }, set: { if !$0 { llm.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(llm.message ?? "")
        }
    }

    private var list: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "brain.head.profile").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spazio occupato dai modelli").font(.headline)
                        Text(formatBytes(llm.totalSize)).font(.title.bold().monospacedDigit())
                        Text("\(llm.models.count == 1 ? L("1 elemento") : L("\(llm.models.count) elementi")) in \(groups.count == 1 ? L("1 strumento") : L("\(groups.count) strumenti"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if llm.isLoading { ProgressView().controlSize(.small) }
                }
                .padding(.vertical, 6)
            }

            ForEach(groups, id: \.source) { group in
                Section {
                    ForEach(group.models) { m in
                        LLMRow(model: m, isRemoving: llm.removing.contains(m.id)) { pending = m }
                    }
                } header: {
                    HStack {
                        Label(group.source.title, systemImage: group.source.icon)
                        Spacer()
                        Text(formatBytes(group.models.reduce(0) { $0 + $1.size })).monospacedDigit()
                    }
                }
            }
        }
    }

    private func refresh() {
        // File di modelli trovati dall'ultima scansione del disco (tra i file più grandi).
        let extra = model.largeFiles
            .filter { LLMScanner.modelExtensions.contains($0.url.pathExtension.lowercased()) }
            .map { (url: $0.url, size: $0.size) }
        llm.refresh(extraFiles: extra)
    }
}

private struct LLMRow: View {
    let model: LLMModel
    let isRemoving: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name).font(.body.bold()).lineLimit(1).truncationMode(.middle)
                Text(model.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let date = model.modified {
                Text(date, format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(.secondary)
                    .help("Ultima modifica: \(date.formatted(date: .long, time: .shortened))")
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatBytes(model.size)).fontWeight(.semibold).monospacedDigit()
                // Mostrato solo se la parte condivisa è rilevante (oltre l'1% e 1 MB).
                if model.size - model.reclaimable > max(model.size / 100, 1_000_000) {
                    Text("\(formatBytes(model.reclaimable)) liberabili (resto condiviso)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 170, alignment: .trailing)
            Group {
                if isRemoving {
                    ProgressView().controlSize(.small)
                } else if model.canRemove {
                    Button("Elimina", role: .destructive, action: onRemove)
                } else {
                    Button("Mostra") { NSWorkspace.shared.activateFileViewerSelecting([model.location]) }
                }
            }
            .frame(width: 90)
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.location]) }
            if case .ollama(let name) = model.removal {
                Button("Copia «ollama run \(name)»") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("ollama run \(name)", forType: .string)
                }
            }
        }
    }
}
