import AVFoundation
import CoreHaptics
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  static var oauthChannel: FlutterMethodChannel?
  private let feedback = TactileFeedback()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    AppDelegate.oauthChannel = FlutterMethodChannel(
      name: "scooter/oauth",
      binaryMessenger: messenger
    )
    FlutterMethodChannel(
      name: "scooter/feedback",
      binaryMessenger: messenger
    ).setMethodCallHandler(feedback.handle)
    FlutterMethodChannel(
      name: "scooter/icon",
      binaryMessenger: messenger
    ).setMethodCallHandler(Self.handleAppIcon)
  }

  private static func handleAppIcon(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let runOnMain = { (block: @escaping () -> Void) in
      if Thread.isMainThread {
        block()
      } else {
        DispatchQueue.main.async(execute: block)
      }
    }
    switch call.method {
    case "get":
      runOnMain {
        result(UIApplication.shared.alternateIconName == "AppIconFront")
      }
    case "set":
      guard let front = call.arguments as? Bool else {
        result(
          FlutterError(
            code: "invalid_args",
            message: "Expected boolean icon flag.",
            details: nil
          )
        )
        return
      }
      runOnMain {
        guard UIApplication.shared.supportsAlternateIcons else {
          result(
            FlutterError(
              code: "unsupported",
              message: "Alternate app icons are not supported on this device.",
              details: nil
            )
          )
          return
        }
        let target: String? = front ? "AppIconFront" : nil
        if UIApplication.shared.alternateIconName == target {
          result(front)
          return
        }
        UIApplication.shared.setAlternateIconName(target) { error in
          DispatchQueue.main.async {
            if let error = error {
              result(
                FlutterError(
                  code: "icon_failed",
                  message: error.localizedDescription,
                  details: nil
                )
              )
            } else {
              result(UIApplication.shared.alternateIconName == "AppIconFront")
            }
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme == "scooterkey" && url.host == "oauth" {
      AppDelegate.oauthChannel?.invokeMethod("onCallback", arguments: url.absoluteString)
      return true
    }
    return super.application(app, open: url, options: options)
  }
}

private final class TactileFeedback {
  private struct Note {
    let hz: Double
    let target: Double
    let vol: Double
    let decay: Double
    let delay: Double
    let bend: Double
    let attack: Double

    init(
      _ hz: Double,
      _ target: Double,
      _ vol: Double,
      _ decay: Double,
      delay: Double = 0,
      bend: Double = 0.009,
      attack: Double = 0.001
    ) {
      self.hz = hz
      self.target = target
      self.vol = vol
      self.decay = decay
      self.delay = delay
      self.bend = bend
      self.attack = attack
    }
  }

  private let sampleRate: Double = 44100
  private let masterGain: Double = 0.58
  private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
  private var audioEngine: AVAudioEngine?
  private var players: [AVAudioPlayerNode] = []
  private var nextPlayer = 0
  private var bufferCache: [String: AVAudioPCMBuffer] = [:]

  private var hapticEngine: CHHapticEngine?
  private var slidePlayer: CHHapticPatternPlayer?
  private var confirmPlayer: CHHapticPatternPlayer?
  private let fallback = UISelectionFeedbackGenerator()
  private var lastTick = -1

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "sound":
      let args = call.arguments as? [String: Any]
      let kind = args?["kind"] as? String ?? "stage"
      let step = (args?["step"] as? NSNumber)?.intValue ?? 0
      playSound(kind: kind, step: step)
    case "slide":
      let progress = Float(call.arguments as? Double ?? 0)
      do {
        try updateHaptic(progress)
      } catch {
        stopHaptic()
        let tick = Int(progress * 12)
        if tick != lastTick { fallback.selectionChanged() }
        lastTick = tick
      }
    case "confirmUnlock":
      playConfirmHaptic()
    case "stop":
      stopHaptic()
      lastTick = -1
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    result(nil)
  }

  private func ensureAudioEngine() -> Bool {
    if let engine = audioEngine {
      if !engine.isRunning {
        try? engine.start()
      }
      return engine.isRunning
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.ambient, options: [.mixWithOthers])
      try session.setActive(true)
      let engine = AVAudioEngine()
      var nodes: [AVAudioPlayerNode] = []
      for _ in 0..<4 {
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        nodes.append(node)
      }
      try engine.start()
      audioEngine = engine
      players = nodes
      return true
    } catch {
      return false
    }
  }

  private func playSound(kind: String, step: Int) {
    guard ensureAudioEngine(), !players.isEmpty else { return }
    let clampedStep = max(0, min(20, step))
    let key = kind == "tick" ? "tick_\(clampedStep)" : kind
    let buffer: AVAudioPCMBuffer
    if let cached = bufferCache[key] {
      buffer = cached
    } else {
      guard let rendered = renderBuffer(kind: kind, step: clampedStep) else { return }
      bufferCache[key] = rendered
      buffer = rendered
    }
    let player = players[nextPlayer]
    nextPlayer = (nextPlayer + 1) % players.count
    if player.isPlaying { player.stop() }
    player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
    player.play()
  }

  private func renderBuffer(kind: String, step: Int) -> AVAudioPCMBuffer? {
    let notes: [Note]
    switch kind {
    case "touch":
      notes = [
        Note(225, 129, 0.72, 0.007, bend: 0.013),
        Note(575, 450, 0.092, 0.004),
      ]
    case "tick":
      let hz = 1850.0 + Double(step) * 26.0
      notes = [
        Note(397, 282, 0.51, 0.0034),
        Note(hz + 52, hz, 0.246, 0.0026),
        Note(5210, 4980, 0.134, 0.0021),
      ]
    case "snap":
      notes = [
        Note(1180, 815, 0.58, 0.0057, bend: 0.004),
        Note(2750, 2680, 0.123, 0.0041),
      ]
    case "land":
      notes = [
        Note(251, 180, 0.69, 0.011, bend: 0.018),
        Note(519, 465, 0.33, 0.010),
        Note(3110, 2605, 0.094, 0.003),
      ]
    case "win":
      notes = [
        Note(660, 659.25, 0.56, 0.108, delay: 0, bend: 0.08, attack: 0.005),
        Note(989, 987.77, 0.48, 0.123, delay: 0.055, bend: 0.08, attack: 0.005),
        Note(1320, 1318.51, 0.42, 0.151, delay: 0.111, bend: 0.08, attack: 0.005),
      ]
    case "lock", "unlock", "deep_lock", "deep_unlock",
      "chime_lock", "chime_unlock", "magnet_lock", "magnet_unlock",
      "vault_lock", "vault_unlock", "shutter_lock", "shutter_unlock",
      "airlock_lock", "airlock_unlock", "marimba_lock", "marimba_unlock",
      "drop_lock", "drop_unlock", "fob_lock", "fob_unlock":
      let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(kind).wav")
      guard let url = Bundle.main.url(forResource: key, withExtension: nil),
        let file = try? AVAudioFile(forReading: url),
        file.processingFormat.sampleRate == sampleRate,
        file.processingFormat.channelCount == 1,
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
      else { return nil }
      do {
        try file.read(into: buffer)
        return buffer
      } catch {
        return nil
      }
    default:
      notes = [
        Note(375, 260, 0.60, 0.0056),
        Note(1410, 1357, 0.29, 0.0045),
        Note(3410, 2300, 0.053, 0.002),
      ]
    }

    let totalSeconds = notes.map { $0.delay + $0.attack + $0.decay * 8.0 }.max() ?? 0.05
    let count = max(64, Int((totalSeconds * sampleRate).rounded()))
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let channel = buffer.floatChannelData?[0]
    else {
      return nil
    }
    buffer.frameLength = AVAudioFrameCount(count)
    for i in 0..<count { channel[i] = 0 }

    for n in notes {
      let startIdx = Int((n.delay * sampleRate).rounded())
      let noteSamples = Int(((n.attack + n.decay * 8.0) * sampleRate).rounded())
      var phase = 0.0
      let ratio = n.target / n.hz
      for i in 0..<noteSamples {
        let idx = startIdx + i
        if idx >= count { break }
        let t = Double(i) / sampleRate
        let freq = (t < n.bend && n.bend > 0) ? n.hz * pow(ratio, t / n.bend) : n.target
        let env = (t < n.attack && n.attack > 0)
          ? n.vol * (t / n.attack)
          : n.vol * exp(-(t - n.attack) / n.decay)
        let sample = Double(channel[idx]) + sin(phase) * env * masterGain
        channel[idx] = Float(max(-1.0, min(1.0, sample)))
        phase += 2.0 * Double.pi * freq / sampleRate
      }
    }
    return buffer
  }

  private func startHapticEngine() throws -> CHHapticEngine {
    if let engine = hapticEngine {
      try engine.start()
      return engine
    }
    let engine = try CHHapticEngine()
    engine.playsHapticsOnly = true
    engine.isAutoShutdownEnabled = true
    try engine.start()
    hapticEngine = engine
    return engine
  }

  private func updateHaptic(_ progress: Float) throws {
    if slidePlayer == nil {
      let engine = try startHapticEngine()
      let event = CHHapticEvent(
        eventType: .hapticContinuous,
        parameters: [
          CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
          CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2),
        ],
        relativeTime: 0,
        duration: 10
      )
      let pattern = try CHHapticPattern(events: [event], parameters: [])
      slidePlayer = try engine.makePlayer(with: pattern)
      try slidePlayer?.start(atTime: CHHapticTimeImmediate)
    }
    try slidePlayer?.sendParameters(
      [
        CHHapticDynamicParameter(
          parameterID: .hapticIntensityControl,
          value: 0.12 + 0.66 * progress * progress,
          relativeTime: 0
        ),
        CHHapticDynamicParameter(
          parameterID: .hapticSharpnessControl,
          value: 0.52 * progress,
          relativeTime: 0
        ),
      ],
      atTime: CHHapticTimeImmediate
    )
  }

  private func playConfirmHaptic() {
    do {
      let engine = try startHapticEngine()
      let events = [Float(0.45), 0.7, 1.0].enumerated().map { index, intensity in
        CHHapticEvent(
          eventType: .hapticTransient,
          parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: intensity * 0.8),
          ],
          relativeTime: Double(index) * 0.055
        )
      }
      let pattern = try CHHapticPattern(events: events, parameters: [])
      confirmPlayer = try engine.makePlayer(with: pattern)
      try confirmPlayer?.start(atTime: CHHapticTimeImmediate)
    } catch {
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }
  }

  private func stopHaptic() {
    try? slidePlayer?.stop(atTime: CHHapticTimeImmediate)
    slidePlayer = nil
  }
}
