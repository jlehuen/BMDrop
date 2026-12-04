import Foundation

/// Quality presets for simple local video/audio download via `yt-dlp` + `ffmpeg`.
public enum VideoDownloadQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case hd1080
    case best
    case audioOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .hd1080: return "HD 1080p (MP4)"
        case .best: return "Qualité maximale (MP4)"
        case .audioOnly: return "Audio seul (M4A)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .hd1080: return "HD 1080p"
        case .best: return "Max / 4K"
        case .audioOnly: return "Audio M4A"
        }
    }

    public var systemImage: String {
        switch self {
        case .hd1080: return "arrow.down.circle"
        case .best: return "4k.tv"
        case .audioOnly: return "waveform"
        }
    }

    public var helpText: String {
        switch self {
        case .hd1080:
            return "HD 1080p (MP4) : plafonne à 1080p max (H.264 + AAC). Fichiers légers, rapides à télécharger et compatibles partout (QuickTime, Finder, iPhone/iPad)."
        case .best:
            return "Qualité maximale (MP4) : récupère la plus haute résolution disponible (2K, 4K ou 8K). Fichiers 3 à 6× plus lourds ; identique à 1080p si la vidéo ne dépasse pas 1080p."
        case .audioOnly:
            return "Audio seul (M4A) : extrait uniquement la piste audio en haute qualité sans la vidéo."
        }
    }

    public static var combinedHelpText: String {
        allCases.map(\.helpText).joined(separator: "\n\n")
    }
}

/// Detection status of a local CLI dependency (`yt-dlp` or `ffmpeg`).
public struct ToolBinaryStatus: Sendable, Equatable {
    public let name: String
    public let path: String?
    public let version: String?
    public let isOutdated: Bool

    public var isInstalled: Bool { path != nil }

    public init(name: String, path: String?, version: String?, isOutdated: Bool = false) {
        self.name = name
        self.path = path
        self.version = version
        self.isOutdated = isOutdated
    }
}

/// Combined status of `yt-dlp`, `ffmpeg`, and Homebrew on the local machine.
public struct VideoDownloaderEnvironment: Sendable, Equatable {
    public let ytdlp: ToolBinaryStatus
    public let ffmpeg: ToolBinaryStatus
    public let brewPath: String?

    public init(ytdlp: ToolBinaryStatus, ffmpeg: ToolBinaryStatus, brewPath: String? = nil) {
        self.ytdlp = ytdlp
        self.ffmpeg = ffmpeg
        self.brewPath = brewPath
    }

    public var hasHomebrew: Bool { brewPath != nil }

    /// Suggested Homebrew command to install missing or outdated tools, or `nil` when everything is ready.
    public var recommendedBrewCommand: String? {
        var packages: [String] = []
        if !ytdlp.isInstalled { packages.append("yt-dlp") }
        if !ffmpeg.isInstalled || ffmpeg.isOutdated { packages.append("ffmpeg") }
        guard !packages.isEmpty else { return nil }
        return "brew install \(packages.joined(separator: " "))"
    }
}

/// Live progress snapshot emitted during a video download.
public struct VideoDownloadProgress: Sendable, Equatable {
    public enum Phase: String, Sendable, Equatable {
        case starting
        case downloading
        case merging
        case finished
        case cancelled
        case failed
    }

    public var phase: Phase
    /// Fraction in `0.0...1.0`, or `nil` when indeterminate.
    public var fraction: Double?
    public var speedText: String?
    public var etaText: String?
    public var outputPath: String?
    public var errorMessage: String?

    public init(
        phase: Phase,
        fraction: Double? = nil,
        speedText: String? = nil,
        etaText: String? = nil,
        outputPath: String? = nil,
        errorMessage: String? = nil
    ) {
        self.phase = phase
        self.fraction = fraction
        self.speedText = speedText
        self.etaText = etaText
        self.outputPath = outputPath
        self.errorMessage = errorMessage
    }
}

/// Handle allowing clean cancellation of an active `yt-dlp` download process.
public final class VideoDownloadHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public init() {}

    func attach(_ process: Process) {
        lock.lock()
        let alreadyCancelled = cancelled
        self.process = process
        lock.unlock()
        if alreadyCancelled && process.isRunning {
            process.terminate()
        }
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let proc = process
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }
}

public enum VideoDownloadError: Error, LocalizedError {
    case ytdlpNotInstalled
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .ytdlpNotInstalled:
            return "yt-dlp n'est pas installé. Installez-le avec « brew install yt-dlp ffmpeg »."
        case .cancelled:
            return "Téléchargement annulé."
        case .failed(let msg):
            return msg
        }
    }
}

