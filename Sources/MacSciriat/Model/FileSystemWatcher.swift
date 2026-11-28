import CoreServices
import Foundation

/// Osserva un albero di cartelle tramite FSEvents e notifica le cartelle il cui contenuto è cambiato.
final class FileSystemWatcher: @unchecked Sendable {
    struct Event: Sendable {
        let path: String
        /// Il sistema ha perso eventi: la cartella va riletta per intero (sottocartelle incluse).
        let mustScanSubdirectories: Bool
    }

    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "MacSciriat.fsevents")
    private let handler: @Sendable ([Event]) -> Void

    init(handler: @escaping @Sendable ([Event]) -> Void) {
        self.handler = handler
    }

    deinit { stop() }

    static var currentEventID: FSEventStreamEventId { FSEventsGetCurrentEventId() }

    /// Avvia l'osservazione. `since` permette di ricevere anche le modifiche avvenute
    /// dopo quell'evento (es. durante la scansione).
    @discardableResult
    func start(path: String, since: FSEventStreamEventId) -> Bool {
        stop()
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, rawPaths, rawFlags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FileSystemWatcher>.fromOpaque(info).takeUnretainedValue()
            guard let paths = unsafeBitCast(rawPaths, to: NSArray.self) as? [String] else { return }
            var events: [Event] = []
            events.reserveCapacity(count)
            for i in 0..<count {
                let flags = Int(rawFlags[i])
                if flags & kFSEventStreamEventFlagHistoryDone != 0 { continue }
                let deep = flags & (kFSEventStreamEventFlagMustScanSubDirs
                    | kFSEventStreamEventFlagUserDropped
                    | kFSEventStreamEventFlagKernelDropped) != 0
                events.append(Event(path: paths[i], mustScanSubdirectories: deep))
            }
            if !events.isEmpty { watcher.handler(events) }
        }

        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)
        guard let s = FSEventStreamCreate(nil, callback, &context, [path] as CFArray, since, 1.0, flags) else {
            return false
        }
        FSEventStreamSetDispatchQueue(s, queue)
        guard FSEventStreamStart(s) else {
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            return false
        }
        stream = s
        return true
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
        // Attende eventuali callback in corso prima di lasciare deallocare l'oggetto.
        queue.sync {}
    }
}
