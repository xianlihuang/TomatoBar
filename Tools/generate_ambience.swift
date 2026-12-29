#!/usr/bin/env swift
// Generates the bundled loopable focus-ambience sounds (rain, waves, wind).
// Usage: swift Tools/generate_ambience.swift <assets-dir>
// Deterministic output, 16-bit mono 44.1 kHz WAV, 16 s seamless loop.
import Foundation

let sampleRate = 44100.0
let duration = 16.0
let fadeSeconds = 1.0
let outDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "TomatoBar/Assets.xcassets"

// MARK: - RNG

struct RNG {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func uniform() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }
    mutating func range(_ a: Double, _ b: Double) -> Double {
        a + (b - a) * uniform()
    }
    mutating func gaussian() -> Double {
        let u1 = max(uniform(), 1e-12)
        let u2 = uniform()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}

// MARK: - Filters

struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var z1 = 0.0, z2 = 0.0

    static func lowPass(_ freq: Double, _ q: Double = 0.7071) -> Biquad {
        let w = 2 * Double.pi * freq / sampleRate
        let alpha = sin(w) / (2 * q)
        let c = cos(w)
        let a0 = 1 + alpha
        return Biquad(
            b0: (1 - c) / 2 / a0, b1: (1 - c) / a0, b2: (1 - c) / 2 / a0,
            a1: -2 * c / a0, a2: (1 - alpha) / a0
        )
    }

    static func highPass(_ freq: Double, _ q: Double = 0.7071) -> Biquad {
        let w = 2 * Double.pi * freq / sampleRate
        let alpha = sin(w) / (2 * q)
        let c = cos(w)
        let a0 = 1 + alpha
        return Biquad(
            b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0,
            a1: -2 * c / a0, a2: (1 - alpha) / a0
        )
    }

    static func bandPass(_ freq: Double, _ q: Double) -> Biquad {
        let w = 2 * Double.pi * freq / sampleRate
        let alpha = sin(w) / (2 * q)
        let c = cos(w)
        let a0 = 1 + alpha
        return Biquad(
            b0: alpha / a0, b1: 0, b2: -alpha / a0,
            a1: -2 * c / a0, a2: (1 - alpha) / a0
        )
    }

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    mutating func reset() {
        z1 = 0
        z2 = 0
    }
}

// MARK: - Helpers

let totalSamples = Int(duration * sampleRate)
let fadeSamples = Int(fadeSeconds * sampleRate)
let generatedSamples = totalSamples + fadeSamples

func smoothstep(_ x: Double) -> Double {
    let c = min(max(x, 0), 1)
    return c * c * (3 - 2 * c)
}

/// Equal-power crossfade of a one-second tail into the head so the loop is seamless.
func loopify(_ input: [Double]) -> [Double] {
    var out = Array(input[0 ..< totalSamples])
    for i in 0 ..< fadeSamples {
        let t = Double(i) / Double(fadeSamples)
        let a = sin(t * .pi / 2)
        let b = cos(t * .pi / 2)
        out[i] = input[i] * a + input[totalSamples + i] * b
    }
    return out
}

func normalize(_ samples: inout [Double], rms targetRMS: Double, peakLimit: Double = 0.9) {
    var sumSq = 0.0
    var peak = 0.0
    for v in samples {
        sumSq += v * v
        peak = max(peak, abs(v))
    }
    let rms = sqrt(sumSq / Double(samples.count))
    guard rms > 0 else { return }
    var gain = targetRMS / rms
    if peak * gain > peakLimit {
        gain = peakLimit / peak
    }
    for i in samples.indices {
        samples[i] *= gain
    }
    // Remove DC offset.
    let mean = samples.reduce(0, +) / Double(samples.count)
    for i in samples.indices {
        samples[i] -= mean
    }
}

func whiteNoise(_ count: Int, _ rng: inout RNG) -> [Double] {
    var out = [Double](repeating: 0, count: count)
    for i in 0 ..< count {
        out[i] = rng.gaussian()
    }
    return out
}

