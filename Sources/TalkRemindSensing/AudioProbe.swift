import Foundation
import CoreAudio
import AppKit
import TalkRemindCore

/// Answers exactly one question: which processes currently hold the audio
/// input, and are any of them a known dictation app? No audio is captured,
/// read, or ever touched — this only inspects CoreAudio's process registry
/// (bauplan §3.3, bauplan §1: "Kein Mikrofonzugriff").
///
/// Uses `kAudioHardwarePropertyProcessObjectList`, available since macOS
/// 14.2. On 14.0/14.1 this degrades to an empty result — Tier 3 detection
/// simply doesn't fire on those releases, which the PRD accepts (F-DICT-1
/// footnote / bauplan target OS note).
public final class AudioProbe {
    public struct RunningInputProcess {
        public let pid: pid_t
        public let bundleID: String?
    }

    public init() {}

    /// Returns every process CoreAudio reports as currently running audio
    /// input. Filtered to processes we can resolve a bundle identifier
    /// for — bare daemons like `coreaudiod` are dropped (bauplan §6 note).
    public func currentInputProcesses() -> [RunningInputProcess] {
        guard let processObjectIDs = fetchProcessObjectList() else { return [] }

        var result: [RunningInputProcess] = []
        for objectID in processObjectIDs {
            guard isRunningInput(objectID) else { continue }
            guard let pid = fetchPID(objectID) else { continue }
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            guard bundleID != nil else { continue } // drop unresolvable system daemons
            result.append(RunningInputProcess(pid: pid, bundleID: bundleID))
        }
        return result
    }

    // MARK: - CoreAudio plumbing

    private func fetchProcessObjectList() -> [AudioObjectID]? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize)
        guard status == noErr, dataSize > 0 else {
            if status != noErr {
                TLog.debug(.audio, "process object list unavailable (likely macOS < 14.2)", fields: ["osstatus": String(status)])
            }
            return nil
        }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var objectIDs = [AudioObjectID](repeating: 0, count: count)
        status = objectIDs.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, buffer.baseAddress!)
        }
        guard status == noErr else { return nil }
        return objectIDs
    }

    private func isRunningInput(_ objectID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var isRunning: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &isRunning)
        return status == noErr && isRunning != 0
    }

    private func fetchPID(_ objectID: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var dataSize = UInt32(MemoryLayout<pid_t>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &pid)
        return status == noErr ? pid : nil
    }
}
