import Foundation
import Network

public struct IncomingBookmarkPayload: Codable, Sendable {
    public var url: String
    public var title: String?
    public var collectionId: String?
    public var tags: [String]?
    public var note: String?
}

public struct LocalMetaResponse: Codable, Sendable {
    public struct CollectionDTO: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var colorHex: String
        public var parentId: String?
        public var depth: Int

        public init(
            id: String,
            name: String,
            colorHex: String,
            parentId: String? = nil,
            depth: Int = 0
        ) {
            self.id = id
            self.name = name
            self.colorHex = colorHex
            self.parentId = parentId
            self.depth = depth
        }
    }
    public var collections: [CollectionDTO]
    public var tags: [String]

    public init(collections: [CollectionDTO], tags: [String]) {
        self.collections = collections
        self.tags = tags
    }

    /// Builds a depth-first, hierarchically ordered list of regular collections for `/api/meta`,
    /// strictly excluding the staging "Importés" (and legacy "Import") root and all of its descendants.
    public static func orderedCollectionDTOs(from collections: [CollectionItem]) -> [CollectionDTO] {
        let byId = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })

        let importRootIds = Set(
            collections
                .filter { $0.parentId == nil && WeblocCategorizer.isImportRootName($0.name) }
                .map(\.id)
        )

        func isInsideImport(_ col: CollectionItem) -> Bool {
            var cur: CollectionItem? = col
            var hops = 0
            while let node = cur, hops < 32 {
                if importRootIds.contains(node.id) { return true }
                cur = node.parentId.flatMap { byId[$0] }
                hops += 1
            }
            return false
        }

        let regular = collections.filter { !isInsideImport($0) }
        let regularIds = Set(regular.map(\.id))

        let sortPredicate: (CollectionItem, CollectionItem) -> Bool = { a, b in
            if a.sortOrder != b.sortOrder {
                return a.sortOrder < b.sortOrder
            }
            let cmp = a.name.localizedCaseInsensitiveCompare(b.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return a.id < b.id
        }

        // Group children by parentId; any node whose parent does not exist in regular is treated as a root.
        var childrenByParent: [String?: [CollectionItem]] = [:]
        for col in regular {
            let effectiveParentId = col.parentId.flatMap { regularIds.contains($0) ? $0 : nil }
            childrenByParent[effectiveParentId, default: []].append(col)
        }
        for (key, list) in childrenByParent {
            childrenByParent[key] = list.sorted(by: sortPredicate)
        }

        var result: [CollectionDTO] = []
        var visited = Set<String>()

        func visit(_ col: CollectionItem, depth: Int) {
            guard !visited.contains(col.id) else { return }
            visited.insert(col.id)
            result.append(CollectionDTO(
                id: col.id,
                name: col.name,
                colorHex: col.colorHex,
                parentId: col.parentId,
                depth: depth
            ))
            for child in (childrenByParent[col.id] ?? []) {
                visit(child, depth: depth + 1)
            }
        }

        for root in (childrenByParent[nil] ?? []) {
            visit(root, depth: 0)
        }
        // Fallback for any disconnected cycle
        for col in regular.sorted(by: sortPredicate) where !visited.contains(col.id) {
            visit(col, depth: 0)
        }

        return result
    }
}

/// Loopback-only (127.0.0.1:48321) HTTP micro-server feeding collections/tags
/// to the local Brave/YouTube browser extension and accepting instant bookmark saves.
public final class LocalAPIServer: @unchecked Sendable {
    public static let defaultPort: UInt16 = 48321

    private let port: UInt16
    private let queue = DispatchQueue(label: "fr.lehuen.bmdrop.localapi", qos: .userInitiated)
    private var listener: NWListener?

    private let metaProvider: @Sendable () -> LocalMetaResponse
    private let saveHandler: @Sendable (IncomingBookmarkPayload) -> Void

    public init(
        port: UInt16 = LocalAPIServer.defaultPort,
        metaProvider: @escaping @Sendable () -> LocalMetaResponse,
        saveHandler: @escaping @Sendable (IncomingBookmarkPayload) -> Void
    ) {
        self.port = port
        self.metaProvider = metaProvider
        self.saveHandler = saveHandler
    }

