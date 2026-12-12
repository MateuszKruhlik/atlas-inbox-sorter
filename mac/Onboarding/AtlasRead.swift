import CoreFoundation
import Foundation

struct LibrarySummary: Sendable {
    let name: String
    /// Total number of cards in Inbox, including those outside the ten-card preview.
    let total: Int
    let items: [InboxSummary]
    let folders: [String]
}

struct InboxSummary: Sendable {
    let title: String
    let kind: String
    let tags: [String]
}

/// No work starts until the caller explicitly invokes fetch(). No Atlas write tools exist here.
struct AtlasRead {
    static func fetch() async throws -> LibrarySummary {
        let token = try readToken()
        let transport = AtlasLocalTransport(token: token)
        defer { transport.session.invalidateAndCancel() }
        return try await read { name, arguments in
            try await transport.call(name, arguments: arguments)
        }
    }

    // Internal seam for deterministic checks. It never reads a token or opens a connection.
    static func read(call: (String, [String: Any]) async throws -> [String: Any]) async throws -> LibrarySummary {
        do {
            try Task.checkCancellation()
            let library = try await call("library_info", [:])
            let name = try nonemptyString(library["name"])
            let path = try nonemptyString(library["path"])
            let inventory = try await call("list_collections", [:])
            guard let collections = inventory["collections"] as? [[String: Any]] else {
                throw AtlasReadError.invalidResponse
            }
            let matches = collections.filter { ($0["name"] as? String) == "Inbox" }
            guard matches.count == 1, matches[0]["is_system"] as? Bool != false else {
                throw AtlasReadError.inboxUnavailable
            }
            // The repository resolves Inbox by exact name. It does not specify a system marker.
            let inbox = try nonemptyString(matches[0]["id"])
            let page = try await call(
                "search_items",
                [
                    "collection": inbox, "limit": 10, "offset": 0,
                    "sort": "date_added", "order": "asc", "verbose": true,
                ])
            guard let count = page["total_matches"] as? NSNumber,
                CFGetTypeID(count) != CFBooleanGetTypeID(),
                count.doubleValue >= 0, count.doubleValue < Double(Int.max),
                count.doubleValue.rounded(.towardZero) == count.doubleValue,
                let rows = page["items"] as? [[String: Any]],
                rows.count == min(count.intValue, 10)
            else {
                throw AtlasReadError.invalidResponse
            }
            var ids = Set<String>()
            let items = try rows.map { row in
                let id = try nonemptyString(row["id"])
                guard ids.insert(id).inserted, let tags = row["tags"] as? [String] else {
                    throw AtlasReadError.invalidResponse
                }
                return InboxSummary(
                    title: try nonemptyString(row["name"]),
                    kind: try nonemptyString(row["kind"]), tags: tags)
            }
            var folders: [String] = []
            do {
                let result = try await call("list_smart_folders", [:])
                if let rows = result["smart_folders"] as? [[String: Any]] {
                    folders = try rows.map { try nonemptyString($0["name"]) }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Optional capability; the final library read still verifies the connection.
            }
            let finalLibrary = try await call("library_info", [:])
            guard try nonemptyString(finalLibrary["name"]) == name,
                try nonemptyString(finalLibrary["path"]) == path
            else {
                throw AtlasReadError.libraryChanged
            }
            try Task.checkCancellation()
            return LibrarySummary(name: name, total: count.intValue, items: items, folders: folders)
        } catch is CancellationError {
            throw AtlasReadError.cancelled
        } catch let error as AtlasReadError {
            throw error
        } catch {
            throw AtlasReadError.connection
        }
    }

    static func readToken(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> String {
        let path =
            environment["ATLAS_MCP_TOKEN_FILE"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Atlas/.mcp-token")
        guard let raw = try? String(contentsOf: path, encoding: .utf8) else {
            throw AtlasReadError.token
        }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains("\r"), !token.contains("\n") else {
            throw AtlasReadError.token
        }
        return token
    }

    private static func nonemptyString(_ value: Any?) throws -> String {
        guard let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AtlasReadError.invalidResponse
        }
        return text
    }
}

enum AtlasReadError: LocalizedError {
    case token, connection, unauthorized, invalidResponse, toolFailed, inboxUnavailable, libraryChanged, cancelled

    var errorDescription: String? {
        switch self {
        case .token:
            return
                "Nie można odczytać klucza połączenia Atlasu. Otwórz Atlas, włącz połączenie lokalne i spróbuj ponownie."
        case .connection:
            return "Nie udało się połączyć z Atlasem. Otwórz Atlas, wybierz bibliotekę i spróbuj ponownie."
        case .unauthorized:
            return
                "Atlas nie przyjął klucza połączenia. Sprawdź otwartą bibliotekę i połączenie lokalne, potem spróbuj ponownie."
        case .invalidResponse: return "Atlas zwrócił niepełne lub nieprawidłowe dane. Spróbuj ponownie."
        case .toolFailed:
            return "Atlas nie udostępnił danych podglądu. Sprawdź połączenie lokalne i spróbuj ponownie."
        case .inboxUnavailable:
            return
                "Nie można jednoznacznie odnaleźć Inboxu w Atlasie. Sprawdź wybraną bibliotekę i spróbuj ponownie."
        case .libraryChanged: return "Biblioteka Atlasu zmieniła się podczas odczytu. Spróbuj ponownie."
        case .cancelled: return "Odczyt został przerwany. Możesz spróbować ponownie."
        }
    }
}

/// Ephemeral, fixed loopback transport. No proxies, redirects, cookies, credentials or cache.
final class AtlasLocalTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let endpoint = URL(string: "http://127.0.0.1:50473/mcp")!
    private let token: String
    private(set) var session: URLSession!

    init(token: String, configuration: URLSessionConfiguration = AtlasLocalTransport.configuration()) {
        self.token = token
        super.init()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 8
        return config
    }

    func call(_ name: String, arguments: [String: Any]) async throws -> [String: Any] {
        guard ["library_info", "list_collections", "search_items", "list_smart_folders"].contains(name) else {
            throw AtlasReadError.toolFailed
        }
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": name, "arguments": arguments],
        ])
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AtlasReadError.invalidResponse }
            if http.statusCode == 401 || http.statusCode == 403 { throw AtlasReadError.unauthorized }
            guard http.statusCode == 200 else { throw AtlasReadError.connection }
            return try Self.decode(data)
        } catch let error as AtlasReadError {
            throw error
        } catch {
            throw Task.isCancelled ? AtlasReadError.cancelled : AtlasReadError.connection
        }
    }

    static func decode(_ data: Data) throws -> [String: Any] {
        do {
            guard data.count <= 2_000_000, var raw = String(data: data, encoding: .utf8) else {
                throw AtlasReadError.invalidResponse
            }
            if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("event:")
                || raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("data:")
            {
                raw = raw.components(separatedBy: .newlines).filter { $0.hasPrefix("data:") }
                    .map { String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            }
            guard let envelope = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                envelope["jsonrpc"] as? String == "2.0", envelope["id"] as? Int == 1
            else {
                throw AtlasReadError.invalidResponse
            }
            if envelope["error"] != nil { throw AtlasReadError.toolFailed }
            guard let result = envelope["result"] as? [String: Any] else { throw AtlasReadError.invalidResponse }
            if result["isError"] as? Bool == true { throw AtlasReadError.toolFailed }
            if let value = result["structuredContent"] as? [String: Any] { return value }
            guard let blocks = result["content"] as? [[String: Any]] else { throw AtlasReadError.invalidResponse }
            let text = blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined(separator: "\n")
            guard let value = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                throw AtlasReadError.invalidResponse
            }
            return value
        } catch let error as AtlasReadError {
            throw error
        } catch {
            throw AtlasReadError.invalidResponse
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}