func writeWAV(_ samples: [Double], to url: URL) throws {
    var data = Data()
    let byteCount = samples.count * 2
    func appendLE32(_ v: UInt32) {
        var x = v.littleEndian
        withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
    }
    func appendLE16(_ v: UInt16) {
        var x = v.littleEndian
        withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
    }
    data.append("RIFF".data(using: .ascii)!)
    appendLE32(UInt32(36 + byteCount))
    data.append("WAVE".data(using: .ascii)!)
    data.append("fmt ".data(using: .ascii)!)
    appendLE32(16)
    appendLE16(1) // PCM
    appendLE16(1) // mono
    appendLE32(UInt32(sampleRate))
    appendLE32(UInt32(sampleRate) * 2)
    appendLE16(2)
    appendLE16(16)
    data.append("data".data(using: .ascii)!)
    appendLE32(UInt32(byteCount))

    // Dither + 16-bit PCM.
    var rng = RNG(state: 0x52A1D0)
    var pcm = [Int16](repeating: 0, count: samples.count)
    for i in samples.indices {
        let dither = (rng.uniform() - rng.uniform()) / 32768.0
        let v = min(max(samples[i] + dither, -1), 1)
        pcm[i] = Int16((v * 32767).rounded())
    }
    pcm.withUnsafeBytes { data.append(contentsOf: $0) }
    try data.write(to: url)
}

