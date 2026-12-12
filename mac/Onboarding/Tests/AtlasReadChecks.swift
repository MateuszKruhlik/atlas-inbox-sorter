import Foundation

private func expect(_ condition: @autoclosure () throws -> Bool, _ label: String) throws {
    if try !condition() { throw CheckFailure.failed(label) }
}

private enum CheckFailure: Error { case failed(String) }

/// URL loading is intercepted in memory; every possible URL is claimed, so no socket opens.
private final class SyntheticProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let params = payload?["params"] as? [String: Any]
        let name = params?["name"] as? String
        let valid =
            request.url == AtlasLocalTransport.endpoint && request.httpMethod == "POST"
            && request.value(forHTTPHeaderField: "Authorization") == "Bearer SYNTHETIC_TOKEN"
            && request.value(forHTTPHeaderField: "Content-Type") == "application/json"
            && payload?["method"] as? String == "tools/call"
            && payload?["jsonrpc"] as? String == "2.0" && params?["arguments"] is [String: Any]
        let status: Int
        switch name {
        case "list_collections": status = 401
        case "search_items": status = 503
        default: status = 200
        }
        let body =
            name == "list_smart_folders"
            ? Data("PRIVATE_REMOTE_CONTENT".utf8)
            : try! JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1,
                "result": ["structuredContent": ["requestVerified": valid]],
            ])
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status,
                httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Synthetic in-memory MCP responses. No URLSession, Atlas data or real token is used.
private final class Fixture {
    var calls: [(String, [String: Any])] = []
    var library: [String: Any] = ["name": "Przykładowa biblioteka", "path": "/synthetic/library"]
    var collections: [[String: Any]] = [["name": "Inbox", "id": "synthetic-inbox"]]
    var page: [String: Any]
    var folders: [String: Any] = ["smart_folders": [["name": "Motion"], ["name": "Typography"]]]
    var folderFailure = false
    var connectionFailure = false
    var changedLibrary = false

    init(total: Int = 12) {
        page = [
            "total_matches": total,
            "items": (0..<min(total, 10)).map { index in
                [
                    "id": "synthetic-\(index)", "name": "Karta \(index)", "kind": "link", "tags": ["motion"],
                    "source_url": "https://example.invalid/do-not-open", "path": "/do-not-read/media.mov",
                ] as [String: Any]
            },
        ]
    }

    func call(_ name: String, _ arguments: [String: Any]) async throws -> [String: Any] {
        calls.append((name, arguments))
        if connectionFailure { throw URLError(.cannotConnectToHost) }
        switch name {
        case "library_info":
            if changedLibrary && calls.count > 1 {
                return ["name": "Inna biblioteka", "path": "/synthetic/other"]
            }
            return library
        case "list_collections": return ["collections": collections]
        case "search_items": return page
        case "list_smart_folders":
            if folderFailure { throw AtlasReadError.toolFailed }
            return folders
        default: throw CheckFailure.failed("Unexpected tool: \(name)")
        }
    }
}

@main
struct AtlasReadChecks {
    static func main() async throws {
        try await run()
    }

