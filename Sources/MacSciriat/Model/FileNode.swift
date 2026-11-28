import Foundation

/// Nodo dell'albero del file system. Costruito in background dallo scanner,
/// poi usato (e modificato solo in caso di eliminazione) sul main thread.
final class FileNode: Identifiable, Hashable, @unchecked Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    var size: Int64
    var itemCount: Int
    var children: [FileNode] = []
    var isUnreadable = false
    weak var parent: FileNode?

    var id: ObjectIdentifier { ObjectIdentifier(self) }

    init(url: URL, name: String, isDirectory: Bool, size: Int64 = 0, itemCount: Int = 0) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.itemCount = itemCount
    }

    static func == (lhs: FileNode, rhs: FileNode) -> Bool { lhs === rhs }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    /// Percorso dalla radice della scansione fino a questo nodo (incluso).
    var pathFromRoot: [FileNode] {
        var result: [FileNode] = []
        var node: FileNode? = self
        while let n = node {
            result.append(n)
            node = n.parent
        }
        return result.reversed()
    }

    func isAncestor(of other: FileNode) -> Bool {
        var node = other.parent
        while let n = node {
            if n === self { return true }
            node = n.parent
        }
        return false
    }

    /// Somma una variazione di dimensione e numero di file a questo nodo e a tutti gli antenati.
    func adjust(size delta: Int64, items itemDelta: Int) {
        var node: FileNode? = self
        while let n = node {
            n.size += delta
            n.itemCount += itemDelta
            node = n.parent
        }
    }

    /// Riordina per dimensione i figli di questo nodo e degli antenati (dopo una variazione).
    func resortUpwards() {
        var node: FileNode? = self
        while let n = node {
            n.children.sort { $0.size > $1.size }
            node = n.parent
        }
    }

    /// Aggiunge un figlio e aggiorna dimensioni e conteggi di tutti gli antenati.
    func add(child: FileNode) {
        child.parent = self
        children.append(child)
        adjust(size: child.size, items: child.isDirectory ? child.itemCount : 1)
    }

    /// Rimuove un figlio e aggiorna dimensioni e conteggi di tutti gli antenati.
    func remove(child: FileNode) {
        guard let index = children.firstIndex(where: { $0 === child }) else { return }
        children.remove(at: index)
        adjust(size: -child.size, items: -(child.isDirectory ? child.itemCount : 1))
    }
}
