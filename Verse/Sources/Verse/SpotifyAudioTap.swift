import AppKit
import AudioToolbox
import CoreAudio

/// Listens to Spotify's own sound output (never the microphone) with a Core Audio process tap.
/// macOS asks the user for "System Audio Recording" permission the first time. Nothing is stored.
/// Call everything on one serial queue.
@available(macOS 14.2, *)
final class SpotifyAudioTap {
    struct TapError: Error { let step: String; let code: OSStatus }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let audioQueue = DispatchQueue(label: "verse.audio", qos: .userInteractive)

    deinit { stop() }

    /// `makeHandler` gets the sample rate and returns the callback for each mono sample block.
    func start(makeHandler: (Double) -> ((UnsafeBufferPointer<Float>, Int) -> Void)) throws {
        let processes = Self.spotifyProcesses()
        guard !processes.isEmpty else { throw TapError(step: "Spotify has no audio yet", code: 0) }

        do {
            let description = CATapDescription(stereoMixdownOfProcesses: processes)
            description.uuid = UUID()
            description.name = "Verse"
            description.isPrivate = true
            description.muteBehavior = .unmuted
            try check("create tap", AudioHardwareCreateProcessTap(description, &tapID))

            var format = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            var address = Self.address(kAudioTapPropertyFormat)
            try check("read format", AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format))

            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Verse Listener",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]]
            ]
            try check("create device", AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID))

            let handler = makeHandler(format.mSampleRate > 0 ? format.mSampleRate : 44100)
            try check("attach", AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, audioQueue) { _, input, _, _, _ in
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                guard let first = buffers.first, let data = first.mData else { return }
                let samples = UnsafeBufferPointer(
                    start: data.assumingMemoryBound(to: Float.self),
                    count: Int(first.mDataByteSize) / MemoryLayout<Float>.size)
                handler(samples, max(1, Int(first.mNumberChannels)))
            })
            try check("start", AudioDeviceStart(deviceID, procID))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw TapError(step: step, code: status) }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// Spotify plays through the app or one of its helpers, so match them all.
    private static func spotifyProcesses() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var bundle = address(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &bundle, 0, nil, &nameSize, &name) == noErr,
                  let value = name?.takeRetainedValue() else { return false }
            return (value as String).hasPrefix("com.spotify.client")
        }
    }
}
