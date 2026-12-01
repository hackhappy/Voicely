import Foundation

/// Cuts a 16 kHz recording into phrases at pauses, so each phrase is decoded
/// on its own. Parakeet decoding a whole recording lost an English sentence
/// between two Russian ones (2026-12-01, the same as on Windows); phrase by
/// phrase it keeps every language.
///
/// No audio is dropped: a cut falls in the middle of a pause, and the phrases
/// cover the recording end to end. Without a pause the recording stays whole.
enum PhraseCutter {
    static let frameLength = 320  // 20 ms
    static let minPauseFrames = 25  // 0.5 s

    static func cut(_ samples: [Float]) -> [Range<Int>] {
        let frames = samples.count / frameLength
        guard frames > 0 else { return [0..<samples.count] }
        var rms = [Float](repeating: 0, count: frames)
        for frame in 0..<frames {
            var sum: Float = 0
            for sample in samples[(frame * frameLength)..<((frame + 1) * frameLength)] { sum += sample * sample }
            rms[frame] = (sum / Float(frameLength)).squareRoot()
        }
        // Quiet is under three times the noise floor (the 10th percentile), within fixed bounds:
        // speech runs at 0.02-0.15, and the engines call anything under 0.005 silence.
        let quiet = min(max(rms.sorted()[frames / 10] * 3, 0.004), 0.02)

        var ranges: [Range<Int>] = []
        var phraseStart = 0
        var pauseStart: Int?
        var heardSpeech = false
        for frame in 0..<frames {
            if rms[frame] < quiet {
                if pauseStart == nil { pauseStart = frame }
                continue
            }
            // A pause counts only between two stretches of speech.
            if let start = pauseStart, heardSpeech, frame - start >= minPauseFrames {
                let cut = (start + frame) / 2 * frameLength
                ranges.append(phraseStart..<cut)
                phraseStart = cut
            }
            pauseStart = nil
            heardSpeech = true
        }
        ranges.append(phraseStart..<samples.count)
        return ranges
    }
}
