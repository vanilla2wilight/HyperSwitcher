import Foundation
import os

public enum HidutilManager {
    public static let capsLockHIDUsage: UInt64 = 0x700000039 // 30064771129
    public static let f18HIDUsage: UInt64 = 0x70000006D      // 30064771181

    public static let srcKey = "HIDKeyboardModifierMappingSrc"
    public static let dstKey = "HIDKeyboardModifierMappingDst"

    private struct ModificationState: Sendable {
        var didModify: Bool = false
        var previousCapsLockDst: UInt64? = nil
    }

    private static let stateLock = OSAllocatedUnfairLock(initialState: ModificationState())
    private static let commandTimeoutSeconds: TimeInterval = 2.0

    public enum HidutilError: LocalizedError, Sendable {
        case executionFailed(status: Int32, message: String)
        case launchFailed(String)
        case timedOut
        case serializationFailed

        public var errorDescription: String? {
            switch self {
            case let .executionFailed(status, message):
                return "hidutil 退出码 \(status): \(message)"
            case let .launchFailed(message):
                return "无法执行 hidutil: \(message)"
            case .timedOut:
                return "hidutil 执行超时"
            case .serializationFailed:
                return "无法序列化 UserKeyMapping 配置"
            }
        }
    }

    @discardableResult
    public static func applyCapsLockToF18() -> Result<Void, Error> {
        let existing: [[String: UInt64]]
        switch runHidutil(arguments: ["property", "--get", "UserKeyMapping"]) {
        case let .success(output):
            existing = parseExistingMappings(output: output)
        case let .failure(error):
            return .failure(error)
        }

        let priorNonF18Dst = existing.first {
            $0[srcKey] == capsLockHIDUsage && $0[dstKey] != f18HIDUsage
        }?[dstKey]

        let merged = mergeCapsLockMapping(into: existing)
        guard let payload = encodeUserKeyMappingPayload(merged) else {
            return .failure(HidutilError.serializationFailed)
        }

        return runHidutil(arguments: ["property", "--set", payload]).map { _ in
            stateLock.withLock { state in
                if !state.didModify {
                    state.previousCapsLockDst = priorNonF18Dst
                }
                state.didModify = true
            }
        }
    }

    @discardableResult
    public static func restoreDefaultMapping() -> Result<Void, Error> {
        let snapshot = stateLock.withLock { $0 }
        let existingOutputResult = runHidutil(arguments: ["property", "--get", "UserKeyMapping"])

        let existing: [[String: UInt64]]
        switch existingOutputResult {
        case let .success(output):
            existing = parseExistingMappings(output: output)
        case let .failure(error):
            if !snapshot.didModify {
                return .success(())
            }
            return .failure(error)
        }

        guard let remaining = planRestoreMappings(
            existing: existing,
            modifiedByUs: snapshot.didModify,
            previousCapsLockDst: snapshot.previousCapsLockDst
        ) else {
            return .success(())
        }

        guard let payload = encodeUserKeyMappingPayload(remaining) else {
            return .failure(HidutilError.serializationFailed)
        }

        return runHidutil(arguments: ["property", "--set", payload]).map { _ in
            stateLock.withLock { state in
                state.didModify = false
                state.previousCapsLockDst = nil
            }
        }
    }

    public static func planRestoreMappings(
        existing: [[String: UInt64]],
        modifiedByUs: Bool,
        previousCapsLockDst: UInt64? = nil
    ) -> [[String: UInt64]]? {
        let hasCapsLockToF18 = existing.contains {
            $0[srcKey] == capsLockHIDUsage && $0[dstKey] == f18HIDUsage
        }
        if !modifiedByUs && !hasCapsLockToF18 {
            return nil
        }

        var filtered = existing.filter {
            !($0[srcKey] == capsLockHIDUsage && $0[dstKey] == f18HIDUsage)
        }
        if modifiedByUs, let previousDst = previousCapsLockDst, previousDst != f18HIDUsage {
            filtered.removeAll { $0[srcKey] == capsLockHIDUsage }
            filtered.append([srcKey: capsLockHIDUsage, dstKey: previousDst])
        }
        return filtered
    }

    public static func isCapsLockMappedToF18() -> Bool {
        switch runHidutil(arguments: ["property", "--get", "UserKeyMapping"]) {
        case let .success(output):
            return parseIsCapsLockMappedToF18(output: output)
        case .failure:
            return false
        }
    }

