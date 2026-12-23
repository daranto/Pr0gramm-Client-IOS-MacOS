import Foundation
@testable import Pr0gramm

/// Answers every request to pr0gramm.com, so that no test talks to the real server.
final class ServerStub: URLProtocol {
    struct State {
        var unreadComments = 0
        var unreadNotifications = 0
        var unreadMessages = 0
        /// Whether the server accepts `/inbox/read`.
        var acceptsReadReceipts = true
        /// The messages of the only private conversation.
        var conversation: [PrivateMessage] = []
        /// Whether the server accepts `/inbox/post`.
        var acceptsMessages = true
        /// Delays the n-th sync response (starting at 0).
        var syncDelays: [Int: TimeInterval] = [:]
        /// Unread comments reported by the n-th sync, instead of `unreadComments`.
        var syncUnreadComments: [Int: Int] = [:]
        fileprivate(set) var syncCount = 0
        fileprivate(set) var readReceipts: [String] = []
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var state: State?

    static var current: State { lock.withLock { state ?? State() } }

    static func install(_ newState: State) {
        lock.withLock { state = newState }
        URLProtocol.registerClass(ServerStub.self)
    }

    static func uninstall() {
        URLProtocol.unregisterClass(ServerStub.self)
        lock.withLock { state = nil }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        ["pr0gramm.com", "pr0.app"].contains(request.url?.host)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let path = request.url?.path ?? ""
        let form = Self.formFields(of: request)
        var body = "{}"
        var status = 200
        var delay: TimeInterval = 0

        Self.lock.withLock {
            guard var state = Self.state else { return }
            switch path {
            case "/api/user/sync":
                let index = state.syncCount
                state.syncCount += 1
                delay = state.syncDelays[index] ?? 0
                let comments = state.syncUnreadComments[index] ?? state.unreadComments
                body = """
                {"inbox":{"comments":\(comments),"mentions":0,"messages":\(state.unreadMessages),\
                "notifications":\(state.unreadNotifications),"follows":0},"ts":1}
                """
            case "/api/inbox/read":
                state.readReceipts.append("\(form["type"] ?? "?"):\(form["messageId"] ?? "?")")
                if state.acceptsReadReceipts {
                    if form["type"] == "comment" { state.unreadComments = max(0, state.unreadComments - 1) }
                    if form["type"] == "notification" { state.unreadNotifications = max(0, state.unreadNotifications - 1) }
                } else {
                    status = 500
                }
            case "/api/inbox/messages":
                body = """
                {"with":{"name":"anna","mark":1,"blocked":false,"canReceiveMessages":true},\
                "messages":\(Self.json(state.conversation)),"atEnd":true,"ts":1}
                """
            case "/api/inbox/post":
                if state.acceptsMessages {
                    let id = (state.conversation.map(\.id).max() ?? 0) + 1
                    state.conversation.append(PrivateMessage(
                        id: id, created: 1000 + id, mark: 1, message: form["comment"], name: "anna", read: 1, sent: 1
                    ))
                    body = #"{"messages":\#(Self.json(state.conversation)),"atEnd":true,"success":true,"ts":1}"#
                } else {
                    status = 500
                }
            default:
                status = 404
            }
            Self.state = state
        }

        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        let send = { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        if delay > 0 {
            let timer = Timer(timeInterval: delay, repeats: false) { _ in send() }
            RunLoop.current.add(timer, forMode: .common)
        } else {
            send()
        }
    }

    private static func json(_ messages: [PrivateMessage]) -> String {
        String(decoding: (try? JSONEncoder().encode(messages)) ?? Data("[]".utf8), as: UTF8.self)
    }

    /// URLSession hands the body to a URLProtocol as a stream.
    private static func formFields(of request: URLRequest) -> [String: String] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                data.append(buffer, count: count)
            }
        }
        var components = URLComponents()
        // Forms encode a space as "+".
        components.percentEncodedQuery = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "+", with: "%20")
        return (components.queryItems ?? []).reduce(into: [:]) { $0[$1.name] = $1.value }
    }
}
