import SwiftUI

struct DockerView: View {
    @EnvironmentObject private var docker: DockerModel
    @EnvironmentObject private var model: AppModel
    @State private var pending: DockerPrune?
    @State private var selectedImages = Set<String>()
    @State private var pendingImageRemoval: [DockerImage] = []

    private var unusedImages: [DockerImage] { docker.images.filter { !$0.isInUse } }
    private var selectedImageList: [DockerImage] { docker.images.filter { selectedImages.contains($0.id) } }

    var body: some View {
        Group {
            switch docker.state {
            case .unknown:
                ProgressView("Verifica di Docker…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .notInstalled:
                ContentUnavailableView("Docker non trovato", systemImage: "shippingbox",
                                       description: Text("Non è stato trovato il comando docker sul sistema."))
            case .daemonStopped:
                stoppedView
            case .running(let version):
                runningView(version: version)
            }
        }
        .navigationTitle("Docker")
        .toolbar {
            Button { docker.refresh() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                .disabled(docker.isLoading)
        }
        .onAppear { docker.refresh() }
        .confirmationDialog(pending.map { "\($0.title)?" } ?? "", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible) {
            if let p = pending {
                Button("Elimina", role: .destructive) {
                    docker.prune(p) { model.refreshVolume() }
                    pending = nil
                }
            }
            Button("Annulla", role: .cancel) { pending = nil }
        } message: {
            Text(pending?.warning ?? "")
        }
        .alert("Docker", isPresented: Binding(
            get: { docker.message != nil }, set: { if !$0 { docker.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(docker.message ?? "")
        }
    }

    // MARK: - Demone fermo

    private var stoppedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "shippingbox").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Docker non è in esecuzione").font(.title2.bold())
            Text("Per vedere container, immagini e volumi eliminabili serve il demone Docker attivo.")
                .foregroundStyle(.secondary)
            if let size = docker.diskImageSize {
                Label("Il disco virtuale di Docker occupa \(formatBytes(size))", systemImage: "internaldrive")
                    .font(.callout)
            }
            HStack {
                Button("Avvia Docker Desktop") { docker.startDockerDesktop() }
                    .buttonStyle(.borderedProminent)
                Button("Riprova") { docker.refresh() }
            }
            .controlSize(.large)
            if docker.isLoading { ProgressView().controlSize(.small) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Demone attivo

    private func runningView(version: String) -> some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Image(systemName: "shippingbox.fill").font(.largeTitle).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Docker \(version)").font(.headline)
                        if let size = docker.diskImageSize {
                            Text("Disco virtuale: \(formatBytes(size)) su disco")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Text("Lo spazio liberato con il prune torna disponibile sul Mac dopo qualche minuto.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Pulizia completa…") { pending = .everything }
                        .disabled(docker.runningPrune != nil)
                }
                .padding(.vertical, 6)
            }

            Section("Utilizzo (docker system df)") {
                ForEach(docker.usage) { row in
                    UsageRow(row: row, prune: pruneKind(for: row.type),
                             isRunning: docker.runningPrune != nil) { pending = $0 }
                }
                if docker.usage.isEmpty && docker.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }

            Section("Container fermi (\(docker.stoppedContainers.count))") {
                if docker.stoppedContainers.isEmpty {
                    Text("Nessun container fermo").foregroundStyle(.secondary)
                }
                ForEach(docker.stoppedContainers) { c in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.names).font(.body.bold())
                            Text(c.image).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(c.size ?? "").monospacedDigit()
                            Text(c.status).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                if docker.images.isEmpty {
                    Text("Nessuna immagine").foregroundStyle(.secondary)
                }
                ForEach(docker.images) { img in
                    ImageRow(image: img, isSelected: Binding(
                        get: { selectedImages.contains(img.id) },
                        set: { if $0 { selectedImages.insert(img.id) } else { selectedImages.remove(img.id) } }
                    ))
                }
            } header: {
                imagesHeader
            }
        }
        .confirmationDialog(imageRemovalTitle, isPresented: Binding(
            get: { !pendingImageRemoval.isEmpty }, set: { if !$0 { pendingImageRemoval = [] } }
        ), titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                docker.remove(pendingImageRemoval) { model.refreshVolume() }
                selectedImages = []
                pendingImageRemoval = []
            }
            Button("Annulla", role: .cancel) { pendingImageRemoval = [] }
        } message: {
            Text(pendingImageRemoval.map(\.displayName).joined(separator: "\n")
                 + "\n\n" + L("Se ti serviranno di nuovo dovrai riscaricarle o ricompilarle."))
        }
        .onChange(of: docker.images.map(\.id)) { _, ids in
            let removable = Set(docker.images.filter { !$0.isInUse }.map(\.id))
            selectedImages.formIntersection(removable.intersection(ids))
        }
        .overlay(alignment: .bottom) {
            if docker.isRemovingImages {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Eliminazione immagini in corso…")
                }
                .padding(10)
                .background(.regularMaterial, in: Capsule())
                .padding()
            } else if let running = docker.runningPrune {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("\(running.title) in corso…")
                }
                .padding(10)
                .background(.regularMaterial, in: Capsule())
                .padding()
            }
        }
    }

    private var imagesHeader: some View {
        HStack {
            Text("Immagini (\(docker.images.count)) · \(unusedImages.count) non usate · \(formatBytes(unusedImages.reduce(0) { $0 + $1.reclaimableBytes })) recuperabili")
            Spacer()
            Button("Seleziona non usate") { selectedImages = Set(unusedImages.map(\.id)) }
                .disabled(unusedImages.isEmpty)
            Button("Elimina selezionate (\(selectedImageList.count))", role: .destructive) {
                pendingImageRemoval = selectedImageList
            }
            .disabled(selectedImageList.isEmpty || docker.isRemovingImages)
        }
        .textCase(nil)
    }

    private var imageRemovalTitle: String {
        let total = formatBytes(pendingImageRemoval.reduce(0) { $0 + $1.reclaimableBytes })
        if pendingImageRemoval.count == 1, let img = pendingImageRemoval.first {
            return L("Eliminare l'immagine «\(img.displayName)» (\(total))?")
        }
        return L("Eliminare \(pendingImageRemoval.count) immagini (\(total))?")
    }

    private func pruneKind(for type: String) -> [DockerPrune] {
        switch type {
        case "Containers": [.containers]
        case "Images": [.danglingImages, .allUnusedImages]
        case "Local Volumes": [.volumes]
        case "Build Cache": [.buildCache]
        default: []
        }
    }
}