    private static func run() async throws {
        var checks = 0
        let fixture = Fixture()
        let summary = try await AtlasRead.read(call: fixture.call)
        try expect(summary.name == "Przykładowa biblioteka" && summary.total == 12, "library and Inbox total")
        try expect(summary.items.count == 10 && summary.items[0].title == "Karta 0", "ten-card preview")
        try expect(
            summary.items[0].kind == "link" && summary.items[0].tags == ["motion"], "allowed card metadata")
        try expect(summary.folders == ["Motion", "Typography"], "smart folder names")
        try expect(
            fixture.calls.map(\.0) == [
                "library_info", "list_collections", "search_items", "list_smart_folders", "library_info",
            ], "read-only tool sequence")
        let arguments = fixture.calls[2].1
        try expect(
            arguments["limit"] as? Int == 10 && arguments["offset"] as? Int == 0
                && arguments["collection"] as? String == "synthetic-inbox", "Inbox-only bounded request")
        checks += 6

        let empty = Fixture(total: 0)
        let emptySummary = try await AtlasRead.read(call: empty.call)
        try expect(emptySummary.total == 0 && emptySummary.items.isEmpty, "confirmed empty Inbox")
        checks += 1

        for unavailable in [true, false] {
            let optional = Fixture(total: 1)
            optional.folderFailure = unavailable
            if !unavailable { optional.folders = ["unexpected": "format"] }
            let result = try await AtlasRead.read(call: optional.call)
            try expect(result.total == 1 && result.folders.isEmpty, "optional smart folders")
            checks += 1
        }

        let disconnected = Fixture()
        disconnected.connectionFailure = true
        try await fails(disconnected, expected: .connection)
        let changed = Fixture()
        changed.changedLibrary = true
        try await fails(changed, expected: .libraryChanged)
        let absent = Fixture()
        absent.collections = []
        try await fails(absent, expected: .inboxUnavailable)
        let duplicate = Fixture()
        duplicate.collections.append(["name": "Inbox", "id": "another-inbox"])
        try await fails(duplicate, expected: .inboxUnavailable)
        let custom = Fixture()
        custom.collections[0]["is_system"] = false
        try await fails(custom, expected: .inboxUnavailable)
        checks += 5

        let broken: [[String: Any]] = [
            [:], ["total_matches": true, "items": []], ["total_matches": -1, "items": []],
            ["total_matches": 1.5, "items": []], ["total_matches": 1, "items": []],
            ["total_matches": 0, "items": [["id": "extra"]]],
            ["total_matches": 1, "items": [["id": "one", "name": "Title", "kind": "link", "tags": "wrong"]]],
            ["total_matches": 1, "items": [["id": "one", "name": "", "kind": "link", "tags": []]]],
            [
                "total_matches": 2,
                "items": Array(
                    repeating: ["id": "same", "name": "Title", "kind": "link", "tags": []] as [String: Any],
                    count: 2),
            ],
        ]
        for page in broken {
            let invalid = Fixture()
            invalid.page = page
            try await fails(invalid, expected: .invalidResponse)
            checks += 1
        }

        let structured = try json([
            "jsonrpc": "2.0", "id": 1, "result": ["structuredContent": ["name": "Synthetic"]],
        ])
        try expect(try AtlasLocalTransport.decode(structured)["name"] as? String == "Synthetic", "structured MCP")
        let content = try json(["name": "Synthetic"])
        let envelope = try json([
            "jsonrpc": "2.0", "id": 1,
            "result": ["content": [["type": "text", "text": String(decoding: content, as: UTF8.self)]]],
        ])
        try expect(try AtlasLocalTransport.decode(envelope)["name"] as? String == "Synthetic", "text MCP")
        let sse = Data(("event: message\ndata: " + String(decoding: envelope, as: UTF8.self) + "\n\n").utf8)
        try expect(try AtlasLocalTransport.decode(sse)["name"] as? String == "Synthetic", "SSE MCP")
        checks += 3

        for invalid in [
            Data("SECRET invalid".utf8), try json(["jsonrpc": "2.0", "id": 1, "error": ["message": "SECRET"]]),
            try json(["jsonrpc": "2.0", "id": 1, "result": ["isError": true, "content": "SECRET"]]),
            try json(["jsonrpc": "2.0", "id": 2, "result": ["structuredContent": [:]]]),
            try json(["jsonrpc": "2.0", "id": 1, "result": ["content": [["type": "text", "text": "[]"]]]]),
        ] {
            do {
                _ = try AtlasLocalTransport.decode(invalid)
                throw CheckFailure.failed("Invalid MCP accepted")
            } catch let error as AtlasReadError {
                try expect(!error.localizedDescription.contains("SECRET"), "server content omitted from errors")
            }
            checks += 1
        }

        let config = AtlasLocalTransport.configuration()
        try expect(
            config.httpCookieStorage == nil && !config.httpShouldSetCookies
                && config.urlCredentialStorage == nil && config.urlCache == nil, "no persistent state")
        try expect(config.connectionProxyDictionary?.isEmpty == true, "no proxy")
        try expect(
            config.timeoutIntervalForRequest == 6 && config.timeoutIntervalForResource == 8, "bounded timeout")
        try expect(
            AtlasLocalTransport.endpoint.absoluteString == "http://127.0.0.1:50473/mcp", "fixed loopback endpoint"
        )
        checks += 4

        let transport = AtlasLocalTransport(token: "SYNTHETIC_TOKEN")
        defer { transport.session.invalidateAndCancel() }
        // Direct delegate invocation verifies redirects are rejected without making any request.
        let redirect = HTTPURLResponse(
            url: AtlasLocalTransport.endpoint, statusCode: 307, httpVersion: nil,
            headerFields: ["Location": "https://example.invalid"])!
        let task = transport.session.dataTask(with: AtlasLocalTransport.endpoint)  // Never resumed.
        var redirected = true
        transport.urlSession(
            transport.session, task: task, willPerformHTTPRedirection: redirect,
            newRequest: URLRequest(url: URL(string: "https://example.invalid")!)
        ) { redirected = $0 != nil }
        try expect(!redirected, "no redirects")
        do {
            _ = try await transport.call("add_tags", arguments: [:])
            throw CheckFailure.failed("Mutation tool accepted")
        } catch is AtlasReadError { checks += 1 }
        checks += 1

        let interceptedConfig = AtlasLocalTransport.configuration()
        interceptedConfig.protocolClasses = [SyntheticProtocol.self]
        let intercepted = AtlasLocalTransport(token: "SYNTHETIC_TOKEN", configuration: interceptedConfig)
        defer { intercepted.session.invalidateAndCancel() }
        let response = try await intercepted.call("library_info", arguments: [:])
        try expect(response["requestVerified"] as? Bool == true, "request URL, headers and JSON-RPC body")
        checks += 1
        for (tool, expected) in [
            ("list_collections", AtlasReadError.unauthorized),
            ("search_items", .connection), ("list_smart_folders", .invalidResponse),
        ] {
            do {
                _ = try await intercepted.call(tool, arguments: [:])
                throw CheckFailure.failed("Expected transport failure")
            } catch let error as AtlasReadError {
                try expect(
                    error.localizedDescription == expected.localizedDescription, "safe HTTP/format failure")
                try expect(
                    !error.localizedDescription.contains("PRIVATE_REMOTE_CONTENT"), "no server body in error")
                checks += 1
            }
        }

        let tokenURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("atlas-read-test-\(UUID().uuidString)")
        try Data("  SYNTHETIC_TOKEN\n".utf8).write(to: tokenURL, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: tokenURL) }
        try expect(
            try AtlasRead.readToken(environment: ["ATLAS_MCP_TOKEN_FILE": tokenURL.path]) == "SYNTHETIC_TOKEN",
            "explicit token path and trim")
        try Data("\n".utf8).write(to: tokenURL)
        do {
            _ = try AtlasRead.readToken(environment: ["ATLAS_MCP_TOKEN_FILE": tokenURL.path])
            throw CheckFailure.failed("Empty token accepted")
        } catch is AtlasReadError { checks += 1 }
        checks += 1

        print("PASS: \(checks) synthetic Atlas read checks; no network or private Atlas data used.")
    }

    private static func json(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func fails(_ fixture: Fixture, expected: AtlasReadError) async throws {
        do {
            _ = try await AtlasRead.read(call: fixture.call)
            throw CheckFailure.failed("Expected failure")
        } catch let error as AtlasReadError {
            try expect(error.localizedDescription == expected.localizedDescription, "safe error classification")
            try expect(!error.localizedDescription.contains("synthetic"), "no paths or remote details")
        }
    }
}
