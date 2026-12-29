import Foundation

@main
struct Smoke {
    static func memory() -> String {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return "RSS unavailable" }
        return String(format: "RSS %.1f MiB peak %.1f MiB", Double(info.resident_size) / 1048576, Double(info.resident_size_max) / 1048576)
    }

    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 3, let language = TinyASRLanguage(rawValue: args[2]) else {
            throw TinyASRError(message: "Expected model directory and en or hi.")
        }
        let engine = TinyASREngine(directory: URL(fileURLWithPath: args[1]), language: language)
        print("Before load", memory())
        let start = CFAbsoluteTimeGetCurrent()
        try await engine.load()
        print(String(format: "Load %.3f s", CFAbsoluteTimeGetCurrent() - start), memory())
        let silence = try await engine.recognize([Float](repeating: 0, count: 32000))
        guard silence.isEmpty else { throw TinyASRError(message: "Speech detected in silence.") }
        var seed: UInt32 = 42
        let noise = (0..<48000).map { _ -> Float in
            seed = 1664525 &* seed &+ 1013904223
            return (Float(seed) / Float(UInt32.max) - 0.5) * 0.04
        }
        let noiseText = try await engine.recognize(noise)
        print("Noise:", noiseText.isEmpty ? "no text" : noiseText)
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard !data.isEmpty, data.count.isMultiple(of: MemoryLayout<Float>.size) else {
            throw TinyASRError(message: "Expected nonempty mono Float32 PCM.")
        }
        let samples = data.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count, by: 4).map { bytes.loadUnaligned(fromByteOffset: $0, as: Float.self) }
        }
        let seconds = Double(samples.count) / 16000
        let repeats = max(1, Int(ProcessInfo.processInfo.environment["TINYASR_REPEATS"] ?? "") ?? 1)
        var first = ""
        for index in 0..<repeats {
            let start = CFAbsoluteTimeGetCurrent()
            let cpu = clock()
            let text = try await engine.recognize(samples)
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            let utilization = Double(clock() - cpu) / Double(CLOCKS_PER_SEC) / elapsed * 100
            print(String(format: "%.3f s audio, %.3f s decode, RTF %.4f, CPU %.1f%%", seconds, elapsed, elapsed / seconds, utilization), memory())
            if index == 0 { first = text }
            guard !text.isEmpty, text == first else { throw TinyASRError(message: "Missing or inconsistent speech.") }
        }
        await engine.unload()
        print("After unload", memory())
        print(first)
    }
}
