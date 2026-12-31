import UIKit

/// Progress sync for downloaded comics opened through
/// WebViewScreen.openOfflineComic. Mirrors KHOnlineReader's
/// wireProgress: throttled saves on page turns, always on a
/// finished change, through NativeSearchStore.saveProgress (which
/// queues durably until the server accepts the save).
@MainActor
enum KHOfflineProgressSync {
    private final class State {
        var lastSaveAt: TimeInterval = 0
        var lastSavedFinished: Bool? = nil
    }
    private static var states: [ObjectIdentifier: State] = [:]

    static func wire(reader: OfflineComicReaderViewController,
                     entry: OfflineComicStore.Entry, path: String) {
        let bookId = entry.id
        let title = entry.title
        let state = State()
        states[ObjectIdentifier(reader)] = state
        let key = ObjectIdentifier(reader)
        let save: (Int, Int, Int, KHPanelRect?, String, Bool?) -> Void = { idx, total, panel, rect, mode, finished in
            guard !bookId.isEmpty else { return }
            let done = finished ?? khReaderFinished(page: idx + 1, pages: total)
            let now = Date().timeIntervalSince1970
            guard done != state.lastSavedFinished || now - state.lastSaveAt > 4 else { return }
            state.lastSaveAt = now
            state.lastSavedFinished = done
            Task { @MainActor in
                await NativeSearchStore.shared.saveProgress(id: bookId, path: path, title: title,
                                                            pageIndex: idx, pageCount: total,
                                                            panel: panel, rect: rect, mode: mode,
                                                            guidedFinished: finished)
            }
        }
        reader.onStepProgress = { idx, total, panel, rect, mode, finished in
            save(idx, total, panel, rect, mode, finished)
        }
        reader.onProgressChange = { idx, total in
            save(idx, total, 0, nil, "page", nil)
        }
        // The reader calls this only when it is already closing.
        reader.onReaderClose = {
            states[key] = nil
            Task { await NativeSearchStore.shared.syncPendingProgress() }
        }
    }

    /// Resume from the furthest of the local page and the cached
    /// server reads for this book (khResumeIndex), with no network.
    static func seedResumeLocally(path: String) {
        guard let r = NativeSearchStore.shared.readsBooks[path] else { return }
        let key = "offlineReaderPage:" + OfflineComicStore.key(for: path)
        let local = UserDefaults.standard.integer(forKey: key)
        let resume = khResumeIndex(serverPage: r.page, serverFinished: r.done,
                                   localIndex: local, pageCount: 0)
        if resume != local { UserDefaults.standard.set(resume, forKey: key) }
    }
}
