import Foundation

protocol WebSocketClientDelegate: AnyObject {
    func webSocketClientDidOpen(_ client: WebSocketClient, generation: Int)
    func webSocketClient(_ client: WebSocketClient, didReceive text: String, generation: Int)
    func webSocketClient(_ client: WebSocketClient, didFail error: Error, generation: Int)
    func webSocketClientDidClose(_ client: WebSocketClient, code: URLSessionWebSocketTask.CloseCode, generation: Int)
}

final class WebSocketClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    weak var delegate: WebSocketClientDelegate?

    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var pingTimer: DispatchSourceTimer?
    private var finished = false
    private var generation = 0
    private let callbackQueue = DispatchQueue(label: "com.openpointer.websocket", qos: .userInteractive)

    var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    func connect(url: URL) {
        disconnect(notify: false)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 60 * 60 * 24

        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: url)

        lock.lock()
        generation += 1
        self.session = session
        self.task = task
        finished = false
        lock.unlock()

        task.resume()
        receiveLoop(task)
        startPing()
    }

    func sendFast(_ text: String) {
        lock.lock()
        let task = self.task
        lock.unlock()
        task?.send(.string(text)) { _ in }
    }

    func send(_ text: String) {
        sendFast(text)
    }

    func disconnect(notify: Bool = true) {
        stopPing()
        lock.lock()
        let task = self.task
        let session = self.session
        let alreadyFinished = finished
        self.task = nil
        self.session = nil
        finished = true
        lock.unlock()

        task?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()

        if notify && !alreadyFinished {
            callbackQueue.async { [weak self] in
                guard let self else { return }
                self.delegate?.webSocketClientDidClose(self, code: .normalClosure, generation: self.currentGeneration)
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        guard isCurrent(webSocketTask) else { return }
        callbackQueue.async { [weak self] in
            guard let self, let generation = self.generation(ifCurrent: webSocketTask) else { return }
            self.delegate?.webSocketClientDidOpen(self, generation: generation)
        }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        reportClose(closeCode, from: webSocketTask)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        reportFailure(error, from: task as? URLSessionWebSocketTask)
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self, self.isCurrent(task) else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.callbackQueue.async {
                        guard let generation = self.generation(ifCurrent: task) else { return }
                        self.delegate?.webSocketClient(self, didReceive: text, generation: generation)
                    }
                } else if case .data(let data) = message, let text = String(data: data, encoding: .utf8) {
                    self.callbackQueue.async {
                        guard let generation = self.generation(ifCurrent: task) else { return }
                        self.delegate?.webSocketClient(self, didReceive: text, generation: generation)
                    }
                }
                self.receiveLoop(task)
            case .failure(let error):
                self.reportFailure(error, from: task)
            }
        }
    }

    private func reportFailure(_ error: Error, from task: URLSessionWebSocketTask?) {
        callbackQueue.async { [weak self] in
            guard let self, let generation = self.markFinished(from: task) else { return }
            self.delegate?.webSocketClient(self, didFail: error, generation: generation)
        }
    }

    private func reportClose(_ code: URLSessionWebSocketTask.CloseCode, from task: URLSessionWebSocketTask) {
        callbackQueue.async { [weak self] in
            guard let self, let generation = self.markFinished(from: task) else { return }
            self.delegate?.webSocketClientDidClose(self, code: code, generation: generation)
        }
    }

    private func isCurrent(_ task: URLSessionWebSocketTask) -> Bool {
        generation(ifCurrent: task) != nil
    }

    private func generation(ifCurrent task: URLSessionWebSocketTask) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        guard self.task === task else { return nil }
        return generation
    }

    private func markFinished(from task: URLSessionWebSocketTask?) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if let task, self.task !== task { return nil }
        if finished { return nil }
        finished = true
        return generation
    }

    private func startPing() {
        stopPing()
        let timer = DispatchSource.makeTimerSource(queue: callbackQueue)
        timer.schedule(deadline: .now() + 12, repeating: 12)
        timer.setEventHandler { [weak self] in
            self?.lock.lock()
            let task = self?.task
            self?.lock.unlock()
            task?.sendPing { _ in }
        }
        pingTimer = timer
        timer.resume()
    }

    private func stopPing() {
        pingTimer?.cancel()
        pingTimer = nil
    }
}
