import AVFoundation
import Foundation
import os

/// Real-time procedural cute audio synthesizer for Symbiotic.
/// Zero audio files: generates Bubble's squishy vocal chirps/giggles/songs,
/// sparkling marimba & celesta foley, bubbly water splashes, and a gentle
/// day/night cozy ambient soundscape via AVAudioEngine.
@MainActor
final class CuteAudio {
    static let shared = CuteAudio()

    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let core = SynthCore()
    private var purrStep = 0
    private var songIndex = 0

    var isMuted: Bool {
        didSet {
            UserDefaults.standard.set(isMuted, forKey: "audio.muted")
            core.setMuted(isMuted)
        }
    }

    private init() {
        self.isMuted = UserDefaults.standard.bool(forKey: "audio.muted")
        core.setMuted(isMuted)
        setupEngine()
    }

    private func setupEngine() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            print("Symbiotic audio session: \(error.localizedDescription)")
        }

        let mainFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        let sampleRate = mainFormat.sampleRate > 0 ? mainFormat.sampleRate : 44_100
        let channels = max(AVAudioChannelCount(1), min(mainFormat.channelCount, 2))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels) else { return }

        let synth = core
        synth.setSampleRate(Float(sampleRate))

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            synth.render(frameCount: Int(frameCount), buffers: abl)
            return noErr
        }
        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.9

        startIfNeeded()
    }

    func startIfNeeded() {
        guard !engine.isRunning else { return }
        do {
            try engine.start()
        } catch {
            print("Symbiotic audio start failed: \(error.localizedDescription)")
        }
    }

    func setActive(_ active: Bool) {
        if active {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {}
            startIfNeeded()
        } else {
            if engine.isRunning {
                engine.pause()
            }
        }
    }

    /// Updates ambient soundscape mood (hour of day, whether Bubble sleeps, built island landmarks).
    func setEnvironment(hour: Float, sleeping: Bool, hasCampfire: Bool, hasChimes: Bool) {
        core.setEnvironment(hour: hour, sleeping: sleeping, hasCampfire: hasCampfire, hasChimes: hasChimes)
    }

    // MARK: - Bubble's Sickeningly Cute Voice

    /// Squishy rubbery "bwoip-meep!" when poked.
    func poke() {
        startIfNeeded()
        let base: Float = [480, 523.25, 587.33].randomElement() ?? 523.25
        core.addVoice(delay: 0, dur: 0.14, f0: base * 0.85, f1: base * 1.62, amp: 0.28, wave: .voice, vibRate: 18, vibDepth: 0.035, pan: 0)
        core.addVoice(delay: 0.04, dur: 0.09, f0: base * 1.5, f1: base * 1.85, amp: 0.14, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0.1)
    }

    /// Cozy melodic purr-coo when petted — climbs gently in a sweet pentatonic curve.
    func petPurr() {
        startIfNeeded()
        let notes: [Float] = [523.25, 587.33, 659.25, 783.99, 659.25, 587.33]
        let f = notes[purrStep % notes.count]
        purrStep += 1
        // warm rising "mrrp~" coo with fluttery purr vibrato
        core.addVoice(delay: 0, dur: 0.24, f0: f * 0.88, f1: f * 1.18, amp: 0.21, wave: .voice, vibRate: 26, vibDepth: 0.045, pan: Float.random(in: -0.15...0.15))
        core.addVoice(delay: 0.06, dur: 0.22, f0: f * 1.5, f1: f * 1.5, amp: 0.06, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Adorable 4-syllable ascending "hee-hee-hee-hee!" giggle.
    /// `proximity` (0..1) makes Hide & Seek giggles louder and brighter as you look toward Bubble.
    func giggle(proximity: Float = 1.0) {
        startIfNeeded()
        let p = max(0.32, min(1.0, proximity))
        let notes: [Float] = [880, 987.77, 1046.5, 1318.5]
        for (i, f) in notes.enumerated() {
            let t = Float(i) * 0.095
            let pan = (i % 2 == 0 ? -0.15 : 0.15) as Float
            core.addVoice(delay: t, dur: 0.095, f0: f * 0.82, f1: f * 1.12, amp: 0.22 * p, wave: .voice, vibRate: 16, vibDepth: 0.025, pan: pan)
        }
        core.addVoice(delay: 0.36, dur: 0.22, f0: 1567.98, f1: 1567.98, amp: 0.10 * p, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Cute tiny "nom-nom-nom!" munching pops followed by a happy rising "mm-hmm!" chime.
    func nom() {
        startIfNeeded()
        for i in 0..<3 {
            let t = Float(i) * 0.115
            let f: Float = 360 + Float(i) * 45
            core.addVoice(delay: t, dur: 0.075, f0: f, f1: f * 1.55, amp: 0.22, wave: .bubble, vibRate: 0, vibDepth: 0, pan: Float(i - 1) * 0.12)
        }
        // happy "mm-hmm!" fifth + sparkle
        core.addVoice(delay: 0.36, dur: 0.16, f0: 523.25, f1: 783.99, amp: 0.24, wave: .voice, vibRate: 14, vibDepth: 0.02, pan: 0)
        core.addVoice(delay: 0.44, dur: 0.30, f0: 1046.5, f1: 1046.5, amp: 0.14, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0.15)
    }

    /// Funny squishy descending "bleegh~" for sour berries.
    func sour() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.34, f0: 620, f1: 230, amp: 0.26, wave: .voice, vibRate: 28, vibDepth: 0.08, pan: 0)
        core.addVoice(delay: 0.08, dur: 0.18, f0: 320, f1: 180, amp: 0.14, wave: .bubble, vibRate: 20, vibDepth: 0.06, pan: -0.1)
    }

    /// Cozy sleepy descending yawn when Bubble curls up in bed.
    func yawn() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.48, f0: 660, f1: 330, amp: 0.18, wave: .voice, vibRate: 6, vibDepth: 0.02, pan: 0)
        core.addVoice(delay: 0.12, dur: 0.36, f0: 420, f1: 280, amp: 0.06, wave: .noise, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Bright rising stretch chirp when Bubble wakes up.
    func wake() {
        startIfNeeded()
        let notes: [Float] = [440, 587.33, 880]
        for (i, f) in notes.enumerated() {
            let t = Float(i) * 0.09
            core.addVoice(delay: t, dur: 0.15, f0: f * 0.9, f1: f * 1.08, amp: 0.20, wave: .voice, vibRate: 12, vibDepth: 0.02, pan: 0)
        }
        core.addVoice(delay: 0.24, dur: 0.42, f0: 1174.66, f1: 1174.66, amp: 0.13, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Elastic bouncy "boing!" hop.
    func hop() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.16, f0: 320, f1: 660, amp: 0.20, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Excited "pyu-pyu!" double-chirp.
    func happyChirp() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.11, f0: 660, f1: 988, amp: 0.22, wave: .voice, vibRate: 14, vibDepth: 0.02, pan: -0.1)
        core.addVoice(delay: 0.12, dur: 0.14, f0: 784, f1: 1175, amp: 0.24, wave: .voice, vibRate: 16, vibDepth: 0.025, pan: 0.1)
    }

    /// Bubble sings a sickeningly cute 8-note pentatonic creature song with music-box sparkles!
    func singSong() {
        startIfNeeded()
        let melodies: [[Float]] = [
            // Twinkle Meadow
            [523.25, 659.25, 783.99, 1046.5, 880.0, 783.99, 659.25, 1046.5],
            // Jelly Lullaby
            [659.25, 783.99, 880.0, 783.99, 1046.5, 1174.66, 1046.5, 1318.51],
            // Sunny Hop
            [587.33, 739.99, 880.0, 1174.66, 987.77, 880.0, 739.99, 1174.66],
        ]
        let mel = melodies[songIndex % melodies.count]
        songIndex += 1
        for (i, f) in mel.enumerated() {
            let t = Float(i) * 0.34
            let isLast = i == mel.count - 1
            let dur: Float = isLast ? 0.52 : 0.27
            let pan: Float = (i % 2 == 0) ? -0.18 : 0.18
            core.addVoice(delay: t, dur: dur, f0: f * 0.93, f1: f * (isLast ? 1.03 : 1.01), amp: 0.23, wave: .voice, vibRate: 10, vibDepth: 0.022, pan: pan)
            // twinkling celesta harmony an octave up
            core.addVoice(delay: t + 0.03, dur: dur + 0.25, f0: f * 2.0, f1: f * 2.0, amp: 0.09, wave: .chime, vibRate: 0, vibDepth: 0, pan: -pan)
        }
    }

    /// Cute digging scratch-scratch-scratch!
    func dig() {
        startIfNeeded()
        for i in 0..<4 {
            let t = Float(i) * 0.13
            core.addVoice(delay: t, dur: 0.08, f0: 280 + Float(i) * 35, f1: 180, amp: 0.16, wave: .noise, vibRate: 0, vibDepth: 0, pan: (i % 2 == 0 ? -0.15 : 0.15))
            core.addVoice(delay: t + 0.02, dur: 0.07, f0: 460 + Float(i) * 55, f1: 620 + Float(i) * 60, amp: 0.12, wave: .voice, vibRate: 14, vibDepth: 0.02, pan: 0)
        }
    }

    // MARK: - World & Mini-Game Foley

    /// Bubbly water "bloop-plop!" splash.
    func splash() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.13, f0: 260, f1: 920, amp: 0.22, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
        core.addVoice(delay: 0.04, dur: 0.16, f0: 850, f1: 420, amp: 0.10, wave: .noise, vibRate: 0, vibDepth: 0, pan: 0.1)
        core.addVoice(delay: 0.09, dur: 0.10, f0: 420, f1: 1120, amp: 0.12, wave: .bubble, vibRate: 0, vibDepth: 0, pan: -0.12)
    }

    /// Elastic ball kick climbing gently with Fetch rally count.
    func ballKick(rally: Int) {
        startIfNeeded()
        let scale: [Float] = [330, 370, 415, 494, 554, 659, 740, 830]
        let f = scale[min(max(rally - 1, 0), scale.count - 1)]
        core.addVoice(delay: 0, dur: 0.14, f0: f * 0.72, f1: f * 1.45, amp: 0.24, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
        core.addVoice(delay: 0.03, dur: 0.18, f0: f * 2.0, f1: f * 2.0, amp: 0.11, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0.1)
    }

    func ballThrow() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.11, f0: 290, f1: 520, amp: 0.16, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Berry Rush / Butterfly catch: pentatonic combo chime ladder + golden fairy arpeggio!
    func catchTarget(combo: Int, isGold: Bool) {
        startIfNeeded()
        let ladder: [Float] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.51, 1567.98, 1760.0]
        let f = ladder[min(max(combo - 1, 0), ladder.count - 1)]
        core.addVoice(delay: 0, dur: 0.26, f0: f, f1: f, amp: 0.22, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0)
        core.addVoice(delay: 0.01, dur: 0.11, f0: f * 0.75, f1: f * 1.1, amp: 0.16, wave: .voice, vibRate: 14, vibDepth: 0.02, pan: -0.08)
        if isGold {
            let arp: [Float] = [1046.5, 1318.51, 1567.98, 2093.0]
            for (i, af) in arp.enumerated() {
                core.addVoice(delay: 0.05 + Float(i) * 0.055, dur: 0.36, f0: af, f1: af, amp: 0.15, wave: .chime, vibRate: 0, vibDepth: 0, pan: Float(i - 1) * 0.15)
            }
        }
    }

    func berryMiss() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.12, f0: 320, f1: 220, amp: 0.12, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
    }

    func fishNibble() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.09, f0: 420, f1: 680, amp: 0.16, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
    }

    func fishBite() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.12, f0: 320, f1: 980, amp: 0.25, wave: .bubble, vibRate: 0, vibDepth: 0, pan: 0)
        core.addVoice(delay: 0.04, dur: 0.28, f0: 1318.51, f1: 1318.51, amp: 0.22, wave: .chime, vibRate: 0, vibDepth: 0, pan: -0.1)
        core.addVoice(delay: 0.11, dur: 0.32, f0: 1567.98, f1: 1567.98, amp: 0.22, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0.1)
    }

    func fishCatch(rare: Bool) {
        startIfNeeded()
        let notes: [Float] = rare ? [659.25, 783.99, 1046.5, 1318.51, 1567.98, 2093.0] : [523.25, 659.25, 783.99, 1046.5]
        for (i, f) in notes.enumerated() {
            core.addVoice(delay: 0.06 + Float(i) * 0.065, dur: 0.38, f0: f, f1: f, amp: 0.18, wave: .chime, vibRate: 0, vibDepth: 0, pan: Float(i % 2 == 0 ? -0.2 : 0.2))
        }
        happyChirp()
    }

    func fishMiss() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.18, f0: 440, f1: 280, amp: 0.16, wave: .voice, vibRate: 8, vibDepth: 0.02, pan: 0)
    }

    /// Magical cozy discovery / buried treasure fanfare!
    func discoveryFanfare(rare: Bool) {
        startIfNeeded()
        let notes: [Float] = rare ? [523.25, 659.25, 783.99, 987.77, 1174.66, 1567.98] : [523.25, 659.25, 783.99, 1046.5]
        for (i, f) in notes.enumerated() {
            let t = Float(i) * 0.075
            core.addVoice(delay: t, dur: 0.45, f0: f, f1: f, amp: 0.18, wave: .chime, vibRate: 0, vibDepth: 0, pan: (Float(i) - 2.0) * 0.12)
        }
        core.addVoice(delay: 0.12, dur: 0.18, f0: 784, f1: 1175, amp: 0.20, wave: .voice, vibRate: 14, vibDepth: 0.025, pan: 0)
    }

    /// Joyful celebration arpeggio + Bubble giggle for level up, building a landmark, or finishing a game!
    func celebrate() {
        startIfNeeded()
        let notes: [Float] = [523.25, 659.25, 783.99, 1046.5, 1318.51, 1567.98]
        for (i, f) in notes.enumerated() {
            let t = Float(i) * 0.07
            core.addVoice(delay: t, dur: 0.55, f0: f, f1: f, amp: 0.18, wave: .chime, vibRate: 0, vibDepth: 0, pan: (Float(i) - 2.5) * 0.14)
        }
        giggle(proximity: 0.95)
    }

    /// Soft wooden kalimba UI tap.
    func uiTap() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.09, f0: 783.99, f1: 880, amp: 0.12, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0)
    }

    /// Sparkly star/coin clink when claiming a goal or buying a hat.
    func coinClink() {
        startIfNeeded()
        core.addVoice(delay: 0, dur: 0.18, f0: 1318.51, f1: 1318.51, amp: 0.16, wave: .chime, vibRate: 0, vibDepth: 0, pan: -0.1)
        core.addVoice(delay: 0.07, dur: 0.28, f0: 1760.0, f1: 1760.0, amp: 0.18, wave: .chime, vibRate: 0, vibDepth: 0, pan: 0.1)
    }
}

