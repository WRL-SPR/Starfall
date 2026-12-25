import Foundation

/// 24 kHz mono PCM16. Keep a short lead-in locally so onset detection
/// doesn't cut off the first syllable. Never submit a silence-only turn.
struct TurnDetector {
    enum Action { case wait, begin(Data), append, submit, timeout }
    private var lead = Data()
    private var voiced = 0, quiet = 0, samples = 0
    private var endpoint = 43200
    // Partial captions affect timing only. The final local transcript alone
    // becomes a task. Give unfinished Korean clauses time for the next phrase.
    mutating func updateCaption(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if ["열어서", "켜서", "그리고", "다음에", "하고", "해서", "더하기", "빼기", "곱하기", "나누기"].contains(where: words.hasSuffix) {
            endpoint = 76800
        } else if ["해줘", "해 줘", "주세요", "보여줘", "열어줘", "알려줘", "알려 줘"].contains(where: words.hasSuffix) {
            endpoint = 28800
        } else { endpoint = 43200 }
    }
    private var noise = 65.0
    private(set) var speaking = false

    mutating func feed(_ pcm: Data) -> Action {
        let n = pcm.count / 2
        guard n > 0 else { return .wait }
        let power = pcm.withUnsafeBytes { raw -> Double in
            var sum = 0.0
            for i in 0..<n {
                let s = Double(raw.loadUnaligned(fromByteOffset: i*2, as: Int16.self))
                sum += s*s
            }
            return sqrt(sum / Double(n))
        }
        samples += n
        if samples >= 45 * 24000 { return .timeout }
        if !speaking {
            lead.append(pcm)
            if lead.count > 19200 { lead.removeFirst(lead.count - 19200) }
            if power > max(210, noise*3) { voiced += n }
            else { voiced = max(0, voiced - n); noise = 0.93*noise + 0.07*power }
            guard voiced >= 2880 else { return .wait }
            speaking = true
            samples = 0
            return .begin(lead)
        }
        quiet = power < max(150, noise*1.9) ? quiet + n : 0
        return quiet >= endpoint ? .submit : .append
    }
}
