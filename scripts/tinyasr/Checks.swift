import Foundation

@main
struct Checks {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let archive = source.appendingPathComponent("silero_vad.onnx.gz")
        let damaged = root.appendingPathComponent("bad.gz")
        try Data(contentsOf: archive).dropLast(10).write(to: damaged)
        do {
            try TinyASREngine.expand(damaged, to: root.appendingPathComponent("bad"))
            fatalError("Invalid gzip accepted")
        } catch is TinyASRError {}
        for language in [TinyASRLanguage.en, .hi] {
            let directory = root.appendingPathComponent(language.rawValue)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let engine = TinyASREngine(directory: directory, language: language)
            precondition(!engine.filesPresent)
            do {
                try await engine.load()
                fatalError("Missing files accepted")
            } catch is CocoaError {}
            try TinyASREngine.expand(archive, to: directory.appendingPathComponent("silero_vad.onnx"))
            try Data("bad model".utf8).write(to: directory.appendingPathComponent(language.filename))
            for _ in 0..<10 {
                do {
                    try await engine.load()
                    fatalError("Invalid model accepted")
                } catch is TinyASRError {}
            }
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await engine.load()
            }
            do {
                try await task.value
                fatalError("Cancelled load succeeded")
            } catch is CancellationError {}
            try await engine.prepare(fetch: { url, _ in
                let copy = root.appendingPathComponent(UUID().uuidString)
                try FileManager.default.copyItem(at: source.appendingPathComponent(url.lastPathComponent), to: copy)
                return (copy, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }, report: { _ in })
            precondition(engine.filesPresent)
            await engine.unload()
            try await engine.prepare(fetch: { _, _ in fatalError("Offline load used network") }, report: { _ in })
            let speech = try Data(contentsOf: source.appendingPathComponent("speech.raw"))
            let pcm = speech.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let long = Array(repeating: pcm, count: 80).flatMap { $0 }
            let recognition = Task { try await engine.recognize(long) }
            try await Task.sleep(for: .milliseconds(15))
            recognition.cancel()
            do {
                _ = try await recognition.value
                fatalError("Cancelled decode succeeded")
            } catch is CancellationError {}
            for _ in 0..<5 {
                let text = try await engine.recognize(pcm)
                if language == .en { precondition(!text.isEmpty) }
            }
            await engine.unload()
            let handle = try FileHandle(forWritingTo: directory.appendingPathComponent(language.filename))
            try handle.write(contentsOf: Data("damage".utf8))
            try handle.close()
            do {
                try await engine.load()
                fatalError("Same-size corruption accepted")
            } catch is TinyASRError {}
            try await engine.delete()
            precondition(!engine.filesPresent)
            try await engine.delete()
            print("\(language.rawValue) passed")
        }
    }
}