// MARK: - Lock-protected real-time audio synthesizer core

private enum WaveKind {
    case voice   // warm formant-shaped pet vocal (sine + soft 2nd/3rd harmonics + vibrato)
    case chime   // twinkling celesta / music-box bell
    case bubble  // pure squishy water/jelly pitch-sweep pop
    case noise   // soft low-pass filtered breath/rustle/crackle
}

private struct SynthVoice {
    var active: Bool = false
    var delay: Float = 0
    var elapsed: Float = 0
    var dur: Float = 0.1
    var f0: Float = 440
    var f1: Float = 440
    var amp: Float = 0.2
    var wave: WaveKind = .voice
    var vibRate: Float = 0
    var vibDepth: Float = 0
    var pan: Float = 0
    var phase: Float = 0
    var lp: Float = 0
}

private final class SynthCore: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var sampleRate: Float = 44_100
    private var muted: Bool = false
    private var voices: [SynthVoice] = Array(repeating: SynthVoice(), count: 44)
    private var nextSlot = 0

    // Ambient soundscape state (audio-thread only after lock copy)
    private var hour: Float = 13.0
    private var sleeping: Bool = false
    private var hasCampfire: Bool = false
    private var hasChimes: Bool = false
    private var ambientTimer: Float = 2.5
    private var crackleTimer: Float = 0.4
    private var rngState: UInt32 = 0xC0FFEE42
    private var masterLP_L: Float = 0
    private var masterLP_R: Float = 0

    func setSampleRate(_ sr: Float) {
        os_unfair_lock_lock(&lock)
        sampleRate = max(8_000, sr)
        os_unfair_lock_unlock(&lock)
    }

    func setMuted(_ m: Bool) {
        os_unfair_lock_lock(&lock)
        muted = m
        os_unfair_lock_unlock(&lock)
    }

    func setEnvironment(hour: Float, sleeping: Bool, hasCampfire: Bool, hasChimes: Bool) {
        os_unfair_lock_lock(&lock)
        self.hour = hour
        self.sleeping = sleeping
        self.hasCampfire = hasCampfire
        self.hasChimes = hasChimes
        os_unfair_lock_unlock(&lock)
    }

    func addVoice(delay: Float, dur: Float, f0: Float, f1: Float, amp: Float, wave: WaveKind, vibRate: Float, vibDepth: Float, pan: Float) {
        os_unfair_lock_lock(&lock)
        if !muted {
            pushVoiceLocked(delay: delay, dur: dur, f0: f0, f1: f1, amp: amp, wave: wave, vibRate: vibRate, vibDepth: vibDepth, pan: pan)
        }
        os_unfair_lock_unlock(&lock)
    }

    private func pushVoiceLocked(delay: Float, dur: Float, f0: Float, f1: Float, amp: Float, wave: WaveKind, vibRate: Float, vibDepth: Float, pan: Float) {
        var idx = -1
        for i in 0..<voices.count where !voices[i].active {
            idx = i
            break
        }
        if idx < 0 {
            idx = nextSlot % voices.count
            nextSlot += 1
        }
        voices[idx] = SynthVoice(
            active: true, delay: delay, elapsed: 0, dur: max(0.02, dur),
            f0: f0, f1: f1, amp: amp, wave: wave,
            vibRate: vibRate, vibDepth: vibDepth, pan: max(-0.8, min(0.8, pan)),
            phase: 0, lp: 0
        )
    }

    @inline(__always)
    private func nextNoise() -> Float {
        rngState = rngState &* 1_664_525 &+ 1_013_904_223
        let u = Float((rngState >> 8) & 0x00FF_FFFF) / Float(0x0100_0000)
        return u * 2.0 - 1.0
    }

    func render(frameCount: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        os_unfair_lock_lock(&lock)
        let isMuted = muted
        let sr = sampleRate
        let dt = 1.0 / sr
        let blockDur = Float(frameCount) * dt

        if isMuted {
            os_unfair_lock_unlock(&lock)
            for buf in buffers {
                if let ptr = buf.mData {
                    memset(ptr, 0, Int(buf.mDataByteSize))
                }
            }
            return
        }

        // Gentle generative cozy ambient cues (tiny bird/chime notes by day, dreamy music-box lullaby by night)
        ambientTimer -= blockDur
        if ambientTimer <= 0 {
            let isNight = hour < 6.2 || hour > 19.8
            ambientTimer = (sleeping || hasChimes ? 2.6 : 5.2) + abs(nextNoise()) * 4.5
            let scale: [Float] = isNight || sleeping
                ? [523.25, 659.25, 783.99, 987.77, 1046.5, 1318.51]
                : [783.99, 880.0, 1046.5, 1174.66, 1318.51, 1567.98]
            let idx = Int(abs(nextNoise()) * Float(scale.count)) % scale.count
            let f = scale[idx]
            let pan = nextNoise() * 0.55
            if sleeping || isNight || hasChimes {
                // ultra-soft cozy music-box / wind-chime note
                pushVoiceLocked(delay: 0, dur: 1.15, f0: f, f1: f, amp: hasChimes ? 0.055 : 0.035, wave: .chime, vibRate: 0, vibDepth: 0, pan: pan)
                if hasChimes && nextNoise() > 0.1 {
                    let f2 = scale[(idx + 2) % scale.count]
                    pushVoiceLocked(delay: 0.22, dur: 1.0, f0: f2, f1: f2, amp: 0.042, wave: .chime, vibRate: 0, vibDepth: 0, pan: -pan * 0.7)
                }
            } else if nextNoise() > 0.15 {
                // tiny cheerful distant meadow songbird double-chirp
                pushVoiceLocked(delay: 0, dur: 0.09, f0: f * 1.4, f1: f * 1.85, amp: 0.028, wave: .voice, vibRate: 12, vibDepth: 0.02, pan: pan)
                pushVoiceLocked(delay: 0.11, dur: 0.11, f0: f * 1.6, f1: f * 2.0, amp: 0.026, wave: .voice, vibRate: 12, vibDepth: 0.02, pan: pan)
            }
        }
        // Subtle cozy campfire crackle pop if the campfire is built
        if hasCampfire {
            crackleTimer -= blockDur
            if crackleTimer <= 0 {
                crackleTimer = 0.25 + abs(nextNoise()) * 0.9
                pushVoiceLocked(delay: 0, dur: 0.028, f0: 900, f1: 400, amp: 0.032, wave: .noise, vibRate: 0, vibDepth: 0, pan: nextNoise() * 0.35)
            }
        }

        let twoPi: Float = 6.28318530718
        let chanCount = buffers.count
        guard chanCount > 0 else {
            os_unfair_lock_unlock(&lock)
            return
        }
        let outL = buffers[0].mData?.assumingMemoryBound(to: Float.self)
        let outR = chanCount > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil

        for frame in 0..<frameCount {
            var sumL: Float = 0
            var sumR: Float = 0

            for i in 0..<voices.count {
                if !voices[i].active { continue }
                if voices[i].delay > 0 {
                    voices[i].delay -= dt
                    continue
                }
                let t = voices[i].elapsed
                let dur = voices[i].dur
                if t >= dur {
                    voices[i].active = false
                    continue
                }
                let u = t / dur
                voices[i].elapsed = t + dt

                // Smooth exponential pitch glide + gentle vibrato
                let ratio = voices[i].f1 / max(20, voices[i].f0)
                var freq = voices[i].f0 * powf(ratio, u)
                if voices[i].vibRate > 0 && voices[i].vibDepth > 0 {
                    freq *= 1.0 + sinf(twoPi * voices[i].vibRate * t) * voices[i].vibDepth
                }

                // Envelope & timbre per wave kind
                let sample: Float
                let env: Float
                switch voices[i].wave {
                case .voice:
                    let atk = min(1.0, u / 0.14)
                    let rel = powf(max(0, 1.0 - u), 1.45)
                    env = atk * rel
                    voices[i].phase += twoPi * freq * dt
                    if voices[i].phase > twoPi { voices[i].phase -= twoPi }
                    let p = voices[i].phase
                    // Warm velvety cute creature voice: pure fundamental + soft 2nd + tiny nasal 3rd
                    sample = (sinf(p) + 0.28 * sinf(p * 2.0) + 0.09 * sinf(p * 3.0)) * 0.74
                case .chime:
                    let atk = min(1.0, t / 0.008)
                    let rel = expf(-u * 4.8) * (1.0 - u)
                    env = atk * rel
                    voices[i].phase += twoPi * freq * dt
                    if voices[i].phase > twoPi { voices[i].phase -= twoPi }
                    let p = voices[i].phase
                    // Sparkling celesta/music-box bell
                    sample = (sinf(p) + 0.20 * sinf(p * 2.0) * (1.0 - u) + 0.06 * sinf(p * 4.0) * expf(-u * 8.0)) * 0.8
                case .bubble:
                    let atk = min(1.0, u / 0.08)
                    let rel = sinf((1.0 - u) * 1.5707963)
                    env = atk * rel
                    voices[i].phase += twoPi * freq * dt
                    if voices[i].phase > twoPi { voices[i].phase -= twoPi }
                    sample = sinf(voices[i].phase)
                case .noise:
                    let atk = min(1.0, u / 0.15)
                    let rel = max(0, 1.0 - u)
                    env = atk * rel
                    let n = nextNoise()
                    let cutoff = min(0.45, max(0.03, freq / (sr * 0.35)))
                    voices[i].lp += (n - voices[i].lp) * cutoff
                    sample = voices[i].lp
                }

                let val = sample * env * voices[i].amp
                let pan = voices[i].pan
                sumL += val * (0.72 - pan * 0.28)
                sumR += val * (0.72 + pan * 0.28)
            }

            // Gentle warm low-pass + soft marshmallow limiter so audio is never harsh
            masterLP_L += (sumL - masterLP_L) * 0.42
            masterLP_R += (sumR - masterLP_R) * 0.42
            let finalL = tanhf(masterLP_L * 1.35)
            let finalR = tanhf(masterLP_R * 1.35)

            outL?[frame] = finalL
            if let outR {
                outR[frame] = finalR
            }
        }
        os_unfair_lock_unlock(&lock)
    }
}
