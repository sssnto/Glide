import Foundation

struct SubtitleCue: Equatable, Sendable {
    var start: Double
    var end: Double
    var text: String
    static func parse(_ input: String, assText: Bool = false) -> [SubtitleCue] {
        let blocks = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n\n")
        return blocks.compactMap { block in
            let lines = block.components(separatedBy: "\n")
            guard let index = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let pair = lines[index].components(separatedBy: "-->")
            guard pair.count == 2, let start = time(pair[0]), let end = time(pair[1]), end > start else { return nil }
            let body = lines.dropFirst(index + 1).joined(separator: "\n").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let text = ASSPlainText.render(body, enabled: assText).trimmingCharacters(in: .newlines)
            return text.isEmpty ? nil : SubtitleCue(start: start, end: end, text: text)
        }.sorted { $0.start < $1.start }
    }
    private static func time(_ input: String) -> Double? {
        guard let stamp = input.trimmingCharacters(in: .whitespaces).split(separator: " ").first else { return nil }
        let parts = stamp.replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
    static func visible(_ cues: [SubtitleCue], time: Double, delay: Double) -> String? {
        let position = time - delay
        // Binary search the last started cue; subtitles can overlap, retain nearby active lines.
        var low = 0, high = cues.count
        while low < high { let mid = (low + high) / 2; if cues[mid].start <= position { low = mid + 1 } else { high = mid } }
        guard low > 0 else { return nil }
        let active = cues[max(0, low - 8)..<low].filter { $0.end > position }.map(\.text).joined(separator: "\n")
        return active.isEmpty ? nil : active
    }
}


/// Plain-text fallback for ASS override codes retained by some SRT conversions.
/// This does not replace an ASS renderer: native/VLC and server-burned styles
/// remain with their renderer; only the app's text-delivery path uses this.
enum ASSPlainText {
    private static let overrides = try! NSRegularExpression(pattern: #"\{\\[^{}]*\}"#)
    private static let blocks = try! NSRegularExpression(pattern: #"\{[^{}]*\}"#)
    static func hasOverrides(_ text: String) -> Bool {
        overrides.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    static func render(_ text: String, enabled: Bool = false) -> String {
        let range = NSRange(text.startIndex..., in: text)
        let matches = (enabled ? blocks : overrides).matches(in: text, range: range)
        guard enabled || !matches.isEmpty else { return text }
        var output = "", cursor = text.startIndex, drawing = false, softBreak = false
        func append(_ value: Substring) {
            guard !drawing else { return }
            var index = value.startIndex
            while index < value.endIndex {
                let char = value[index], next = value.index(after: index)
                if char == "\\", next < value.endIndex {
                    switch value[next] {
                    case "N": output.append("\n")
                    case "n": output.append(softBreak ? "\n" : " ")
                    case "h": output.append("\u{00a0}")
                    default: output.append(char); index = next; continue
                    }
                    index = value.index(after: next)
                } else { output.append(char); index = next }
            }
        }
        for match in matches {
            guard let blockRange = Range(match.range, in: text) else { continue }
            append(text[cursor..<blockRange.lowerBound])
            // Only top-level state tags affect the fallback. Tags inside a
            // transform or vector clip are parameters, not drawing switches.
            let block = text[blockRange].dropFirst().dropLast()
            var index = block.startIndex, depth = 0
            while index < block.endIndex {
                let char = block[index]
                if char == "(" { depth += 1 }
                if char == ")" { depth = max(0, depth - 1) }
                if char == "\\", depth == 0 {
                    let name = block.index(after: index)
                    if name < block.endIndex {
                        let tag = block[name], start = block.index(after: name)
                        if tag == "r" { drawing = false; softBreak = false }
                        if tag == "p" || tag == "q" {
                            var end = start
                            while end < block.endIndex, block[end].isASCII, block[end].isNumber { end = block.index(after: end) }
                            if start != end {
                                let number = block[start..<end]
                                if tag == "p" { drawing = number.contains { $0 != "0" } }
                                else { softBreak = number == "2" }
                            }
                        }
                    }
                }
                index = block.index(after: index)
            }
            cursor = blockRange.upperBound
        }
        append(text[cursor...])
        return output
    }
}

enum SubtitleScriptMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case original
    case simplified
    case traditional

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: "保持原样"
        case .simplified: "转为简体中文"
        case .traditional: "转为繁体中文"
        }
    }

    var shortTitle: String {
        switch self {
        case .original: "原字"
        case .simplified: "转简"
        case .traditional: "转繁"
        }
    }
}

enum SubtitleScriptConverter {
    private static let toSimplified = StringTransform("Traditional-Simplified")
    private static let toTraditional = StringTransform("Simplified-Traditional")