/// Stateless helper wrapping `yt-dlp` + `ffmpeg` for local HD video/audio downloads.
public enum VideoDownloader {
    /// Official standalone universal macOS binary for `yt-dlp` (Apple Silicon + Intel, no Python required).
    public static let officialYtdlpMacOSURL = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos")!

    /// Managed directory where BMDrop stores binaries it downloads itself (`~/Library/Application Support/BMDrop/bin`).
    public static var managedBinDirectory: URL {
        LibraryPaths.defaultRootDirectory.appendingPathComponent("bin", isDirectory: true)
    }

    /// Ordered candidate directories: BMDrop managed bin & Homebrew (Apple Silicon & Intel) first
    /// so modern builds take precedence over legacy binaries in `~/bin`.
    public static func defaultSearchDirectories(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        pathEnv: String? = ProcessInfo.processInfo.environment["PATH"],
        managedBin: URL = managedBinDirectory
    ) -> [URL] {
        var dirs: [URL] = [
            managedBin,
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
            home.appendingPathComponent(".local/bin", isDirectory: true),
            home.appendingPathComponent("bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/bin", isDirectory: true)
        ]
        if let pathEnv {
            for raw in pathEnv.split(separator: ":") where !raw.isEmpty {
                let u = URL(fileURLWithPath: String(raw), isDirectory: true)
                if !dirs.contains(u) {
                    dirs.append(u)
                }
            }
        }
        return dirs
    }

    /// Finds an executable binary by name across candidate directories.
    public static func findBinary(
        named name: String,
        in directories: [URL] = defaultSearchDirectories()
    ) -> String? {
        let fm = FileManager.default
        for dir in directories {
            let candidate = dir.appendingPathComponent(name, isDirectory: false).path
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Inspects local availability and versions of `yt-dlp`, `ffmpeg`, and Homebrew.
    public static func detectEnvironment(
        in directories: [URL] = defaultSearchDirectories()
    ) -> VideoDownloaderEnvironment {
        let ytdlpPath = findBinary(named: "yt-dlp", in: directories)
        let ytdlpVersion = ytdlpPath.flatMap { readFirstLine(executable: $0, arguments: ["--version"]) }

        let ffmpegPath = findBinary(named: "ffmpeg", in: directories)
        let ffmpegLine = ffmpegPath.flatMap { readFirstLine(executable: $0, arguments: ["-version"]) }
        let ffmpegVersion = ffmpegLine.flatMap { parseFFmpegVersion(from: $0) }
        let ffmpegOutdated = ffmpegVersion.map { isFFmpegVersionOutdated($0) } ?? false

        let brewPath = findBinary(named: "brew", in: directories)

        return VideoDownloaderEnvironment(
            ytdlp: ToolBinaryStatus(name: "yt-dlp", path: ytdlpPath, version: ytdlpVersion, isOutdated: false),
            ffmpeg: ToolBinaryStatus(name: "ffmpeg", path: ffmpegPath, version: ffmpegVersion, isOutdated: ffmpegOutdated),
            brewPath: brewPath
        )
    }

    /// Downloads the official standalone macOS `yt-dlp` binary into `destinationDirectory/yt-dlp`
    /// and makes it executable.
    @discardableResult
    public static func installManagedYtdlp(
        to destinationDirectory: URL = managedBinDirectory
    ) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        let (tempURL, response) = try await URLSession.shared.download(from: officialYtdlpMacOSURL)
        defer { try? fm.removeItem(at: tempURL) }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw VideoDownloadError.failed("Échec du téléchargement de yt-dlp (HTTP \(http.statusCode)).")
        }

        let targetURL = destinationDirectory.appendingPathComponent("yt-dlp", isDirectory: false)
        if fm.fileExists(atPath: targetURL.path) {
            try fm.removeItem(at: targetURL)
        }
        try fm.moveItem(at: tempURL, to: targetURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: targetURL.path)

        guard fm.isExecutableFile(atPath: targetURL.path) else {
            throw VideoDownloadError.failed("Le binaire yt-dlp téléchargé n'est pas exécutable.")
        }
        return targetURL
    }