private struct UsageRow: View {
    let row: DockerUsage
    let prune: [DockerPrune]
    let isRunning: Bool
    let onPrune: (DockerPrune) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 24).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text("\(row.totalCount) totali · \(row.active) in uso · \(row.size)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.reclaimable).fontWeight(.semibold).monospacedDigit()
                Text("recuperabili").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 120, alignment: .trailing)
            if prune.count == 1, let p = prune.first {
                Button("Pulisci") { onPrune(p) }.disabled(isRunning).frame(width: 110)
            } else if !prune.isEmpty {
                Menu("Pulisci") {
                    ForEach(prune) { p in Button(p.title) { onPrune(p) } }
                }
                .disabled(isRunning)
                .frame(width: 110)
            }
        }
        .padding(.vertical, 4)
    }

    private var title: String {
        switch row.type {
        case "Images": L("Immagini")
        case "Containers": L("Container")
        case "Local Volumes": L("Volumi")
        case "Build Cache": L("Cache di build")
        default: row.type
        }
    }

    private var icon: String {
        switch row.type {
        case "Images": "square.stack.3d.up"
        case "Containers": "shippingbox"
        case "Local Volumes": "externaldrive"
        case "Build Cache": "hammer"
        default: "questionmark"
        }
    }
}

private struct ImageRow: View {
    let image: DockerImage
    @Binding var isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $isSelected)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(image.isInUse)
                .help(image.isInUse ? "In uso: elimina prima i container che la usano" : "Seleziona per eliminare")
            Image(systemName: "square.stack.3d.up")
                .frame(width: 24)
                .foregroundStyle(image.isInUse ? Color.secondary : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(image.displayName).font(.body.bold()).lineLimit(1).truncationMode(.middle)
                Text("\(image.shortID) · creata \(image.createdSince)")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer()
            statusBadge
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatBytes(image.reclaimableBytes)).fontWeight(.semibold).monospacedDigit()
                if image.reclaimableBytes < image.sizeBytes {
                    Text("su \(formatBytes(image.sizeBytes)) (layer condivisi)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var statusBadge: some View {
        if image.isInUse {
            let names = image.usedBy.isEmpty ? L("\(image.containerCount) container") : image.usedBy.joined(separator: ", ")
            Label("In uso: \(names)", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(.green).lineLimit(1)
        } else if image.isDangling {
            Label("Orfana", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(.red)
        } else {
            Label("Non usata", systemImage: "circle.dashed")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}
