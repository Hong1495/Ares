import Foundation

nonisolated enum ProxyFlag {
    enum Segment: Equatable {
        case text(String)
        case flag(String)
    }

    static let flagGap = "\u{2002}"
    static let adjacentFlagGap = "\u{2005}"
    private static let horizontalSpaces: Set<Character> = [" ", "\t", "\u{00A0}", "\u{3000}"]
    private static let openingPunctuation = Set("([{(<（【「『《\"'‘“-/|")
    private static let closingPunctuation = Set(")]}>）】」』》\"'’”,.:;，。：；")

    private static let subdivisions: [Character: String] = [
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}": "GB-ENG",
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}": "GB-SCT",
        "\u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F}": "GB-WLS"
    ]

    static func regionCode(for character: Character) -> String? {
        let scalars = character.unicodeScalars
        guard scalars.count == 2, scalars.allSatisfy({ (0x1F1E6...0x1F1FF).contains($0.value) }) else { return nil }
        return String(decoding: scalars.map { UInt8($0.value - 0x1F1E6 + 65) }, as: UTF8.self)
    }

    static func segments(in name: String) -> [Segment] {
        var result: [Segment] = []
        var text = ""
        for character in name {
            guard let code = regionCode(for: character) ?? subdivisions[character] else {
                text.append(character)
                continue
            }
            if !text.isEmpty { result.append(.text(text)); text = "" }
            result.append(.flag(code))
        }
        if !text.isEmpty { result.append(.text(text)) }
        return result
    }

    static func displaySegments(in name: String) -> [Segment] {
        let raw = segments(in: name)
        guard !raw.isEmpty, raw != [.text(name)] else { return raw }
        var result: [Segment] = []
        result.reserveCapacity(raw.count * 2)
        for index in raw.indices {
            switch raw[index] {
            case .flag(let code):
                if index > 0 {
                    switch raw[index - 1] {
                    case .flag:
                        result.append(.text(adjacentFlagGap))
                    case .text(let prev):
                        if let last = prev.last, !last.isWhitespace, !openingPunctuation.contains(last) {
                            result.append(.text(" "))
                        }
                    }
                }
                result.append(.flag(code))
            case .text(let text):
                if index > 0, case .flag = raw[index - 1] {
                    let trimmed = text.drop(while: { horizontalSpaces.contains($0) })
                    if let first = trimmed.first {
                        result.append(.text(closingPunctuation.contains(first) ? text : flagGap + trimmed))
                    } else {
                        result.append(.text(text))
                    }
                } else {
                    result.append(.text(text))
                }
            }
        }
        return result
    }

    static func leadingFlag(in name: String) -> (code: String, remainder: String)? {
        let raw = segments(in: name)
        var start = 0
        if start < raw.count, case .text(let leading) = raw[start],
           leading.allSatisfy({ horizontalSpaces.contains($0) }) {
            start += 1
        }
        guard raw.count - start == 2,
              case .flag(let code) = raw[start],
              case .text(let text) = raw[start + 1] else { return nil }
        let trimmed = text.drop(while: { horizontalSpaces.contains($0) })
        guard let first = trimmed.first, !closingPunctuation.contains(first) else { return nil }
        return (code: code, remainder: String(trimmed))
    }

    static func plainName(_ name: String) -> String {
        let raw = segments(in: name)
        var result = ""
        for index in raw.indices {
            switch raw[index] {
            case .flag(let code):
                if index > 0 {
                    switch raw[index - 1] {
                    case .flag:
                        result.append(" ")
                    case .text(let prev):
                        if let last = prev.last, !last.isWhitespace, !openingPunctuation.contains(last) {
                            result.append(" ")
                        }
                    }
                }
                result.append("[\(code)]")
            case .text(let text):
                if index > 0, case .flag = raw[index - 1],
                   let first = text.first, !first.isWhitespace, !closingPunctuation.contains(first) {
                    result.append(" ")
                }
                result.append(text)
            }
        }
        return result
    }
}