    public static func parseIsCapsLockMappedToF18(output: String) -> Bool {
        let mappings = parseExistingMappings(output: output)
        return mappings.contains { entry in
            entry[srcKey] == capsLockHIDUsage && entry[dstKey] == f18HIDUsage
        }
    }

    public static func parseExistingMappings(output: String) -> [[String: UInt64]] {
        let nsRange = NSRange(output.startIndex..<output.endIndex, in: output)
        guard let blockRegex = try? NSRegularExpression(pattern: #"\{([^}]*)\}"#, options: [.dotMatchesLineSeparators]) else {
            return []
        }

        var results: [[String: UInt64]] = []
        var seenPairs = Set<String>()

        for match in blockRegex.matches(in: output, options: [], range: nsRange) {
            guard match.numberOfRanges > 1,
                  let blockRange = Range(match.range(at: 1), in: output) else {
                continue
            }
            let block = String(output[blockRange])
            guard let src = extractUsageValue(for: srcKey, in: block),
                  let dst = extractUsageValue(for: dstKey, in: block) else {
                continue
            }
            let dedupKey = "\(src)->\(dst)"
            if seenPairs.insert(dedupKey).inserted {
                results.append([srcKey: src, dstKey: dst])
            }
        }
        return results
    }

    public static func mergeCapsLockMapping(into existing: [[String: UInt64]]) -> [[String: UInt64]] {
        var filtered = removeCapsLockMapping(from: existing)
        filtered.append([srcKey: capsLockHIDUsage, dstKey: f18HIDUsage])
        return filtered
    }

    public static func removeCapsLockMapping(from existing: [[String: UInt64]]) -> [[String: UInt64]] {
        existing.filter { $0[srcKey] != capsLockHIDUsage }
    }

    private static func extractUsageValue(for key: String, in block: String) -> UInt64? {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let pattern = #"(?:"?"# + escapedKey + #""?\s*[:=]\s*"?(0x[0-9a-fA-F]+|\d+)"?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(block.startIndex..<block.endIndex, in: block)
        guard let match = regex.firstMatch(in: block, options: [], range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: block) else {
            return nil
        }
        let raw = String(block[valueRange])
        if raw.lowercased().hasPrefix("0x") {
            return UInt64(raw.dropFirst(2), radix: 16)
        }
        return UInt64(raw, radix: 10)
    }

    private static func encodeUserKeyMappingPayload(_ mappings: [[String: UInt64]]) -> String? {
        let object: [String: Any] = ["UserKeyMapping": mappings]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    private static let maxOutputBytes = 1_048_576

    private static func runHidutil(arguments: [String]) -> Result<String, Error> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin", "LANG": "C"]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let exitSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            return .failure(HidutilError.launchFailed(error.localizedDescription))
        }

        let pipeDataLock = OSAllocatedUnfairLock(initialState: (stdout: Data(), stderr: Data()))
        let pipeGroup = DispatchGroup()

        pipeGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = (try? stdoutPipe.fileHandleForReading.read(upToCount: maxOutputBytes)) ?? Data()
            pipeDataLock.withLock { $0.stdout = data }
            pipeGroup.leave()
        }

        pipeGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = (try? stderrPipe.fileHandleForReading.read(upToCount: maxOutputBytes)) ?? Data()
            pipeDataLock.withLock { $0.stderr = data }
            pipeGroup.leave()
        }

        if exitSemaphore.wait(timeout: .now() + commandTimeoutSeconds) == .timedOut {
            process.terminate()
            _ = exitSemaphore.wait(timeout: .now() + 0.5)
            _ = pipeGroup.wait(timeout: .now() + 0.5)
            return .failure(HidutilError.timedOut)
        }

        pipeGroup.wait()

        let (stdoutData, stderrData) = pipeDataLock.withLock { ($0.stdout, $0.stderr) }
        let stdoutText = String(data: stdoutData, encoding: .utf8) ?? ""
        let stderrText = String(data: stderrData, encoding: .utf8) ?? ""

        if process.terminationStatus == 0 {
            return .success(stdoutText)
        }
        let message = stderrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
            : stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(HidutilError.executionFailed(status: process.terminationStatus, message: message))
    }
}