func ensureDataset(_ name: String) throws -> URL {
    let dir = URL(fileURLWithPath: outDir).appendingPathComponent("\(name).dataset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let contents = """
    {
      "data" : [
        {
          "filename" : "\(name).wav",
          "idiom" : "universal",
          "universal-type-identifier" : "com.microsoft.waveform-audio"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }

    """
    try contents.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    return dir.appendingPathComponent("\(name).wav")
}

// MARK: - Rain

func makeRain() -> [Double] {
    var rng = RNG(state: 0x7A1F)
    let n = generatedSamples

    // Dense fine drizzle bed.
    var hp = Biquad.highPass(850, 0.7)
    var lp = Biquad.lowPass(7200, 0.7)
    var wash = [Double](repeating: 0, count: n)
    for i in 0 ..< n {
        let w = hp.process(rng.gaussian())
        wash[i] = lp.process(w)
    }

    // Slow intensity drift (periodic so the loop stays smooth).
    for i in 0 ..< n {
        let t = Double(i) / sampleRate
        let drift = 1.0
            + 0.07 * sin(2 * .pi * 2 * t / duration + 0.6)
            + 0.05 * sin(2 * .pi * 5 * t / duration + 2.2)
        wash[i] *= drift
    }

    // Individual drops: short resonant bursts for the "patter" texture.
    var drops = [Double](repeating: 0, count: n)
    let dropCount = Int(duration * 85)
    for _ in 0 ..< dropCount {
        let start = Int(rng.range(0, Double(n - 1)))
        let freq = rng.range(1400, 6200)
        let tau = rng.range(0.0025, 0.011)
        let amp = rng.range(0.15, 0.75) * exp(rng.uniform() * -1.2)
        let len = min(Int(tau * 6 * sampleRate), 900)
        let noiseMix = rng.range(0.08, 0.35)
        let phase = rng.range(0, 2 * .pi)
        let dPhase = 2 * .pi * freq / sampleRate
        for j in 0 ..< len {
            let idx = start + j
            if idx >= n { break }
            let t = Double(j) / sampleRate
            let env = exp(-t / tau) * (1 - exp(-t / 0.0006))
            let tone = sin(phase + dPhase * Double(j))
            let grain = (rng.uniform() * 2 - 1) * noiseMix
            drops[idx] += amp * env * (tone * (1 - noiseMix) + grain)
        }
    }

    // Occasional deeper plinks on leaves / sills.
    for _ in 0 ..< Int(duration * 5) {
        let start = Int(rng.range(0, Double(n - 1)))
        let freq = rng.range(420, 1100)
        let tau = rng.range(0.012, 0.035)
        let amp = rng.range(0.25, 0.6)
        let len = min(Int(tau * 5 * sampleRate), 3000)
        for j in 0 ..< len {
            let idx = start + j
            if idx >= n { break }
            let t = Double(j) / sampleRate
            let env = exp(-t / tau) * (1 - exp(-t / 0.0015))
            drops[idx] += amp * env * sin(2 * .pi * freq * t)
        }
    }

    var out = [Double](repeating: 0, count: n)
    for i in 0 ..< n {
        out[i] = wash[i] * 0.72 + drops[i] * 0.56
    }
    var looped = loopify(out)
    normalize(&looped, rms: 0.105, peakLimit: 0.88)
    return looped
}

// MARK: - Waves

func makeWaves() -> [Double] {
    var rng = RNG(state: 0x0CEA)
    let n = generatedSamples
    let cycle = 8.0

    func waveEnvelope(_ t: Double, shift: Double) -> Double {
        var p = (t / cycle + shift).truncatingRemainder(dividingBy: 1)
        if p < 0 { p += 1 }
        if p < 0.40 {
            return smoothstep(p / 0.40)
        } else if p < 0.88 {
            return 1 - smoothstep((p - 0.40) / 0.48)
        } else {
            return 0
        }
    }

    // Deep rumble.
    var deepLP1 = Biquad.lowPass(180, 0.7)
    var deepLP2 = Biquad.lowPass(180, 0.7)
    // Mid wash.
    var midLP = Biquad.lowPass(1400, 0.55)
    var midHP = Biquad.highPass(260, 0.6)
    // Foam hiss.
    var foamHP = Biquad.highPass(1800, 0.65)
    var foamLP = Biquad.lowPass(6500, 0.7)

    var out = [Double](repeating: 0, count: n)
    for i in 0 ..< n {
        let t = Double(i) / sampleRate
        let cycleIndex = Int(t / cycle)
        let cycleGain = cycleIndex % 2 == 0 ? 0.90 : 1.0

        let swell = waveEnvelope(t, shift: 0) * cycleGain
        let swellBody = pow(swell, 1.45)
        let foamEnv = pow(waveEnvelope(t, shift: -0.035), 2.1) * cycleGain

        let white = rng.gaussian()
        let deep = deepLP2.process(deepLP1.process(white)) * (0.18 + 0.82 * swellBody)
        let mid = midHP.process(midLP.process(white)) * (0.06 + 0.94 * swellBody)
        let foam = foamLP.process(foamHP.process(rng.gaussian())) * (0.015 + 0.985 * foamEnv)

        out[i] = deep * 1.80 + mid * 0.78 + foam * 0.34
    }

    var looped = loopify(out)
    normalize(&looped, rms: 0.12, peakLimit: 0.88)
    return looped
}

// MARK: - Wind

func makeWind() -> [Double] {
    var rng = RNG(state: 0xBEEF)
    let n = generatedSamples

    var body1 = Biquad.lowPass(240, 0.7)
    var body2 = Biquad.lowPass(240, 0.7)
    var mid = Biquad.bandPass(560, 0.85)
    var whistle = Biquad.bandPass(980, 2.4)
    var air = Biquad.bandPass(2600, 0.55)
    var airLP = Biquad.lowPass(5200, 0.7)

    var out = [Double](repeating: 0, count: n)
    var lowPass = 0.0
    for i in 0 ..< n {
        let t = Double(i) / sampleRate
        let gust = 0.50
            + 0.22 * sin(2 * .pi * 2 * t / duration + 0.4)
            + 0.16 * sin(2 * .pi * 3 * t / duration + 2.1)
            + 0.10 * sin(2 * .pi * 5 * t / duration + 4.0)
        let swell = min(max(gust, 0.14), 1.0)
        let whistlePhase = 0.50
            + 0.30 * sin(2 * .pi * 2 * t / duration + 1.6)
            + 0.22 * sin(2 * .pi * 4 * t / duration + 0.2)

        let white = rng.gaussian()
        let body = body2.process(body1.process(white)) * pow(swell, 1.15)
        let mids = mid.process(white) * (0.12 + pow(swell, 1.5))
        let wh = whistle.process(white) * pow(max(swell, 0), 2.0) * min(max(whistlePhase, 0), 1)
        let airy = airLP.process(air.process(white)) * pow(swell, 2.2)

        // Slow low-passed noise adds natural movement to the body.
        lowPass += 0.002 * (rng.gaussian() - lowPass)
        out[i] = body * 2.1 + mids * 0.9 + wh * 1.1 + airy * 0.5 + lowPass * 0.35
    }

    var looped = loopify(out)
    normalize(&looped, rms: 0.11, peakLimit: 0.88)
    return looped
}

// MARK: - Render

enum RenderError: Error { case missing(String) }

do {
    for (name, render) in [("rain", makeRain), ("waves", makeWaves), ("wind", makeWind)] {
        let url = try ensureDataset(name)
        let samples = render()
        try writeWAV(samples, to: url)
        let rms = sqrt(samples.map { $0 * $0 }.reduce(0, +) / Double(samples.count))
        let peak = samples.map { abs($0) }.max() ?? 0
        print(String(format: "%@: %d samples, %.2fs, rms %.3f, peak %.3f -> %@",
                     name, samples.count, Double(samples.count) / sampleRate, rms, peak, url.path))
    }
} catch {
    fputs("error: \(error)\n", stderr)
    exit(1)
}
