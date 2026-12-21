import AfterglowCore
import AudioToolbox
import CoreAudio
import OSLog
import Synchronization

/// Listens to one app (Spotify) through a passive Core Audio process tap. Nothing is
/// muted, rerouted or recorded: only the last few milliseconds are kept, in memory.
@MainActor
final class AppAudio {
    enum Status: Equatable { case idle, listening, silent, failed(OSStatus) }

    private(set) var status = Status.idle {
        didSet { if status != oldValue { log.notice("audio: \(String(describing: self.status), privacy: .public)") } }
    }
    private let log = Logger(subsystem: "wtf.cryo.afterglow", category: "audio")
    private let bundleID: String
    private var session: TapSession?
    private var quietFor: TimeInterval = 0
    private var silentFor: TimeInterval = 0

    init(bundleID: String) { self.bundleID = bundleID }

    var sampleRate: Float { session?.sampleRate ?? 48_000 }

    /// Call about once a second. The tap only runs while the app is actually playing, because an
    /// active audio stream keeps the Mac from going to sleep.
    func refresh(elapsed: TimeInterval) {
        let processes = appProcesses()
        let playing = processes.contains { $0.value(kAudioProcessPropertyIsRunningOutput, default: UInt32(0)) != 0 }
        quietFor = playing ? 0 : quietFor + elapsed
        if let session, quietFor > 5 || session.processes != processes || session.outputUID != Self.defaultOutputUID() {
            session.stop()
            self.session = nil
            status = .idle
        }
        if playing, session == nil {
            do {
                session = try TapSession(processes: processes)
                silentFor = 0
                status = .listening
            } catch {
                status = .failed(error.status)
            }
        }
        if let session {
            silentFor = session.ring.takeHeardSound() ? 0 : silentFor + elapsed
            status = silentFor > 6 ? .silent : .listening
        }
    }

    /// The newest window of samples, or an older one if `delay` seconds is given.
    func latest(delay: Float) -> [Float]? { session?.ring.latest(delay: Int(delay * sampleRate)) }

    func stop() {
        session?.stop()
        session = nil
        status = .idle
    }

    /// The app and its helpers, e.g. "com.spotify.client" and "com.spotify.client.helper".
    private func appProcesses() -> [AudioObjectID] {
        AudioObjectID(kAudioObjectSystemObject)
            .array(kAudioHardwarePropertyProcessObjectList, of: AudioObjectID.self)
            .filter { process in
                guard let id = process.string(kAudioProcessPropertyBundleID) else { return false }
                return id == bundleID || id.hasPrefix(bundleID + ".")
            }
            .sorted()
    }

    fileprivate static func defaultOutputUID() -> String? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let device = system.value(kAudioHardwarePropertyDefaultOutputDevice, default: AudioObjectID(kAudioObjectUnknown))
        return device == kAudioObjectUnknown ? nil : device.string(kAudioDevicePropertyDeviceUID)
    }
}

struct AudioError: Error { let status: OSStatus }

/// The last half second or so of mono samples, written by the audio thread and read by the UI.
final class SampleRing: Sendable {
    private static let capacity = BeatAnalyzer.windowSize + 32_768
    private struct State {
        var samples = [Float](repeating: 0, count: SampleRing.capacity)
        var next = 0
        var heardSound = false
    }
    private let state = Mutex(State())

    /// Audio thread: never waits. If the UI holds the lock, this block is dropped.
    func write(_ list: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        // The tap's stream comes after any inputs the output device has of its own.
        guard let buffer = buffers.last, let data = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
        let input = data.assumingMemoryBound(to: Float.self)
        _ = state.withLockIfAvailable { state in
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels { sum += input[frame * channels + channel] }
                state.samples[state.next] = sum / Float(channels)
                state.next = (state.next + 1) % Self.capacity
                if abs(sum) > 1e-5 { state.heardSound = true }
            }
        }
    }

    func latest(delay: Int) -> [Float] {
        let back = BeatAnalyzer.windowSize + min(max(0, delay), Self.capacity - BeatAnalyzer.windowSize)
        return state.withLock { state in
            let start = state.next - back + Self.capacity
            return (0..<BeatAnalyzer.windowSize).map { state.samples[(start + $0) % Self.capacity] }
        }
    }

    func takeHeardSound() -> Bool {
        state.withLock { state in
            defer { state.heardSound = false }
            return state.heardSound
        }
    }
}

/// One live tap plus the private aggregate device needed to read from it.
@MainActor
private final class TapSession {
    let ring = SampleRing()
    let sampleRate: Float
    let outputUID: String
    let processes: [AudioObjectID]
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var callback: AudioDeviceIOProcID?

    init(processes: [AudioObjectID]) throws(AudioError) {
        self.processes = processes
        guard let outputUID = AppAudio.defaultOutputUID() else {
            throw AudioError(status: kAudioHardwareBadDeviceError)
        }
        self.outputUID = outputUID

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Afterglow"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var newTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &newTap)
        guard tapStatus == noErr else { throw AudioError(status: tapStatus) }

        let format = newTap.value(kAudioTapPropertyFormat, default: AudioStreamBasicDescription())
        sampleRate = format.mSampleRate > 0 ? Float(format.mSampleRate) : 48_000
        tap = newTap

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Afterglow",
            kAudioAggregateDeviceUIDKey: "wtf.cryo.afterglow.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        do {
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device))
            // @Sendable keeps this off the main actor: it runs on Core Audio's own queue.
            let block: @Sendable (
                UnsafePointer<AudioTimeStamp>, UnsafePointer<AudioBufferList>, UnsafePointer<AudioTimeStamp>,
                UnsafeMutablePointer<AudioBufferList>, UnsafePointer<AudioTimeStamp>
            ) -> Void = { [ring] _, input, _, _, _ in ring.write(input) }
            let queue = DispatchQueue(label: "afterglow.audio", qos: .userInteractive)
            try check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, queue, block))
            try check(AudioDeviceStart(device, callback))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if let callback {
            AudioDeviceStop(device, callback)
            AudioDeviceDestroyIOProcID(device, callback)
        }
        callback = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }
}

private func check(_ status: OSStatus) throws(AudioError) {
    guard status == noErr else { throw AudioError(status: status) }
}

private extension AudioObjectID {
    func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func value<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, default fallback: T) -> T {
        var address = address(selector)
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr ? value : fallback
    }

    func array<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, of type: T.Type) -> [T] {
        var address = address(selector)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        return [T](unsafeUninitializedCapacity: Int(size) / MemoryLayout<T>.stride) { buffer, count in
            guard let base = buffer.baseAddress else { return }
            let status = AudioObjectGetPropertyData(self, &address, 0, nil, &size, base)
            count = status == noErr ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