    public func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host.ipv4(.loopback),
                port: NWEndpoint.Port(rawValue: port)!
            )
            let newListener = try NWListener(using: params)
            newListener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            newListener.start(queue: queue)
            self.listener = newListener
        } catch {
            // Port might already be in use by another instance; silently skip.
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, let requestText = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let response = self.route(requestText: requestText)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    private func route(requestText: String) -> Data {
        let parts = requestText.components(separatedBy: "\r\n\r\n")
        let headerBlock = parts.first ?? ""
        let bodyString = parts.count > 1 ? parts.dropFirst().joined(separator: "\r\n\r\n") : ""
        let firstLine = headerBlock.components(separatedBy: "\r\n").first ?? ""
        let tokens = firstLine.split(separator: " ")
        guard tokens.count >= 2 else {
            return httpResponse(status: "400 Bad Request", body: Data("{\"error\":\"bad_request\"}".utf8))
        }
        let method = String(tokens[0]).uppercased()
        let path = String(tokens[1])

        if method == "OPTIONS" {
            return httpResponse(status: "204 No Content", body: Data())
        }

        if method == "GET" && path == "/api/meta" {
            let meta = metaProvider()
            let json = (try? JSONEncoder().encode(meta)) ?? Data("{\"collections\":[],\"tags\":[]}".utf8)
            return httpResponse(status: "200 OK", body: json)
        }

        if method == "GET" && path.hasPrefix("/embed/youtube") {
            let html = buildYouTubeEmbedHTML(path: path)
            return httpResponse(status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }

        if method == "POST" && path == "/api/bookmarks" {
            guard let bodyData = bodyString.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(IncomingBookmarkPayload.self, from: bodyData),
                  !payload.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return httpResponse(status: "400 Bad Request", body: Data("{\"error\":\"invalid_payload\"}".utf8))
            }
            saveHandler(payload)
            return httpResponse(status: "200 OK", body: Data("{\"ok\":true}".utf8))
        }

        return httpResponse(status: "404 Not Found", body: Data("{\"error\":\"not_found\"}".utf8))
    }

    private func buildYouTubeEmbedHTML(path: String) -> String {
        let comps = URLComponents(string: "http://127.0.0.1:\(port)\(path)")
        let rawId = comps?.queryItems?.first(where: { $0.name == "v" })?.value ?? ""
        let safeId = rawId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let start = Int(comps?.queryItems?.first(where: { $0.name == "start" })?.value ?? "") ?? 0
        let autoplay = (comps?.queryItems?.first(where: { $0.name == "autoplay" })?.value ?? "0") == "1" ? 1 : 0

        var src = "https://www.youtube.com/embed/\(safeId)?rel=0&playsinline=1&enablejsapi=1&origin=http://localhost:\(port)"
        if start > 0 { src += "&start=\(start)" }
        if autoplay == 1 { src += "&autoplay=1" }

        return """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="utf-8">
            <meta name="referrer" content="strict-origin-when-cross-origin">
            <style>
                html, body, #yt-frame { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; border: 0; display: block; }
            </style>
        </head>
        <body>
            <iframe
                id="yt-frame"
                src="\(src)"
                referrerpolicy="strict-origin-when-cross-origin"
                allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share; fullscreen"
                allowfullscreen>
            </iframe>
            <script src="https://www.youtube.com/iframe_api"></script>
            <script>
                window.bmdropPlayer = null;
                window.bmdropPendingSeek = null;

                function onYouTubeIframeAPIReady() {
                    window.bmdropPlayer = new YT.Player('yt-frame', {
                        events: {
                            onReady: function(e) {
                                if (window.bmdropPendingSeek !== null) {
                                    e.target.seekTo(window.bmdropPendingSeek, true);
                                    e.target.playVideo();
                                    window.bmdropPendingSeek = null;
                                }
                            }
                        }
                    });
                }

                window.bmdropGetTime = function() {
                    try {
                        if (window.bmdropPlayer && typeof window.bmdropPlayer.getCurrentTime === 'function') {
                            return Math.floor(window.bmdropPlayer.getCurrentTime() || 0);
                        }
                    } catch (e) {}
                    return 0;
                };

                window.bmdropSeekTo = function(sec) {
                    try {
                        if (window.bmdropPlayer && typeof window.bmdropPlayer.seekTo === 'function') {
                            window.bmdropPlayer.seekTo(sec, true);
                            window.bmdropPlayer.playVideo();
                            return true;
                        }
                    } catch (e) {}
                    window.bmdropPendingSeek = sec;
                    return false;
                };
            </script>
        </body>
        </html>
        """
    }

    private func httpResponse(status: String, contentType: String = "application/json; charset=utf-8", body: Data) -> Data {
        var headers = "HTTP/1.1 \(status)\r\n"
        headers += "Content-Type: \(contentType)\r\n"
        headers += "Content-Length: \(body.count)\r\n"
        headers += "Access-Control-Allow-Origin: *\r\n"
        headers += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        headers += "Access-Control-Allow-Headers: Content-Type\r\n"
        headers += "Access-Control-Allow-Private-Network: true\r\n"
        headers += "Connection: close\r\n\r\n"
        var result = Data(headers.utf8)
        result.append(body)
        return result
    }
}