    private static func transformPlain(_ text: String, mode: SubtitleScriptMode) -> String {
        guard mode != .original, !text.isEmpty else { return text }
        let transform = mode == .simplified ? toSimplified : toTraditional
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    /// Transforms visible text while preserving ASS `{...}` override blocks and `\N`, `\n`, `\h` escapes.
    static func convertText(_ text: String, mode: SubtitleScriptMode) -> String {
        guard mode != .original, !text.isEmpty else { return text }
        var output = ""
        output.reserveCapacity(text.utf8.count)
        var plain = ""
        var index = text.startIndex

        func flushPlain() {
            guard !plain.isEmpty else { return }
            output.append(transformPlain(plain, mode: mode))
            plain.removeAll(keepingCapacity: true)
        }

        while index < text.endIndex {
            let char = text[index]
            if char == "{" {
                let afterOpen = text.index(after: index)
                if let close = text[afterOpen...].firstIndex(of: "}") {
                    flushPlain()
                    let end = text.index(after: close)
                    output.append(contentsOf: text[index..<end])
                    index = end
                    continue
                }
            }
            if char == "\\" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] == "N" || text[next] == "n" || text[next] == "h" {
                    flushPlain()
                    let end = text.index(after: next)
                    output.append(contentsOf: text[index..<end])
                    index = end
                    continue
                }
            }
            plain.append(char)
            index = text.index(after: index)
        }
        flushPlain()
        return output
    }

    static func convertCues(_ cues: [SubtitleCue], mode: SubtitleScriptMode) -> [SubtitleCue] {
        guard mode != .original else { return cues }
        return cues.map { SubtitleCue(start: $0.start, end: $0.end, text: convertText($0.text, mode: mode)) }
    }

    /// Converts ONLY the dialogue Text field (field 10 after 9 commas) of ASS/SSA `Dialogue:` lines,
    /// leaving `[Script Info]`, `[V4+ Styles]`, font names, style names, fields 1..9, `{...}` tags, and `\N` escapes intact.
    static func convertASSDialogue(_ source: String, mode: SubtitleScriptMode) -> String {
        guard mode != .original, !source.isEmpty else { return source }
        let hasCRLF = source.contains("\r\n")
        let separator = hasCRLF ? "\r\n" : "\n"
        let normalized = hasCRLF ? source.replacingOccurrences(of: "\r\n", with: "\n") : source
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        var inEvents = false
        var expectedCommas = 9
        var result: [String] = []
        result.reserveCapacity(lines.count)

        for line in lines {
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if trimmed.hasPrefix("[") {
                inEvents = trimmed.trimmingCharacters(in: .whitespaces).lowercased() == "[events]"
                result.append(String(line))
                continue
            }
            if inEvents, trimmed.count >= 7, trimmed.prefix(7).lowercased() == "format:" {
                let body = trimmed.dropFirst(7)
                let fields = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                if !fields.isEmpty, fields.last == "text" {
                    expectedCommas = max(1, fields.count - 1)
                }
                result.append(String(line))
                continue
            }
            if trimmed.count >= 9, trimmed.prefix(9).lowercased() == "dialogue:" {
                var commas = 0
                var splitIndex: Substring.Index?
                var cursor = trimmed.index(trimmed.startIndex, offsetBy: 9)
                while cursor < trimmed.endIndex {
                    if trimmed[cursor] == "," {
                        commas += 1
                        if commas == expectedCommas {
                            splitIndex = trimmed.index(after: cursor)
                            break
                        }
                    }
                    cursor = trimmed.index(after: cursor)
                }
                if let splitIndex {
                    let prefix = String(line[..<splitIndex])
                    let dialogueText = String(line[splitIndex...])
                    result.append(prefix + convertText(dialogueText, mode: mode))
                } else {
                    result.append(String(line))
                }
            } else {
                result.append(String(line))
            }
        }
        return result.joined(separator: separator)
    }
}

enum OnlineSubtitleQuery {
    private static let extensionPattern = try! NSRegularExpression(
        pattern: #"(?i)\.(mp4|mkv|mov|m4v|avi|ts|m2ts|wmv|flv|webm|strm|iso|mpg|mpeg|rmvb)$"#
    )
    private static let bracketNoisePattern = try! NSRegularExpression(
        pattern: #"\[[^\]]*\]"#
    )
    private static let releaseTagPattern = try! NSRegularExpression(
        pattern: #"(?i)(?:^|[\s._\-\(\[])(2160p|1080p|720p|480p|4k|uhd|hdr10\+?|hdr|dv|dovi|dolby\.?vision|web[-.\s]?dl|webrip|bluray|blu[-.\s]?ray|bdrip|remux|hdtv|x265|x264|h\.?265|h\.?264|hevc|avc|av1|10bit|8bit|aac\d*(?:\.\d)?|ac3|eac3|ddp\d*(?:\.\d)?|dts(?:-?hd)?|truehd|atmos|flac|mp3|proper|repack|internal|extended|unrated|directors?\.?cut)(?=$|[\s._\-\)\]])"#
    )
    private static let episodeCodePattern = try! NSRegularExpression(
        pattern: #"(?i)\bS\d{1,2}E\d{1,3}\b"#
    )

    static func suggestedQuery(title: String, seriesTitle: String? = nil, season: Int? = nil, episode: Int? = nil) -> String {
        let preferred = seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = (preferred?.isEmpty == false ? preferred! : title).trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = extensionPattern.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: "")
        cleaned = bracketNoisePattern.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: " ")
        cleaned = releaseTagPattern.stringByReplacingMatches(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned), withTemplate: " ")
        cleaned = cleaned
            .replacingOccurrences(of: "()", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        var result = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init).joined(separator: " ")
        if result.isEmpty {
            result = title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let season, season >= 0, let episode, episode > 0 {
            let code = String(format: "S%02dE%02d", season, episode)
            if episodeCodePattern.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)) == nil {
                result = result.isEmpty ? code : "\(result) \(code)"
            }
        }
        return result
    }
}
