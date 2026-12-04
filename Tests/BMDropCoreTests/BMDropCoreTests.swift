import BMDropCore
import Foundation

struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "", line: Int = #line) throws {
    if actual != expected {
        throw TestFailure(description: "Ligne \(line) (\(label)) : attendu \(expected), obtenu \(actual)")
    }
}

func assertTrue(_ condition: Bool, _ label: String = "", line: Int = #line) throws {
    if !condition {
        throw TestFailure(description: "Ligne \(line) (\(label)) : condition fausse")
    }
}

@main
struct BMDropCoreTestRunner {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("CRUD signets, collections, tags, corbeille et FTS5", testDatabaseCRUDAndFTS),
            ("Extraction des identifiants YouTube sur tous les formats", testYouTubeIDExtraction),
            ("Extraction des métadonnées OpenGraph et HTML", testHTMLMetadataParsing),
            ("Export et Import JSON + Netscape/Raindrop HTML", testImportExportRoundTrip),
            ("Durée YouTube, Archive hors-ligne FTS5 et filtre Liens morts", testProFeatures),
            ("Statut Vu/À regarder et Playlists YouTube", testWatchedAndPlaylists),
            ("Scan récursif .webloc (XML/binaire), pré-classement collections existantes et LLM parser", testWeblocScanAndCategorization),
            ("Déplacement hiérarchique de collections et protection anti-cycle", testMoveCollectionHierarchy),
            ("Suppression globale d'un tag et resynchronisation FTS5", testDeleteTagAndFTSSync),
            ("Chaînes YouTube : détection des liens de chaîne et filtre", testYouTubeChannels),
            ("Suppression de tous les tags et resynchronisation FTS5", testDeleteAllTags),
            ("Import direct des favoris Chrome et Safari", testBrowserImport),
            ("Extension navigateur : détection par profil et mise à jour du dossier", testBrowserExtension),
            ("API locale /api/meta : arborescence triée et exclusion de Importés", testLocalMetaOrderedCollections),
            ("Téléchargement vidéo HD : détection outils, versions ffmpeg et parsing yt-dlp", testVideoDownloader),
            ("Évaluation par étoiles (0-5) : persistance SQLite, bornage, tri et JSON", testStarRating)
        ]

        var passed = 0
        var failed = 0

        for (name, test) in tests {
            do {
                try test()
                print("  ✅ \(name)")
                passed += 1
            } catch {
                print("  ❌ \(name) — \(error)")
                failed += 1
            }
        }

        print("\nRésultat : \(passed)/\(tests.count) tests réussis.")
        if failed > 0 {
            exit(1)
        }
    }

    static func makeTempDB() throws -> (DatabaseManager, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bmdrop-tests-\(UUID().uuidString)", isDirectory: true)
        let paths = LibraryPaths(rootDirectory: dir)
        let db = try DatabaseManager(paths: paths)
        return (db, dir)
    }

    static func testDatabaseCRUDAndFTS() throws {
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let col = try db.saveCollection(CollectionItem(name: "Vidéos Tech", icon: "play.rectangle.fill", colorHex: "#EF4444"))
        let subCol = try db.saveCollection(CollectionItem(name: "SwiftUI", parentId: col.id))
        let cols = try db.fetchCollections()
        try assertEqual(cols.count, 2, "nombre de collections")
        try assertEqual(subCol.parentId, col.id, "parentId sous-collection")

        let bm1 = try db.saveBookmark(Bookmark(
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            title: "Architecture Swift 6 et SQLite",
            excerpt: "Tutoriel complet sur le développement macOS natif",
            note: "À revoir pour BMDrop",
            author: "DevMac",
            mediaType: .video,
            collectionId: col.id,
            isFavorite: true,
            tags: ["swift", "macOS", "YouTube"]
        ))

        let bm2 = try db.saveBookmark(Bookmark(
            url: "https://raindrop.io/fr",
            title: "Raindrop.io — Gestionnaire de signets",
            mediaType: .link,
            collectionId: nil,
            tags: ["inspiration"]
        ))

        let counts = try db.fetchSidebarCounts()
        try assertEqual(counts.all, 2, "all")
        try assertEqual(counts.unsorted, 1, "unsorted")
        try assertEqual(counts.favorites, 1, "favorites")
        try assertEqual(counts.videos, 1, "videos")
        try assertEqual(counts.trash, 0, "trash")

        // FTS5 search without diacritics
        let searchByAccent = try db.fetchBookmarks(selection: .all, searchQuery: "developpement", sortOrder: .newestFirst)
        try assertEqual(searchByAccent.count, 1, "FTS5 diacritics")
        try assertEqual(searchByAccent.first?.id, bm1.id, "FTS5 matched bookmark")

        let searchByTag = try db.fetchBookmarks(selection: .tag("swift"), searchQuery: "", sortOrder: .newestFirst)
        try assertEqual(searchByTag.count, 1, "tag filter")
        try assertEqual(searchByTag.first?.id, bm1.id, "tag matched bookmark")

        // Trash & restore
        try db.moveBookmarkToTrash(id: bm2.id)
        try assertEqual(try db.fetchSidebarCounts().trash, 1, "trashed count")
        try assertEqual(try db.fetchSidebarCounts().all, 1, "active count after trash")

        try db.restoreBookmarkFromTrash(id: bm2.id)
        try assertEqual(try db.fetchSidebarCounts().trash, 0, "restored trash count")
        try assertEqual(try db.fetchSidebarCounts().all, 2, "restored all count")

        // Permanent deletion cleans up local thumbnail file
        let thumbFile = "\(bm1.id).jpg"
        let thumbURL = db.paths.thumbnailsDirectory.appendingPathComponent(thumbFile)
        try Data([0xFF, 0xD8, 0xFF]).write(to: thumbURL)
        var bm1WithThumb = bm1
        bm1WithThumb.thumbnailFile = thumbFile
        try db.saveBookmark(bm1WithThumb)
        try assertTrue(FileManager.default.fileExists(atPath: thumbURL.path), "thumbnail created")

        try db.deleteBookmarkPermanently(id: bm1.id)
        try assertTrue(!FileManager.default.fileExists(atPath: thumbURL.path), "thumbnail cleaned up")
    }

    static func testYouTubeIDExtraction() throws {
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"), "dQw4w9WgXcQ")
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://youtu.be/dQw4w9WgXcQ?t=42"), "dQw4w9WgXcQ")
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://www.youtube.com/shorts/abc123XYZ_9"), "abc123XYZ_9")
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://www.youtube.com/live/liveID_1234"), "liveID_1234")
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://music.youtube.com/watch?v=musicID1234"), "musicID1234")
        try assertEqual(MetadataFetcher.extractYouTubeVideoID(from: "https://example.com/watch?v=notyoutube"), nil)
    }

    static func testHTMLMetadataParsing() throws {
        let html = """
        <!doctype html>
        <html>
        <head>
            <title>Fallback Title</title>
            <meta property="og:title" content="BMDrop &amp; Raindrop &#39;Local&#39;" />
            <meta property="og:description" content="Gestion locale élégante de signets." />
            <meta property="og:image" content="/images/cover.jpg" />
            <meta property="og:type" content="article" />
        </head>
        <body></body>
        </html>
        """
        let baseURL = URL(string: "https://example.org/blog/post")!
        let parsed = MetadataFetcher.parseHTMLMetadata(html: html, baseURL: baseURL)

        try assertEqual(parsed.title, "BMDrop & Raindrop 'Local'", "og:title")
        try assertEqual(parsed.description, "Gestion locale élégante de signets.", "og:description")
        try assertEqual(parsed.imageURL?.absoluteString, "https://example.org/images/cover.jpg", "og:image")
        try assertEqual(parsed.mediaType, .article, "og:type")
    }

    static func testImportExportRoundTrip() throws {
        let (db1, dir1) = try makeTempDB()
        let (db2, dir2) = try makeTempDB()
        let (db3, dir3) = try makeTempDB()
        defer {
            try? FileManager.default.removeItem(at: dir1)
            try? FileManager.default.removeItem(at: dir2)
            try? FileManager.default.removeItem(at: dir3)
        }

        let col = try db1.saveCollection(CollectionItem(name: "Ressources"))
        try db1.saveBookmark(Bookmark(
            url: "https://youtu.be/dQw4w9WgXcQ",
            title: "Super Vidéo",
            note: "Note importante",
            mediaType: .video,
            collectionId: col.id,
            tags: ["video", "demo"]
        ))

        let jsonData = try ImportExportService.exportJSON(database: db1)
        let jsonSummary = try ImportExportService.importJSON(data: jsonData, into: db2)
        try assertEqual(jsonSummary.importedBookmarks, 1, "json importedBookmarks")
        try assertEqual(jsonSummary.createdCollections, 1, "json createdCollections")

        let html = try ImportExportService.exportNetscapeHTML(database: db1)
        let htmlSummary = try ImportExportService.importNetscapeHTML(html, into: db3)
        try assertEqual(htmlSummary.importedBookmarks, 1, "html importedBookmarks")
        try assertEqual(htmlSummary.createdCollections, 1, "html createdCollections")

        let imported = try db3.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst)
        try assertEqual(imported.first?.tags.sorted(), ["demo", "video"], "html tags")
        try assertEqual(imported.first?.mediaType, .video, "html youtube mediaType")
    }

    static func testProFeatures() throws {
        // 1. YouTube duration parsing
        let ytJSON = #"{"videoDetails":{"lengthSeconds":"3725"}}"#
        try assertEqual(MetadataFetcher.parseYouTubeDurationSeconds(fromHTML: ytJSON), 3725, "lengthSeconds")

        let ytISO = #"<meta itemprop="duration" content="PT12M34S">"#
        try assertEqual(MetadataFetcher.parseYouTubeDurationSeconds(fromHTML: ytISO), 754, "ISO duration")

        let bmDur = Bookmark(url: "https://youtu.be/abc12345678", title: "Test", durationSeconds: 3725)
        try assertEqual(bmDur.formattedDuration, "1:02:05", "formattedDuration")

        // 2. Offline Reader text extraction + FTS5 indexing + Broken filter
        let html = """
        <html><body>
          <nav>Menu bruit</nav>
          <article>
            <h1>Architecture Locale</h1>
            <p>BMDrop sauvegarde vos connaissances en local avec SQLite FTS5.</p>
            <script>console.log('ignored');</script>
          </article>
        </body></html>
        """
        let extracted = ArticleArchiver.extractReadableText(fromHTML: html)
        try assertTrue(extracted.contains("# Architecture Locale"), "heading extracted")
        try assertTrue(extracted.contains("connaissances en local"), "paragraph extracted")
        try assertTrue(!extracted.contains("Menu bruit"), "nav stripped")
        try assertTrue(!extracted.contains("ignored"), "script stripped")

        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let saved = try db.saveBookmark(Bookmark(
            url: "https://example.org/article",
            title: "Mon Article",
            isBroken: true,
            durationSeconds: 754,
            archivedText: extracted,
            archivedAt: Date()
        ))

        let ftsHits = try db.fetchBookmarks(selection: .all, searchQuery: "connaissances", sortOrder: .newestFirst)
        try assertEqual(ftsHits.count, 1, "FTS5 searches inside archivedText")
        try assertEqual(ftsHits.first?.id, saved.id, "FTS5 archivedText match")

        let brokenHits = try db.fetchBookmarks(selection: .broken, searchQuery: "", sortOrder: .newestFirst)
        try assertEqual(brokenHits.count, 1, "broken filter")
        try assertEqual(try db.fetchSidebarCounts().broken, 1, "broken sidebar count")
    }

    static func testWatchedAndPlaylists() throws {
        // 1. Playlist ID extraction & Atom feed parsing
        let pid = YouTubePlaylistImporter.extractPlaylistID(from: "https://www.youtube.com/playlist?list=PL1234567890ABCDEF")
        try assertEqual(pid, "PL1234567890ABCDEF", "playlist ID")
        try assertEqual(YouTubePlaylistImporter.extractPlaylistID(from: "https://www.youtube.com/watch?v=abc12345678&list=PL1234567890"), nil, "watch URL is not playlist-only")

        let xml = """
        <feed>
          <title>Cours SwiftUI</title>
          <entry>
            <yt:videoId>vid11111111</yt:videoId>
            <title>Leçon 1 &amp; Bases</title>
            <author><name>ProfMac</name></author>
          </entry>
          <entry>
            <yt:videoId>vid22222222</yt:videoId>
            <title>Leçon 2</title>
            <author><name>ProfMac</name></author>
          </entry>
        </feed>
        """
        let info = YouTubePlaylistImporter.parseAtomFeedXML(xml, playlistID: "PL1234567890ABCDEF")
        try assertEqual(info.title, "Cours SwiftUI", "playlist title")
        try assertEqual(info.videos.count, 2, "playlist video count")
        try assertEqual(info.videos.first?.title, "Leçon 1 & Bases", "playlist video title")

        // 2. Watched / To Watch filter
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let col = try db.saveCollection(CollectionItem(name: "Sciences"))
        let bm = Bookmark(
            url: "https://www.youtube.com/watch?v=arte1234567",
            title: "Documentaire Espace",
            author: "ARTE Découverte",
            mediaType: .video,
            collectionId: col.id
        )
        var saved = try db.saveBookmark(bm)
        try assertEqual(try db.fetchSidebarCounts().toWatch, 1, "toWatch count before watching")

        saved.isWatched = true
        try db.saveBookmark(saved)
        try assertEqual(try db.fetchSidebarCounts().toWatch, 0, "toWatch count after watching")
    }

    static func testWeblocScanAndCategorization() throws {
        let (db, dbDir) = try makeTempDB()
        let dropDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bmdrop-webloc-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: dbDir)
            try? FileManager.default.removeItem(at: dropDir)
        }

        let fm = FileManager.default
        let subDev = dropDir.appendingPathComponent("MesLiensDev", isDirectory: true)
        let subPerso = dropDir.appendingPathComponent("Généalogie", isDirectory: true)
        try fm.createDirectory(at: subDev, withIntermediateDirectories: true)
        try fm.createDirectory(at: subPerso, withIntermediateDirectories: true)

        // 1. XML .webloc (GitHub)
        let xmlData = try PropertyListSerialization.data(
            fromPropertyList: ["URL": "https://github.com/apple/swift"],
            format: .xml,
            options: 0
        )
        try xmlData.write(to: subDev.appendingPathComponent("Swift Repo.webloc"))

        // 2. Binary .webloc (YouTube music cover)
        let binData = try PropertyListSerialization.data(
            fromPropertyList: ["URL": "https://www.youtube.com/watch?v=u1-bg4Pn_7k"],
            format: .binary,
            options: 0
        )
        try binData.write(to: dropDir.appendingPathComponent("Sweet Love cover music.webloc"))

        // 3. Unknown domain inside a meaningful subfolder ("Plongée")
        let subData = try PropertyListSerialization.data(
            fromPropertyList: ["URL": "https://club-inconnu.example.org/sorties"],
            format: .xml,
            options: 0
        )
        try subData.write(to: subPerso.appendingPathComponent("Sorties Mer.webloc"))

        // Create existing user collections (hierarchical) + sample bookmark so context excludes "Import"
        let musicCol = try db.saveCollection(CollectionItem(name: "Musique", icon: "music.note", colorHex: "#EC4899"))
        let techCol = try db.saveCollection(CollectionItem(name: "Technologie", icon: "cpu.fill", colorHex: "#3B82F6"))
        let devCol = try db.saveCollection(CollectionItem(name: "Swift", parentId: techCol.id, icon: "terminal.fill", colorHex: "#3B82F6"))
        let importCol = try db.saveCollection(CollectionItem(name: "Import"))
        _ = try db.saveCollection(CollectionItem(name: "OldImportSub", parentId: importCol.id))
        try db.saveBookmark(Bookmark(url: "https://example.org/jazz", title: "Jazz Live", collectionId: musicCol.id))

        let contexts = WeblocCategorizer.buildExistingCollectionContexts(from: db)
        try assertEqual(contexts.count, 3, "Import and its sub-collections excluded from existing contexts")
        let swiftCtx = contexts.first { $0.id == devCol.id }
        try assertEqual(swiftCtx?.parentPath, "Technologie", "Sub-collection carries parentPath")
        try assertTrue(swiftCtx?.isLeaf == true, "Sub-collection isLeaf")
        let techCtx = contexts.first { $0.id == techCol.id }
        try assertTrue(techCtx?.isLeaf == false, "Parent collection is not a leaf")
        let musicCtx = contexts.first { $0.id == musicCol.id }
        try assertEqual(musicCtx?.sampleTitles, ["Jazz Live"], "Sample titles loaded for LLM context")

        // Verify generalist model is preferred over *-coder model
        let preferred = LocalLLMCategorizer.preferredModel(from: ["qwen2.5-coder:7b", "qwen2.5:7b"], savedModel: nil)
        try assertEqual(preferred, "qwen2.5:7b", "Prefers generalist qwen2.5:7b over qwen2.5-coder:7b")

        // Pre-insert GitHub URL to verify duplicate detection
        try db.saveBookmark(Bookmark(url: "https://github.com/apple/swift", title: "Existing Swift", collectionId: devCol.id))

        let scan = WeblocScanner.scan(urls: [dropDir], database: db)
        try assertEqual(scan.items.count, 3, "3 .webloc files scanned recursively")
        let ghItem = scan.items.first { $0.domain == "github.com" }
        try assertTrue(ghItem?.isDuplicate == true, "GitHub duplicate detected")
        try assertTrue(ghItem?.isSelected == false, "Duplicate deselected by default")

        let categorizer = WeblocCategorizer()
        let categorized = categorizer.categorize(items: scan.items, existingCollections: contexts)

        let catByTitle = Dictionary(uniqueKeysWithValues: categorized.map { ($0.title, $0.suggestedCategory) })
        try assertEqual(catByTitle["Swift Repo"], "Swift", "Matched existing Swift collection")
        try assertEqual(catByTitle["Sorties Mer"], "Généalogie", "Unknown site inherits meaningful subfolder name")

        // Test parent collection recursive query (Import -> sub-collections)
        let importSub = try db.saveCollection(CollectionItem(name: "Swift", parentId: importCol.id))
        try db.saveBookmark(Bookmark(url: "https://swift.org", title: "Swift.org", collectionId: importSub.id))
        let underImport = try db.fetchBookmarks(selection: .collection(importCol.id), searchQuery: "", sortOrder: .newestFirst)
        try assertEqual(underImport.count, 1, "Selecting Import shows items in Import > <Catégorie>")

        // Test LocalLLMCategorizer JSON parser (items + explicit suggested_new_categories)
        let llmOutput = """
        ```json
        {
          "items":[{"index":0,"category":"Swift","is_new":false,"tags":["swift","open-source"]}],
          "suggested_new_categories":[{"name":"Électronique","reason":"Circuits numériques","indices":[0]}]
        }
        ```
        """
        let parsedLLM = try LocalLLMCategorizer.parseLLMFullResponse(llmOutput)
        try assertEqual(parsedLLM.items.count, 1, "LLM parsed count")
        try assertEqual(parsedLLM.items.first?.category, "Swift", "LLM parsed category")
        try assertEqual(parsedLLM.items.first?.tags, ["swift", "open-source"], "LLM parsed tags")
        try assertEqual(parsedLLM.suggestedNewCategories.count, 1, "LLM suggested new categories count")
        try assertEqual(parsedLLM.suggestedNewCategories.first?.name, "Électronique", "LLM suggested new category name")

        // Test read-only prompt preview generation (single source of truth with Ollama request)
        let previews = LocalLLMCategorizer.previewExchanges(
            items: scan.items,
            existingCollections: contexts,
            model: "qwen2.5:7b",
            batchSize: 2
        )
        try assertEqual(previews.count, 2, "3 items with batchSize 2 produce 2 preview batches")
        try assertEqual(previews[0].id, 1, "First batch id is 1")
        try assertEqual(previews[0].itemCount, 2, "First batch contains 2 items")
        try assertEqual(previews[1].itemCount, 1, "Second batch contains 1 item")
        try assertEqual(previews[0].model, "qwen2.5:7b", "Preview carries selected model name")
        try assertTrue(previews[0].rawResponse == nil, "Preview has no raw response before execution")
        try assertTrue(previews[0].systemPrompt.contains("Swift (sous Technologie)"), "System prompt includes hierarchical leaf collection")
        try assertTrue(previews[0].systemPrompt.contains("Jazz Live"), "System prompt includes sample bookmark title")
        try assertTrue(previews[0].userPrompt.contains("Classe ces 2 liens"), "User prompt states batch item count")
        let systemWithHint = LocalLLMCategorizer.buildSystemPrompt(
            existingCollections: contexts,
            alreadyProposedNames: ["Électronique", "Cuisine"]
        )
        try assertTrue(systemWithHint.contains("Cuisine, Électronique"), "System prompt appends sorted previously proposed categories")
    }

    static func testMoveCollectionHierarchy() throws {
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let parentA = try db.saveCollection(CollectionItem(name: "A"))
        let childB = try db.saveCollection(CollectionItem(name: "B", parentId: parentA.id))
        let grandChildC = try db.saveCollection(CollectionItem(name: "C", parentId: childB.id))
        let rootD = try db.saveCollection(CollectionItem(name: "D"))

        // Reject self-move and cycle moves (direct child & grandchild)
        try assertEqual(try db.moveCollection(id: parentA.id, toParentId: parentA.id), false, "Refuse self-parent")
        try assertEqual(try db.moveCollection(id: parentA.id, toParentId: childB.id), false, "Refuse direct descendant cycle")
        try assertEqual(try db.moveCollection(id: parentA.id, toParentId: grandChildC.id), false, "Refuse deep descendant cycle")
        try assertEqual(try db.moveCollection(id: parentA.id, toParentId: nil), false, "No-op already at root")

        // Move rootD under parentA
        try assertEqual(try db.moveCollection(id: rootD.id, toParentId: parentA.id), true, "Move D under A")
        var byId = Dictionary(uniqueKeysWithValues: try db.fetchCollections().map { ($0.id, $0) })
        try assertEqual(byId[rootD.id]?.parentId, parentA.id, "D parentId is now A")

        // Move grandChildC back to root
        try assertEqual(try db.moveCollection(id: grandChildC.id, toParentId: nil), true, "Move C to root")
        byId = Dictionary(uniqueKeysWithValues: try db.fetchCollections().map { ($0.id, $0) })
        try assertEqual(byId[grandChildC.id]?.parentId, nil, "C parentId is now nil (root)")

        // Now parentA CAN move under grandChildC because C is no longer a descendant of A
        try assertEqual(try db.moveCollection(id: parentA.id, toParentId: grandChildC.id), true, "Move A under root C")
        byId = Dictionary(uniqueKeysWithValues: try db.fetchCollections().map { ($0.id, $0) })
        try assertEqual(byId[parentA.id]?.parentId, grandChildC.id, "A parentId is now C")
    }

    static func testDeleteTagAndFTSSync() throws {
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let bm1 = try db.saveBookmark(Bookmark(
            url: "https://example.com/a",
            title: "Guide Swift",
            tags: ["obsolete", "swift"]
        ))
        let bm2 = try db.saveBookmark(Bookmark(
            url: "https://example.com/b",
            title: "Notes macOS",
            tags: ["Obsolete", "macos"]
        ))

        try assertEqual(try db.fetchTags().count, 3, "3 tags initiaux")
        try assertEqual(
            try db.fetchBookmarks(selection: .all, searchQuery: "obsolete", sortOrder: .newestFirst).count,
            2,
            "FTS5 trouve le tag avant suppression"
        )

        let affected = try db.deleteTag(named: "obsolete")
        try assertEqual(affected, 2, "2 signets impactés")

        let remainingTags = try db.fetchTags().map { $0.name.lowercased() }
        try assertTrue(!remainingTags.contains("obsolete"), "tag supprimé absent de fetchTags")
        try assertEqual(remainingTags.count, 2, "2 tags restants")

        let reloaded1 = try db.fetchBookmark(id: bm1.id)
        let reloaded2 = try db.fetchBookmark(id: bm2.id)
        try assertEqual(reloaded1?.tags, ["swift"], "bm1 conserve uniquement swift")
        try assertEqual(reloaded2?.tags, ["macos"], "bm2 conserve uniquement macos")

        try assertEqual(
            try db.fetchBookmarks(selection: .all, searchQuery: "obsolete", sortOrder: .newestFirst).count,
            0,
            "FTS5 ne retourne plus le tag supprimé"
        )
        try assertEqual(
            try db.fetchBookmarks(selection: .all, searchQuery: "swift", sortOrder: .newestFirst).count,
            1,
            "FTS5 conserve les autres tags"
        )
    }

    static func testYouTubeChannels() throws {
        typealias R = YouTubeChannelResolver
        try assertEqual(R.channelIdentifier(fromURL: "https://www.youtube.com/@akimomiri"), "@akimomiri", "@pseudo")
        try assertEqual(R.channelIdentifier(fromURL: "https://www.youtube.com/@AkiMomiri/videos"), "@akimomiri", "@pseudo + onglet")
        try assertEqual(R.channelIdentifier(fromURL: "youtube.com/@akimomiri"), "@akimomiri", "sans schéma")
        try assertEqual(R.channelIdentifier(fromURL: "https://www.youtube.com/channel/UCabc123"), "channel/UCabc123", "/channel/")
        try assertEqual(R.channelIdentifier(fromURL: "https://www.youtube.com/c/SomeName"), "c/somename", "/c/")
        try assertEqual(R.channelIdentifier(fromURL: "https://www.youtube.com/watch?v=dQw4w9WgXcQ"), nil, "vidéo")
        try assertEqual(R.channelIdentifier(fromURL: "https://youtu.be/dQw4w9WgXcQ"), nil, "youtu.be")
        try assertEqual(R.channelIdentifier(fromURL: "https://example.com/@akimomiri"), nil, "autre site")

        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let page = try db.saveBookmark(Bookmark(url: "https://www.youtube.com/@akimomiri", title: "Aki Momiri"))
        let legacy = try db.saveBookmark(Bookmark(url: "https://www.youtube.com/channel/UCabc123", title: "Ancienne URL"))
        _ = try db.saveBookmark(Bookmark(url: "https://www.youtube.com/watch?v=aaaaaaaaaaa", title: "Vidéo",
                                         author: "Aki Momiri", mediaType: .video))
        _ = try db.saveBookmark(Bookmark(url: "https://www.youtube.com/playlist?list=PL123", title: "Playlist"))
        _ = try db.saveBookmark(Bookmark(url: "https://example.com/@akimomiri", title: "Hors YouTube"))
        var trashed = Bookmark(url: "https://www.youtube.com/@supprimee", title: "Supprimée")
        trashed.isTrashed = true
        _ = try db.saveBookmark(trashed)

        try assertEqual(Set(try db.youTubeChannelBookmarkIds()), [page.id, legacy.id], "pages de chaîne uniquement")
        let listed = try db.fetchBookmarks(selection: .channels, searchQuery: "", sortOrder: .newestFirst)
        try assertEqual(Set(listed.map(\.id)), [page.id, legacy.id], "filtre Chaînes YouTube")
    }

    static func testDeleteAllTags() throws {
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }

        let a = try db.saveBookmark(Bookmark(url: "https://example.com/a", title: "A", tags: ["swift", "ia"]))
        _ = try db.saveBookmark(Bookmark(url: "https://example.com/b", title: "B", tags: ["ia"]))
        _ = try db.saveBookmark(Bookmark(url: "https://example.com/c", title: "C"))

        try assertEqual(try db.deleteAllTags(), 2, "2 signets avaient des tags")
        try assertEqual(try db.fetchTags().count, 0, "plus aucun tag")
        try assertEqual(try db.fetchBookmark(id: a.id)?.tags, [], "tags retirés du signet")
        try assertEqual(try db.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .newestFirst).count, 3, "signets conservés")
        try assertEqual(try db.fetchBookmarks(selection: .all, searchQuery: "swift", sortOrder: .newestFirst).count, 0, "FTS5 resynchronisé")
    }

    static func testBrowserImport() throws {
        // Chrome : JSON « Bookmarks »
        let chromeJSON = """
        {"roots":{
          "bookmark_bar":{"type":"folder","name":"Barre de favoris","children":[
            {"type":"url","name":"Swift","url":"https://swift.org","date_added":"13300000000000000"},
            {"type":"folder","name":"Vidéos","children":[
              {"type":"url","name":"Clip","url":"https://www.youtube.com/watch?v=dQw4w9WgXcQ"}
            ]},
            {"type":"folder","name":"Vide","children":[]},
            {"type":"url","name":"Interne","url":"chrome://settings"}
          ]},
          "other":{"type":"folder","name":"Autres favoris","children":[]},
          "synced":{"type":"folder","name":"Mobile","children":[]}
        }}
        """
        let chromeTree = try BrowserBookmarkImporter.parseChromium(data: Data(chromeJSON.utf8))
        try assertEqual(BrowserBookmarkImporter.linkCount(chromeTree), 2, "2 liens web Chrome")

        // Safari : Bookmarks.plist
        let safariRoot: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList", "Title": "",
            "Children": [
                ["WebBookmarkType": "WebBookmarkTypeProxy", "Title": "History"],
                ["WebBookmarkType": "WebBookmarkTypeList", "Title": "BookmarksBar", "Children": [
                    ["WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": "https://apple.com",
                     "URIDictionary": ["title": "Apple"]]
                ]]
            ]
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: safariRoot, format: .binary, options: 0)
        let safariTree = try BrowserBookmarkImporter.parseSafari(data: plist)
        try assertEqual(BrowserBookmarkImporter.linkCount(safariTree), 1, "1 lien Safari")
        if case .folder(let name, _)? = safariTree.first {
            try assertEqual(name, "Barre des favoris", "dossier Safari renommé")
        } else {
            throw TestFailure(description: "dossier Safari attendu")
        }

        // Import
        let (db, dir) = try makeTempDB()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try db.saveBookmark(Bookmark(url: "https://swift.org", title: "Déjà là"))

        let result = try BrowserBookmarkImporter.importTree(chromeTree, rootCollectionName: "Chrome", into: db)
        try assertEqual(result.summary.importedBookmarks, 1, "1 importé")
        try assertEqual(result.summary.skippedDuplicates, 1, "1 doublon")
        let cols = try db.fetchCollections()
        guard let root = cols.first(where: { $0.name == "Chrome" && $0.parentId == nil }) else {
            throw TestFailure(description: "collection Chrome absente")
        }
        try assertEqual(result.rootCollectionId, root.id, "collection racine")
        try assertTrue(cols.contains { $0.name == "Barre de favoris" && $0.parentId == root.id }, "dossier → sous-collection")
        try assertTrue(!cols.contains { $0.name == "Vide" || $0.name == "Autres favoris" }, "dossiers vides ignorés")
        try assertEqual(result.importedBookmarks.first?.mediaType, .video, "lien YouTube reconnu comme vidéo")
    }

    static func testBrowserExtension() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("bmdrop-ext-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        // Extension « embarquée » v1
        let bundled = root.appendingPathComponent("bundled", isDirectory: true)
        try fm.createDirectory(at: bundled, withIntermediateDirectories: true)
        try Data(#"{"name":"BMDrop","version":"1.0.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))

        // Préparation du dossier
        let installed = root.appendingPathComponent("installed", isDirectory: true)
        try BrowserExtensionManager.prepareInstallFolder(from: bundled, to: installed)
        try assertTrue(fm.fileExists(atPath: installed.appendingPathComponent("manifest.json").path), "dossier préparé")

        // Profil Chromium qui charge l'extension non empaquetée depuis ce dossier
        let profile = root.appendingPathComponent("Default", isDirectory: true)
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        let prefs: [String: Any] = ["extensions": ["settings": [
            "abcdefghijklmnop": ["path": installed.path, "location": 4],
            "other": ["path": "/nowhere"]
        ]]]
        try JSONSerialization.data(withJSONObject: prefs).write(to: profile.appendingPathComponent("Secure Preferences"))
        try assertTrue(BrowserExtensionManager.isInstalled(inProfile: profile), "extension détectée")

        let empty = root.appendingPathComponent("Profile 2", isDirectory: true)
        try fm.createDirectory(at: empty, withIntermediateDirectories: true)
        try Data(#"{"extensions":{"settings":{}}}"#.utf8).write(to: empty.appendingPathComponent("Preferences"))
        try assertTrue(!BrowserExtensionManager.isInstalled(inProfile: empty), "profil sans extension")

        // Même version : pas de mise à jour ; nouvelle version : dossier remplacé
        try assertTrue(!BrowserExtensionManager.refreshInstalledFolderIfNeeded(from: bundled, at: installed), "à jour")
        try Data(#"{"name":"BMDrop","version":"1.1.0"}"#.utf8).write(to: bundled.appendingPathComponent("manifest.json"))
        try assertTrue(BrowserExtensionManager.refreshInstalledFolderIfNeeded(from: bundled, at: installed), "mise à jour")
        try assertTrue(BrowserExtensionManager.isInstalled(inProfile: profile), "toujours détectée après mise à jour")
    }

    static func testLocalMetaOrderedCollections() throws {
        let importRoot = CollectionItem(id: "imp", name: "Importés")
        let importBricolage = CollectionItem(id: "imp-bric", name: "Bricolage", parentId: "imp")
        let importJazz = CollectionItem(id: "imp-jazz", name: "Jazz", parentId: "imp")
        let importSub = CollectionItem(id: "imp-sub", name: "Chanteuses", parentId: "imp-jazz")

        let bricolage = CollectionItem(id: "bric", name: "Bricolage")
        let musique = CollectionItem(id: "mus", name: "Musique")
        let jazz = CollectionItem(id: "jazz", name: "Jazz", parentId: "mus")
        let classique = CollectionItem(id: "clas", name: "Classique", parentId: "mus")
        let chanteuses = CollectionItem(id: "chant-f", name: "Chanteuses", parentId: "jazz")
        let chanteurs = CollectionItem(id: "chant-m", name: "Chanteurs", parentId: "jazz")
        let tech = CollectionItem(id: "tech", name: "Technologie")
        let info = CollectionItem(id: "info", name: "Informatique", parentId: "tech")

        // Input intentionally flat & unsorted
        let dtos = LocalMetaResponse.orderedCollectionDTOs(from: [
            chanteuses, importBricolage, tech, importRoot, jazz, importJazz,
            bricolage, info, classique, importSub, musique, chanteurs
        ])

        let summary = dtos.map { "\($0.depth):\($0.name)" }
        try assertEqual(summary, [
            "0:Bricolage",
            "0:Musique",
            "1:Classique",
            "1:Jazz",
            "2:Chanteurs",
            "2:Chanteuses",
            "0:Technologie",
            "1:Informatique"
        ], "ordre hiérarchique sans Importés")

        try assertTrue(!dtos.contains { $0.id.hasPrefix("imp") }, "aucune catégorie de Importés")
    }

    static func testVideoDownloader() throws {
        // 1. FFmpeg version parsing & outdated detection
        let legacyLine = "ffmpeg version git-2020-01-15-0dc0837 Copyright (c) 2000-2020 the FFmpeg developers"
        let legacyVer = VideoDownloader.parseFFmpegVersion(from: legacyLine)
        try assertEqual(legacyVer, "git-2020-01-15-0dc0837", "parse legacy ffmpeg")
        try assertTrue(VideoDownloader.isFFmpegVersionOutdated(legacyVer ?? ""), "2020 ffmpeg flagged outdated")

        let modernLine = "ffmpeg version 7.1 Copyright (c) 2000-2024 the FFmpeg developers"
        let modernVer = VideoDownloader.parseFFmpegVersion(from: modernLine)
        try assertEqual(modernVer, "7.1", "parse modern ffmpeg")
        try assertTrue(!VideoDownloader.isFFmpegVersionOutdated(modernVer ?? ""), "ffmpeg 7.1 is current")

        let v4Ver = VideoDownloader.parseFFmpegVersion(from: "ffmpeg version 4.4.2 Copyright")
        try assertTrue(VideoDownloader.isFFmpegVersionOutdated(v4Ver ?? ""), "ffmpeg 4.4 flagged outdated")

        // 2. Recommended Homebrew command
        let envBothMissing = VideoDownloaderEnvironment(
            ytdlp: ToolBinaryStatus(name: "yt-dlp", path: nil, version: nil),
            ffmpeg: ToolBinaryStatus(name: "ffmpeg", path: nil, version: nil)
        )
        try assertEqual(envBothMissing.recommendedBrewCommand, "brew install yt-dlp ffmpeg", "both missing")

        let envOutdatedFFmpeg = VideoDownloaderEnvironment(
            ytdlp: ToolBinaryStatus(name: "yt-dlp", path: "/opt/homebrew/bin/yt-dlp", version: "2026.01.01"),
            ffmpeg: ToolBinaryStatus(name: "ffmpeg", path: "/Users/test/bin/ffmpeg", version: "git-2020-01-15", isOutdated: true)
        )
        try assertEqual(envOutdatedFFmpeg.recommendedBrewCommand, "brew install ffmpeg", "outdated ffmpeg recommends brew install ffmpeg")

        let envReady = VideoDownloaderEnvironment(
            ytdlp: ToolBinaryStatus(name: "yt-dlp", path: "/opt/homebrew/bin/yt-dlp", version: "2026.01.01"),
            ffmpeg: ToolBinaryStatus(name: "ffmpeg", path: "/opt/homebrew/bin/ffmpeg", version: "7.1", isOutdated: false)
        )
        try assertEqual(envReady.recommendedBrewCommand, nil, "ready env needs no install")

        // 3. yt-dlp argument building
        let outDir = URL(fileURLWithPath: "/tmp/bmdrop-dl", isDirectory: true)
        let hdArgs = VideoDownloader.buildArguments(
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            quality: .hd1080,
            outputDirectory: outDir,
            ffmpegPath: "/opt/homebrew/bin/ffmpeg"
        )
        try assertTrue(hdArgs.contains("--ffmpeg-location"), "ffmpeg location flag")
        try assertTrue(hdArgs.contains("/opt/homebrew/bin"), "ffmpeg parent dir")
        try assertTrue(hdArgs.contains("--merge-output-format"), "merge mp4")
        try assertEqual(hdArgs.last, "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "url last")

        let audioArgs = VideoDownloader.buildArguments(
            url: "https://youtu.be/dQw4w9WgXcQ",
            quality: .audioOnly,
            outputDirectory: outDir,
            ffmpegPath: nil
        )
        try assertTrue(audioArgs.contains("-x"), "extract audio")
        try assertTrue(audioArgs.contains("m4a"), "audio m4a")

        // 4. Progress & output line parsing
        let prog = VideoDownloader.parseOutputLine("BMDROP_PROG| 42.5%| 5.2MiB/s|00:12")
        try assertEqual(prog?.phase, .downloading, "downloading phase")
        try assertEqual(prog?.fraction, 0.425, "fraction 42.5%")
        try assertEqual(prog?.speedText, "5.2MiB/s", "speed")
        try assertEqual(prog?.etaText, "00:12", "eta")

        let merge = VideoDownloader.parseOutputLine("[Merger] Merging formats into \"video.mp4\"")
        try assertEqual(merge?.phase, .merging, "merging phase")

        let done = VideoDownloader.parseOutputLine("BMDROP_FILE|/tmp/bmdrop-dl/Test [abc].mp4")
        try assertEqual(done?.phase, .finished, "finished phase")
        try assertEqual(done?.outputPath, "/tmp/bmdrop-dl/Test [abc].mp4", "output path")
    }

    static func testStarRating() throws {
        let (db1, dir1) = try makeTempDB()
        let (db2, dir2) = try makeTempDB()
        defer {
            try? FileManager.default.removeItem(at: dir1)
            try? FileManager.default.removeItem(at: dir2)
        }

        let b0 = try db1.saveBookmark(Bookmark(url: "https://example.org/0", title: "Zero", rating: -3, durationSeconds: nil))
        let b3 = try db1.saveBookmark(Bookmark(url: "https://example.org/3", title: "Trois", rating: 3, durationSeconds: 600))
        let b5 = try db1.saveBookmark(Bookmark(url: "https://example.org/5", title: "Cinq", rating: 99, durationSeconds: 120))

        try assertEqual(try db1.fetchBookmark(id: b0.id)?.rating, 0, "bornage min 0")
        try assertEqual(try db1.fetchBookmark(id: b3.id)?.rating, 3, "note 3")
        try assertEqual(try db1.fetchBookmark(id: b5.id)?.rating, 5, "bornage max 5")

        let sorted = try db1.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .ratingDescending)
        try assertEqual(sorted.map(\.rating), [5, 3, 0], "tri Mieux notés")

        let byDurAsc = try db1.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .durationAscending)
        try assertEqual(byDurAsc.map(\.durationSeconds), [120, 600, nil], "tri durée croissante (nil à la fin)")

        let byDurDesc = try db1.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .durationDescending)
        try assertEqual(byDurDesc.map(\.durationSeconds), [600, 120, nil], "tri durée décroissante (nil à la fin)")

        // Round-trip JSON export/import preserves ratings
        let jsonData = try ImportExportService.exportJSON(database: db1)
        _ = try ImportExportService.importJSON(data: jsonData, into: db2)
        let imported = try db2.fetchBookmarks(selection: .all, searchQuery: "", sortOrder: .ratingDescending)
        try assertEqual(imported.map(\.rating), [5, 3, 0], "JSON round-trip rating")
    }
}
