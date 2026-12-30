import AVFoundation
import CoreAudio

func check(_ name: String, _ body: () throws -> String) {
    do { print("HOST \(name) pass \(try body())") } catch { print("HOST \(name) fail \(error)") }
    fflush(stdout)
}

func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> (OSStatus, T) {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
    return (status, value)
}

func channels(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
    return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
}

check("devices") {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &devices)
    let names = devices.map { device -> String in
        let (_, name) = property(device, kAudioObjectPropertyName, "" as CFString)
        return "[\(name) in=\(channels(device, kAudioObjectPropertyScopeInput)) out=\(channels(device, kAudioObjectPropertyScopeOutput))]"
    }
    let input = property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)).1
    let output = property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)).1
    return "status=\(status) count=\(devices.count) \(names.joined(separator: " ")) defaultInput=\(input) defaultOutput=\(output)"
}

let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

check("stubbed-recording") {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".caf")
    let input = ToneInput()
    let recorder = Recorder(input: input)
    try recorder.start(writingTo: url, format: input.format)
    recorder.stop()
    if let failure = recorder.failure { throw failure }
    let file = try AVAudioFile(forReading: url)
    guard file.length == 22_050 else { throw AudioFailure.noBuffer }
    return "frames=\(file.length)"
}

check("playback") {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    try engine.start()
    let played = DispatchSemaphore(value: 0)
    node.scheduleBuffer(try tone(seconds: 1, format: format), completionCallbackType: .dataPlayedBack) { _ in played.signal() }
    node.play()
    guard played.wait(timeout: .now() + 60) == .success else { throw AudioFailure.notStarted }
    engine.stop()
    return "played"
}

print("HOST microphone-permission \(AVCaptureDevice.authorizationStatus(for: .audio).rawValue) capture-devices=\(AVCaptureDevice.default(for: .audio)?.localizedName ?? "none")")
