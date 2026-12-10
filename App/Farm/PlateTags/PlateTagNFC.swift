import CoreNFC
import Foundation

/// Reads and writes plate tag links on NFC stickers (NTAG213 or larger) with the system NFC sheet.
/// A sticker holds one URI record, so the phone's background tag reading also opens it in Safari
/// when LayerPal isn't the one reading it.
final class PlateTagNFC: NSObject, NFCNDEFReaderSessionDelegate {
    enum Outcome { case read(String), wrote, failed(String), cancelled }

    static var isAvailable: Bool { NFCNDEFReaderSession.readingAvailable }

    private enum Mode { case read, write(URL) }

    private var session: NFCNDEFReaderSession?
    private var mode = Mode.read
    private var completion: ((Outcome) -> Void)?
    private var finished = false

    /// Hold the sticker near the top of the iPhone; `done` gets its first URI record.
    func read(done: @escaping (Outcome) -> Void) {
        start(.read, message: "Hold your iPhone near the plate tag on the printer.", done: done)
    }

    /// Writes `url` as the sticker's only record, replacing what was on it.
    func write(_ url: URL, printerName: String, done: @escaping (Outcome) -> Void) {
        start(.write(url), message: "Hold your iPhone near the sticker for \(printerName).", done: done)
    }

    private func start(_ mode: Mode, message: String, done: @escaping (Outcome) -> Void) {
        guard Self.isAvailable else {
            done(.failed("This device can't read NFC stickers."))
            return
        }
        self.mode = mode
        completion = done
        finished = false
        // Reading stops after the first sticker; writing needs the tag itself, so it stays open.
        var readOnce = false
        if case .read = mode { readOnce = true }
        let session = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: readOnce)
        session.alertMessage = message
        self.session = session
        session.begin()
    }

    private func finish(_ outcome: Outcome) {
        guard !finished else { return }
        finished = true
        let completion = completion
        self.completion = nil
        DispatchQueue.main.async { completion?(outcome) }
    }

    // MARK: Reading

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        guard case .read = mode else { return }
        if let url = messages.lazy.flatMap(\.records).compactMap({ $0.wellKnownTypeURIPayload() }).first {
            finish(.read(url.absoluteString))
        } else {
            finish(.failed("That sticker doesn't hold a link."))
        }
    }

    // MARK: Writing (and reading, when write mode gets the tag itself)

    func readerSession(_ session: NFCNDEFReaderSession, didDetect tags: [NFCNDEFTag]) {
        guard tags.count == 1, let tag = tags.first else {
            session.alertMessage = "More than one sticker found. Hold the phone near just one."
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { session.restartPolling() }
            return
        }
        session.connect(to: tag) { [weak self] error in
            guard let self else { return }
            if let error { return self.fail(session, "Couldn't connect to the sticker. \(error.localizedDescription)") }
            switch self.mode {
            case .read:
                tag.readNDEF { message, _ in
                    if let url = message?.records.compactMap({ $0.wellKnownTypeURIPayload() }).first {
                        session.alertMessage = "Read."
                        session.invalidate()
                        self.finish(.read(url.absoluteString))
                    } else {
                        self.fail(session, "That sticker doesn't hold a link.")
                    }
                }
            case let .write(url):
                self.write(url, to: tag, session: session)
            }
        }
    }

    private func write(_ url: URL, to tag: NFCNDEFTag, session: NFCNDEFReaderSession) {
        tag.queryNDEFStatus { status, capacity, error in
            if let error { return self.fail(session, "Couldn't read the sticker. \(error.localizedDescription)") }
            guard let record = NFCNDEFPayload.wellKnownTypeURIPayload(url: url) else {
                return self.fail(session, "That link can't be written to a sticker.")
            }
            let message = NFCNDEFMessage(records: [record])
            switch status {
            case .notSupported:
                self.fail(session, "This sticker doesn't support NFC links (NDEF). Use an NTAG213 or larger.")
            case .readOnly:
                self.fail(session, "This sticker is locked and can't be rewritten.")
            case .readWrite:
                guard message.length <= capacity else {
                    return self.fail(session, "The link doesn't fit on this sticker (\(message.length) of \(capacity) bytes). Use an NTAG215 or larger.")
                }
                tag.writeNDEF(message) { error in
                    if let error { return self.fail(session, "Writing failed. \(error.localizedDescription)") }
                    session.alertMessage = "Plate tag written."
                    session.invalidate()
                    self.finish(.wrote)
                }
            @unknown default:
                self.fail(session, "This sticker can't be written.")
            }
        }
    }

    private func fail(_ session: NFCNDEFReaderSession, _ message: String) {
        session.invalidate(errorMessage: message)
        finish(.failed(message))
    }

    // MARK: Session end

    func readerSessionDidBecomeActive(_ session: NFCNDEFReaderSession) {}

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        self.session = nil
        guard let code = (error as? NFCReaderError)?.code else {
            finish(.failed(error.localizedDescription))
            return
        }
        switch code {
        case .readerSessionInvalidationErrorUserCanceled, .readerSessionInvalidationErrorFirstNDEFTagRead:
            finish(.cancelled)
        case .readerSessionInvalidationErrorSessionTimeout:
            finish(.failed("No sticker found. Try again and hold the phone still near it."))
        default:
            finish(.failed(error.localizedDescription))
        }
    }
}
