import CoreAudio
import Foundation

struct Microphone: Identifiable, Hashable {
    let id: String              // 뺐다 꽂아도 같은 이름표(UID)
    let name: String
    let device: AudioDeviceID

    /// 지금 꽂혀 있는 입력 장치. 목록만 읽고 소리는 듣지 않는다.
    static func all() -> [Microphone] {
        let devices: [AudioDeviceID] = list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
        return devices.compactMap { device in
            let streams: [AudioStreamID] = list(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
            let hidden: [UInt32] = list(device, kAudioDevicePropertyIsHidden)
            guard !streams.isEmpty, hidden.first != 1,
                  let id = text(device, kAudioDevicePropertyDeviceUID), let name = text(device, kAudioObjectPropertyName),
                  !id.hasPrefix("CADefaultDeviceAggregate") else { return nil }   // macOS가 녹음할 때 잠깐 만드는 장치
            return Microphone(id: id, name: name, device: device)
        }
    }

    static var systemDefault: AudioDeviceID? {
        let found: [AudioDeviceID] = list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
        return found.first { $0 != kAudioObjectUnknown }
    }

    static func isConnected(_ device: AudioDeviceID) -> Bool {
        list(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).contains(device)
    }

    /// 장치를 꽂거나 뺄 때마다 메인 스레드에서 부른다. 앱이 켜져 있는 내내 쓴다.
    static func onChange(_ action: @escaping () -> Void) {
        var address = property(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in action() }
    }

    private static func property(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func list(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [UInt32] {
        var address = property(selector, scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size) / 4))
    }

    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = property(selector), size = UInt32(MemoryLayout<CFString?>.size), value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
