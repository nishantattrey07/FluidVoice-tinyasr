import Foundation

nonisolated enum TinyASRLanguage: String {
    case en, hi

    static var supported: Bool {
        #if canImport(CTinyASR) && arch(arm64)
        true
        #else
        false
        #endif
    }

    var directory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("FluidVoice/TinyASR/\(rawValue)", isDirectory: true)
    }

    func installed(at root: URL) -> Bool {
        [filename, "silero_vad.onnx"].allSatisfy {
            let values = try? root.appendingPathComponent($0).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            let size = $0 == filename ? (self == .en ? 38_257_705 : 42_916_681) : 2_204_103
            return values?.isRegularFile == true && values?.fileSize == size
        }
    }

    var filename: String {
        switch self {
        case .en: return "en-ru-uk.tzf"
        case .hi: return "hi-mr-ur.tzf"
        }
    }
}

nonisolated struct TinyASRError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

#if canImport(CTinyASR)
import CTinyASR
import zlib
import CryptoKit

// The C library owns its output buffers. Copy each result before the next C call.
// A single actor serializes loading, recognition and eviction off the UI thread.
actor TinyASREngine {
    private final nonisolated class Model {
        let handle: OpaquePointer
        init(_ handle: OpaquePointer) { self.handle = handle }
        deinit { tinyasr_free(handle) }
    }

    private nonisolated struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    nonisolated let directory: URL
    nonisolated let language: TinyASRLanguage
    private var model: Model?
    private var installation: UUID?

    init(directory: URL, language: TinyASRLanguage) {
        self.directory = directory
        self.language = language
    }

    nonisolated var filesPresent: Bool {
        language.installed(at: directory)
    }

    func delete() throws {
        unload()
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    typealias Fetch = @Sendable (URL, URLSessionDownloadDelegate) async throws -> (URL, URLResponse)

    func prepare(fetch: Fetch = { try await URLSession.shared.download(from: $0, delegate: $1) },
                 report: @Sendable @escaping (Double) -> Void) async throws {
        try Task.checkCancellation()
        if filesPresent {
            try load()
            return
        }
        let operation = UUID()
        installation = operation
        defer { if installation == operation { installation = nil } }
        let fm = FileManager.default
        let stage = directory.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        for (index, name) in [language.filename, "silero_vad.onnx"].enumerated() {
            let delegate = Transfer { fraction in
                report(index == 0 ? 0.94 * fraction : 0.94 + 0.05 * fraction)
            }
            let url = URL(string: "https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models/\(name).gz")!
            let (archive, response) = try await fetch(url, delegate)
            defer { try? fm.removeItem(at: archive) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw TinyASRError(message: "Cannot download \(name). Check the connection and retry.")
            }
            guard installation == operation else { throw CancellationError() }
            try Self.expand(archive, to: stage.appendingPathComponent(name))
        }
        let validated = try openModel(at: stage)
        try Task.checkCancellation()
        if fm.fileExists(atPath: directory.path) {
            _ = try fm.replaceItemAt(directory, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: directory)
        }
        model = validated
        report(1)
    }

    private nonisolated final class Transfer: NSObject, URLSessionDownloadDelegate {
        let report: @Sendable (Double) -> Void
        init(report: @escaping @Sendable (Double) -> Void) { self.report = report }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            if totalBytesExpectedToWrite > 0 {
                report(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
            }
        }
    }

    private nonisolated static func verify(_ file: URL, expected: String) throws {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hash = SHA256()
        // Release Foundation buffers before the Rust loader allocates the model.
        while true {
            try Task.checkCancellation()
            let finished = try autoreleasepool {
                guard let data = try input.read(upToCount: 65536), !data.isEmpty else { return true }
                hash.update(data: data)
                return false
            }
            if finished { break }
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
            throw TinyASRError(message: "Delete the damaged TinyASR model and download it again.")
        }
    }

    nonisolated static func expand(_ archive: URL, to destination: URL) throws {
        guard let input = gzopen(archive.path, "rb") else { throw TinyASRError(message: "Cannot read the model archive.") }
        defer { gzclose(input) }
        try Data().write(to: destination)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var buffer = [UInt8](repeating: 0, count: 65536)
        var total = 0
        while true {
            try Task.checkCancellation()
            let count = gzread(input, &buffer, 65536)
            total += Int(count)
            guard count >= 0, total <= 128 * 1024 * 1024, gzdirect(input) == 0 else {
                throw TinyASRError(message: "Invalid TinyASR archive.")
            }
            if count == 0 {
                var status: Int32 = 0
                _ = gzerror(input, &status)
                guard status == Z_OK, total > 0 else { throw TinyASRError(message: "Incomplete TinyASR archive.") }
                break
            }
            try output.write(contentsOf: buffer.prefix(Int(count)))
        }
    }

    func unload() {
        installation = nil
        model = nil
    }

    func load() throws {
        try Task.checkCancellation()
        guard model == nil else { return }
        model = try openModel(at: directory)
    }

    private func openModel(at directory: URL) throws -> Model {
        let expected = language == .en
            ? "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"
            : "8b936c34c4aa1857425c016e5e304db87419129d3509835fd539ade5ddd4a133"
        try Self.verify(directory.appendingPathComponent(language.filename), expected: expected)
        try Self.verify(directory.appendingPathComponent("silero_vad.onnx"),
                        expected: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31")
        var error = [CChar](repeating: 0, count: 1024)
        guard let handle = tinyasr_load_file(
            directory.appendingPathComponent(language.filename).path,
            directory.appendingPathComponent("silero_vad.onnx").path, &error, 1024
        ) else { throw TinyASRError(message: "Delete the damaged TinyASR model and download it again. " + String(cString: error)) }
        let loaded = Model(handle)
        try Task.checkCancellation()
        guard (0..<tinyasr_lang_count(handle)).contains(where: {
            tinyasr_lang(handle, $0).map { String(cString: $0) } == language.rawValue
        }) else { throw TinyASRError(message: "Wrong TinyASR language. Delete the model and download it again.") }
        return loaded
    }

    func recognize(_ samples: [Float]) throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { return "" }
        guard let model else { throw TinyASRError(message: "Prepare TinyASR before dictation.") }
        var error = [CChar](repeating: 0, count: 1024)
        guard let file = tinyasr_file_new(model.handle, language.rawValue, 4, &error, 1024)
        else { throw TinyASRError(message: String(cString: error)) }
        defer { tinyasr_file_free(file) }

        var result = ""
        let decoder = JSONDecoder()
        func drain() throws {
            while let json = tinyasr_file_next(file) {
                try Task.checkCancellation()
                let data = Data(String(cString: json).utf8)
                for word in try decoder.decode([Word].self, from: data) where !word.text.isEmpty {
                    if !result.isEmpty && word.join != true { result += " " }
                    result += word.text
                }
            }
        }

        try samples.withUnsafeBufferPointer { pcm in
            guard let base = pcm.baseAddress else { return }
            for offset in stride(from: 0, to: pcm.count, by: 16000) {
                try Task.checkCancellation()
                tinyasr_file_push(file, base.advanced(by: offset), min(16000, pcm.count - offset))
                try drain()
            }
        }
        try Task.checkCancellation()
        tinyasr_file_finish(file)
        try drain()
        try Task.checkCancellation()
        return result
    }
}

#if !TINYASR_SMOKE
final class TinyASRProvider: TranscriptionProvider {
    private let engine: TinyASREngine
    private(set) var isReady = false
    var name: String { "TinyASR (" + engine.language.rawValue + ")" }
    var isAvailable: Bool { TinyASRLanguage.supported }
    var shouldClearCacheAfterCancellation: Bool { false }
    func modelsExistOnDisk() -> Bool { engine.filesPresent }

    init(directory: URL, language: TinyASRLanguage) {
        engine = TinyASREngine(directory: directory, language: language)
    }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)?) async throws {
        progressHandler?(engine.filesPresent ? .loading : .preparingDownload)
        let relay = ModelPreparationProgressRelay(progressHandler ?? { _ in })
        try await engine.prepare { relay.report(.downloading($0)) }
        try Task.checkCancellation()
        isReady = true
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        let text = try await engine.recognize(samples)
        return ASRTranscriptionResult(text: text)
    }

    func clearCache() async throws {
        isReady = false
        try await engine.delete()
    }
}
#endif
#endif
