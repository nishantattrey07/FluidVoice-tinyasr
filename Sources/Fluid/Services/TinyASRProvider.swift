#if canImport(CTinyASR)
import CTinyASR
import Foundation

nonisolated enum TinyASRLanguage: String {
    case en, hi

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

    init(directory: URL, language: TinyASRLanguage) {
        self.directory = directory
        self.language = language
    }

    nonisolated var filesPresent: Bool {
        [language.filename, "silero_vad.onnx"].allSatisfy {
            FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0).path)
        }
    }

    func unload() { model = nil }

    func load() throws {
        try Task.checkCancellation()
        guard model == nil else { return }
        var error = [CChar](repeating: 0, count: 1024)
        guard let handle = tinyasr_load_file(
            directory.appendingPathComponent(language.filename).path,
            directory.appendingPathComponent("silero_vad.onnx").path, &error, 1024
        ) else { throw TinyASRError(message: "TinyASR load failed: " + String(cString: error)) }
        let loaded = Model(handle)
        try Task.checkCancellation()
        model = loaded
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
    var isAvailable: Bool { engine.filesPresent }
    func modelsExistOnDisk() -> Bool { engine.filesPresent }

    init(directory: URL, language: TinyASRLanguage) {
        engine = TinyASREngine(directory: directory, language: language)
    }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)?) async throws {
        progressHandler?(.loading)
        try await engine.load()
        isReady = true
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        let text = try await engine.recognize(samples)
        return ASRTranscriptionResult(text: text)
    }

    func clearCache() async throws {
        isReady = false
        await engine.unload()
    }
}
#endif
#endif
