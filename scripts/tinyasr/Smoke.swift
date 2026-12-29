import Foundation

@main
struct Smoke {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 3, let language = TinyASRLanguage(rawValue: args[2]) else {
            throw TinyASRError(message: "Expected model directory and en or hi.")
        }
        let engine = TinyASREngine(directory: URL(fileURLWithPath: args[1]), language: language)
        try await engine.load()
        let silence = try await engine.recognize([Float](repeating: 0, count: 32000))
        guard silence.isEmpty else { throw TinyASRError(message: "Speech detected in silence.") }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard !data.isEmpty, data.count.isMultiple(of: MemoryLayout<Float>.size) else {
            throw TinyASRError(message: "Expected nonempty mono Float32 PCM.")
        }
        let samples = data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 4).map { bytes.loadUnaligned(fromByteOffset: $0, as: Float.self) }
        }
        let text = try await engine.recognize(samples)
        guard !text.isEmpty else { throw TinyASRError(message: "No speech recognized.") }
        await engine.unload()
        print(text)
    }
}