    /// Installs or upgrades `ffmpeg` using Homebrew in the background (no Terminal needed).
    public static func installOrUpgradeFFmpegViaHomebrew() async throws {
        guard let brewPath = findBinary(named: "brew") else {
            throw VideoDownloadError.failed("Homebrew n'est pas installé sur ce Mac.")
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: brewPath)
                proc.arguments = ["install", "ffmpeg"]

                var env = ProcessInfo.processInfo.environment
                env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
                env["PATH"] = defaultSearchDirectories().map(\.path).joined(separator: ":")
                proc.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                do {
                    try proc.run()
                    proc.waitUntilExit()
                } catch {
                    continuation.resume(throwing: VideoDownloadError.failed("Impossible de lancer Homebrew : \(error.localizedDescription)"))
                    return
                }

                if proc.terminationStatus == 0 {
                    continuation.resume(returning: ())
                } else {
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let errText = String(data: errData, encoding: .utf8)?
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .last(where: { !$0.isEmpty })
                    continuation.resume(throwing: VideoDownloadError.failed(errText ?? "Homebrew a échoué (code \(proc.terminationStatus))."))
                }
            }
        }
    }

    /// Extracts a concise version token from the first line of `ffmpeg -version`.
    public static func parseFFmpegVersion(from firstLine: String) -> String? {
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let tokens = trimmed.split(separator: " ").map(String.init)
        if let idx = tokens.firstIndex(of: "version"), idx + 1 < tokens.count {
            return tokens[idx + 1]
        }
        return trimmed
    }

    /// Flags FFmpeg builds older than major version 5 (or git snapshots prior to 2023) as outdated.
    public static func isFFmpegVersionOutdated(_ version: String) -> Bool {
        let cleaned = version.trimmingCharacters(in: .whitespacesAndNewlines)
        // e.g. "git-2020-01-15-0dc0837"
        if let yearRange = cleaned.range(of: #"(?:^|-)((?:19|20)\d{2})-"#, options: .regularExpression) {
            let match = cleaned[yearRange]
            let digits = match.filter(\.isNumber)
            if let year = Int(digits), year < 2023 {
                return true
            }
        }
        // Semantic version like "4.4.2", "n5.1.2", "7.1"
        let stripped = cleaned.hasPrefix("n") ? String(cleaned.dropFirst()) : cleaned
        let parts = stripped.split(separator: ".")
        if let first = parts.first, let major = Int(first) {
            return major < 5
        }
        return false
    }

    /// Builds deterministic `yt-dlp` arguments for the requested quality and destination directory.
    public static func buildArguments(
        url: String,
        quality: VideoDownloadQuality,
        outputDirectory: URL,
        ffmpegPath: String?
    ) -> [String] {
        var args: [String] = [
            "--no-playlist",
            "--newline",
            "--no-colors",
            "--progress-template", "download:BMDROP_PROG|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
            "--print", "after_move:BMDROP_FILE|%(filepath)s",
            "-P", outputDirectory.path,
            "-o", "%(title).180B [%(id)s].%(ext)s"
        ]

        if let ffmpegPath, !ffmpegPath.isEmpty {
            let ffmpegDir = URL(fileURLWithPath: ffmpegPath).deletingLastPathComponent().path
            args += ["--ffmpeg-location", ffmpegDir]
        }

        switch quality {
        case .hd1080:
            args += [
                "-f", "bestvideo[height<=1080][ext=mp4]+bestaudio[ext=m4a]/bestvideo[height<=1080]+bestaudio/best[height<=1080]/best",
                "--merge-output-format", "mp4"
            ]
        case .best:
            args += [
                "-f", "bestvideo[ext=mp4]+bestaudio[ext=m4a]/bestvideo+bestaudio/best",
                "--merge-output-format", "mp4"
            ]
        case .audioOnly:
            args += [
                "-x",
                "--audio-format", "m4a",
                "--audio-quality", "0"
            ]
        }

        args.append(url)
        return args
    }

    /// Parses a single stdout line produced by `yt-dlp` with BMDrop's progress/print templates.
    public static func parseOutputLine(_ rawLine: String) -> VideoDownloadProgress? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        if line.hasPrefix("BMDROP_PROG|") {
            let parts = line.components(separatedBy: "|")
            let pctStr = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            let speedStr = parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespaces) : ""
            let etaStr = parts.count > 3 ? parts[3].trimmingCharacters(in: .whitespaces) : ""

            let numericPct = pctStr.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
            let fraction: Double? = Double(numericPct).map { min(max($0 / 100.0, 0.0), 1.0) }
            let cleanSpeed = (speedStr.isEmpty || speedStr == "NA" || speedStr == "Unknown B/s") ? nil : speedStr
            let cleanEta = (etaStr.isEmpty || etaStr == "NA" || etaStr == "Unknown") ? nil : etaStr
            return VideoDownloadProgress(
                phase: .downloading,
                fraction: fraction,
                speedText: cleanSpeed,
                etaText: cleanEta
            )
        }

        if line.hasPrefix("BMDROP_FILE|") {
            let path = String(line.dropFirst("BMDROP_FILE|".count)).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty {
                return VideoDownloadProgress(phase: .finished, fraction: 1.0, outputPath: path)
            }
        }

        if line.hasPrefix("[Merger]") || line.hasPrefix("[ExtractAudio]") || line.hasPrefix("[Fixup") {
            return VideoDownloadProgress(phase: .merging, fraction: 1.0)
        }

        return nil
    }

    /// Runs `yt-dlp` asynchronously and streams progress snapshots back via `onProgress`.
    public static func download(
        url: String,
        quality: VideoDownloadQuality,
        outputDirectory: URL,
        handle: VideoDownloadHandle = VideoDownloadHandle(),
        onProgress: @escaping @Sendable (VideoDownloadProgress) -> Void
    ) async throws -> URL {
        let env = detectEnvironment()
        guard let ytdlpPath = env.ytdlp.path else {
            throw VideoDownloadError.ytdlpNotInstalled
        }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let args = buildArguments(
            url: url,
            quality: quality,
            outputDirectory: outputDirectory,
            ffmpegPath: env.ffmpeg.path
        )

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ytdlpPath)
                proc.arguments = args

                // Ensure standard tool directories are in PATH for any helper scripts
                var processEnv = ProcessInfo.processInfo.environment
                let extraPaths = defaultSearchDirectories().map(\.path).joined(separator: ":")
                processEnv["PATH"] = extraPaths
                proc.environment = processEnv

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                let stateLock = NSLock()
                var lastOutputPath: String?
                var stdoutBuffer = ""
                var stderrTail: [String] = []

                outPipe.fileHandleForReading.readabilityHandler = { fh in
                    let data = fh.availableData
                    guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                    stateLock.lock()
                    stdoutBuffer += chunk
                    let lines = stdoutBuffer.components(separatedBy: .newlines)
                    stdoutBuffer = lines.last ?? ""
                    let completed = Array(lines.dropLast())
                    stateLock.unlock()

                    for line in completed {
                        if let progress = parseOutputLine(line) {
                            if let path = progress.outputPath {
                                stateLock.lock()
                                lastOutputPath = path
                                stateLock.unlock()
                            }
                            onProgress(progress)
                        }
                    }
                }

                errPipe.fileHandleForReading.readabilityHandler = { fh in
                    let data = fh.availableData
                    guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                    let lines = chunk.components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    guard !lines.isEmpty else { return }
                    stateLock.lock()
                    stderrTail.append(contentsOf: lines)
                    if stderrTail.count > 8 {
                        stderrTail = Array(stderrTail.suffix(8))
                    }
                    stateLock.unlock()
                }

                onProgress(VideoDownloadProgress(phase: .starting, fraction: nil))

                do {
                    try proc.run()
                    handle.attach(proc)
                    proc.waitUntilExit()
                } catch {
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: VideoDownloadError.failed("Impossible de lancer yt-dlp : \(error.localizedDescription)"))
                    return
                }

                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil

                // Flush remaining buffered stdout
                let remainingData = outPipe.fileHandleForReading.readDataToEndOfFile()
                if let rem = String(data: remainingData, encoding: .utf8), !rem.isEmpty {
                    stateLock.lock()
                    stdoutBuffer += rem
                    let finalLines = stdoutBuffer.components(separatedBy: .newlines)
                    stdoutBuffer = ""
                    stateLock.unlock()
                    for line in finalLines {
                        if let progress = parseOutputLine(line) {
                            if let path = progress.outputPath {
                                stateLock.lock()
                                lastOutputPath = path
                                stateLock.unlock()
                            }
                            onProgress(progress)
                        }
                    }
                }

                if handle.isCancelled {
                    onProgress(VideoDownloadProgress(phase: .cancelled))
                    continuation.resume(throwing: VideoDownloadError.cancelled)
                    return
                }

                stateLock.lock()
                let finalPath = lastOutputPath
                let errSummary = stderrTail.last
                stateLock.unlock()

                if proc.terminationStatus == 0 {
                    let resolvedURL = finalPath.map { URL(fileURLWithPath: $0) } ?? outputDirectory
                    onProgress(VideoDownloadProgress(phase: .finished, fraction: 1.0, outputPath: resolvedURL.path))
                    continuation.resume(returning: resolvedURL)
                } else {
                    let msg = errSummary ?? "yt-dlp a échoué (code \(proc.terminationStatus))."
                    onProgress(VideoDownloadProgress(phase: .failed, errorMessage: msg))
                    continuation.resume(throwing: VideoDownloadError.failed(msg))
                }
            }
        }
    }

    private static func readFirstLine(executable: String, arguments: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else { return nil }
            return text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty })
        } catch {
            return nil
        }
    }
}
