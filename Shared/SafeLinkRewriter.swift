import Foundation

/// Finds Microsoft Defender "Safe Links" URLs inside a raw RFC 822 message and
/// puts the original URLs back. Foundation only, so it can be tested on its own.
enum SafeLinkRewriter {

    private typealias Edit = (range: Range<Int>, replacement: [UInt8])

    // MARK: - Whole message

    /// Returns the rewritten message, or nil when there was nothing to change.
    static func rewrite(message data: Data) -> Data? {
        let bytes = [UInt8](data)
        var edits: [Edit] = []
        collectEdits(in: bytes, range: 0..<bytes.count, depth: 0, edits: &edits)
        if edits.isEmpty { return nil }
        edits.sort { $0.range.lowerBound < $1.range.lowerBound }

        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        var cursor = 0
        for edit in edits {
            out.append(contentsOf: bytes[cursor..<edit.range.lowerBound])
            out.append(contentsOf: edit.replacement)
            cursor = edit.range.upperBound
        }
        out.append(contentsOf: bytes[cursor..<bytes.count])
        return Data(out)
    }

    // MARK: - Text

    private static let linkRegex = try! NSRegularExpression(
        pattern: #"https?://[a-z0-9.\-]*safelinks\.protection\.[a-z0-9.\-]+/[^\s"'<>]*?(?:reserved=0|(?=[\s"'<>]|$))"#,
        options: [.caseInsensitive])

    private static let urlParamRegex = try! NSRegularExpression(
        pattern: #"[?&](?:amp;)?url=([^&\s]+)"#,
        options: [.caseInsensitive])

    private static let schemeRegex = try! NSRegularExpression(
        pattern: #"^[a-z][a-z0-9+.\-]*:"#,
        options: [.caseInsensitive])

    /// Replaces every Safe Link in `text`. Returns nil when nothing changed.
    static func clean(_ text: String, isHTML: Bool) -> String? {
        let result = NSMutableString(string: text)
        let matches = linkRegex.matches(in: text, options: [], range: NSRange(location: 0, length: result.length))
        var changed = false
        for match in matches.reversed() {
            let link = result.substring(with: match.range)
            guard var target = originalURL(fromSafeLink: link) else { continue }
            if isHTML {
                target = target.replacingOccurrences(of: "&", with: "&amp;")
            }
            result.replaceCharacters(in: match.range, with: target)
            changed = true
        }
        return changed ? (result as String) : nil
    }

    /// Pulls the original address out of one Safe Link.
    static func originalURL(fromSafeLink link: String) -> String? {
        let ns = link as NSString
        guard let match = urlParamRegex.firstMatch(in: link, options: [], range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let decoded = percentDecodeASCII(ns.substring(with: match.range(at: 1)))
        let decodedNS = decoded as NSString
        guard schemeRegex.firstMatch(in: decoded, options: [], range: NSRange(location: 0, length: decodedNS.length)) != nil else {
            return nil
        }
        return decoded
    }

    /// One pass of percent-decoding, limited to visible ASCII. Spaces, quotes,
    /// angle brackets and non-ASCII bytes stay encoded so the result is safe to
    /// drop into HTML or plain text in any ASCII-compatible charset.
    static func percentDecodeASCII(_ string: String) -> String {
        let scalars = Array(string.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            if scalars[i] == "%", i + 2 < scalars.count,
               let high = hexValue(scalars[i + 1].value), let low = hexValue(scalars[i + 2].value) {
                let value = high * 16 + low
                let keepEncoded = value < 0x21 || value > 0x7E
                    || value == 0x22 || value == 0x27 || value == 0x3C || value == 0x3E
                if !keepEncoded, let scalar = Unicode.Scalar(value) {
                    out.append(scalar)
                    i += 3
                    continue
                }
            }
            out.append(scalars[i])
            i += 1
        }
        return String(out)
    }

    private static func hexValue(_ v: UInt32) -> UInt32? {
        switch v {
        case 0x30...0x39: return v - 0x30
        case 0x41...0x46: return v - 0x41 + 10
        case 0x61...0x66: return v - 0x61 + 10
        default: return nil
        }
    }

    // MARK: - MIME walking

    private struct PartInfo {
        var type = "text/plain"
        var params: [String: String] = [:]
        var transferEncoding = "7bit"
        var isAttachment = false
    }

    private static func collectEdits(in b: [UInt8], range: Range<Int>, depth: Int, edits: inout [Edit]) {
        if depth > 20 { return }
        guard let split = splitEntity(b, range) else { return }
        let info = parseHeaders(b, split.headers)
        let body = split.body

        if info.type.hasPrefix("multipart/") {
            // Never touch signed or encrypted content: changing it would break the signature.
            if info.type == "multipart/signed" || info.type == "multipart/encrypted" { return }
            guard let boundary = info.params["boundary"], !boundary.isEmpty else { return }
            for part in splitMultipart(b, body, boundary: boundary) {
                collectEdits(in: b, range: part, depth: depth + 1, edits: &edits)
            }
            return
        }

        let identity = ["7bit", "8bit", "binary", ""].contains(info.transferEncoding)

        if info.type == "message/rfc822" {
            if identity { collectEdits(in: b, range: body, depth: depth + 1, edits: &edits) }
            return
        }

        guard info.type == "text/plain" || info.type == "text/html" else { return }
        if info.isAttachment { return }
        let charset = (info.params["charset"] ?? "").lowercased()
        if charset.hasPrefix("utf-16") || charset.hasPrefix("utf-32") || charset.hasPrefix("ucs") { return }

        let raw = Array(b[body])
        let usesCRLF = containsCRLF(raw)
        let decoded: [UInt8]
        if info.transferEncoding == "quoted-printable" {
            decoded = qpDecode(raw)
        } else if info.transferEncoding == "base64" {
            guard let d = Data(base64Encoded: Data(raw), options: [.ignoreUnknownCharacters]) else { return }
            decoded = [UInt8](d)
        } else if identity {
            decoded = raw
        } else {
            return
        }

        // Latin-1 maps every byte to one character and back, so the text can be
        // edited without knowing its real charset (the links are pure ASCII).
        guard let text = String(bytes: decoded, encoding: .isoLatin1),
              let cleaned = clean(text, isHTML: info.type == "text/html"),
              let cleanedData = cleaned.data(using: .isoLatin1) else { return }
        let cleanedBytes = [UInt8](cleanedData)

        var replacement: [UInt8]
        if info.transferEncoding == "quoted-printable" {
            replacement = qpEncode(cleanedBytes, crlf: usesCRLF)
        } else if info.transferEncoding == "base64" {
            var options: Data.Base64EncodingOptions = [.lineLength76Characters, .endLineWithLineFeed]
            if usesCRLF { options.insert(.endLineWithCarriageReturn) }
            replacement = [UInt8](Data(cleanedBytes).base64EncodedData(options: options))
            if let last = raw.last, last == 0x0A {
                if usesCRLF { replacement.append(0x0D) }
                replacement.append(0x0A)
            }
        } else {
            replacement = cleanedBytes
        }
        edits.append((range: body, replacement: replacement))
    }

    /// Splits an entity into its header block and its body at the first empty line.
    private static func splitEntity(_ b: [UInt8], _ r: Range<Int>) -> (headers: Range<Int>, body: Range<Int>)? {
        var i = r.lowerBound
        while i < r.upperBound {
            if b[i] == 0x0A {
                return (headers: r.lowerBound..<i, body: (i + 1)..<r.upperBound)
            }
            if b[i] == 0x0D, i + 1 < r.upperBound, b[i + 1] == 0x0A {
                return (headers: r.lowerBound..<i, body: (i + 2)..<r.upperBound)
            }
            guard let newline = b[i..<r.upperBound].firstIndex(of: 0x0A) else { return nil }
            i = newline + 1
        }
        return nil
    }

    private static func parseHeaders(_ b: [UInt8], _ r: Range<Int>) -> PartInfo {
        var info = PartInfo()
        guard let block = String(bytes: b[r], encoding: .isoLatin1) else { return info }

        var unfolded: [String] = []
        for rawLine in block.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if let first = rawLine.first, first == " " || first == "\t", !unfolded.isEmpty {
                unfolded[unfolded.count - 1] += rawLine
            } else {
                unfolded.append(rawLine)
            }
        }

        for line in unfolded {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colon)...])
            if name == "content-type" {
                let parsed = parseParameterized(value)
                if !parsed.value.isEmpty { info.type = parsed.value }
                info.params = parsed.params
            } else if name == "content-transfer-encoding" {
                info.transferEncoding = value.trimmingCharacters(in: .whitespaces).lowercased()
            } else if name == "content-disposition" {
                info.isAttachment = parseParameterized(value).value == "attachment"
            }
        }
        return info
    }

    /// Parses `value; key=value; key="quoted value"`.
    private static func parseParameterized(_ header: String) -> (value: String, params: [String: String]) {
        var pieces: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for ch in header {
            if escaped {
                current.append(ch)
                escaped = false
            } else if inQuotes && ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                inQuotes.toggle()
            } else if ch == ";" && !inQuotes {
                pieces.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        pieces.append(current)

        let value = pieces[0].trimmingCharacters(in: .whitespaces).lowercased()
        var params: [String: String] = [:]
        for piece in pieces.dropFirst() {
            guard let eq = piece.firstIndex(of: "=") else { continue }
            let key = piece[piece.startIndex..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let val = piece[piece.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            params[key] = val
        }
        return (value: value, params: params)
    }

    /// Returns the byte range of each part between the boundary lines.
    private static func splitMultipart(_ b: [UInt8], _ body: Range<Int>, boundary: String) -> [Range<Int>] {
        var delimiter: [UInt8] = [0x2D, 0x2D]
        for scalar in boundary.unicodeScalars {
            delimiter.append(UInt8(truncatingIfNeeded: scalar.value))
        }

        var parts: [Range<Int>] = []
        var partStart: Int? = nil
        var i = body.lowerBound
        while i < body.upperBound {
            let lineEnd = b[i..<body.upperBound].firstIndex(of: 0x0A) ?? body.upperBound
            if lineEnd - i >= delimiter.count, b[i..<(i + delimiter.count)].elementsEqual(delimiter) {
                let after = i + delimiter.count
                let closing = after + 1 < body.upperBound && b[after] == 0x2D && b[after + 1] == 0x2D
                var plainEnd = true
                if !closing && after < lineEnd {
                    let c = b[after]
                    plainEnd = (c == 0x0D || c == 0x20 || c == 0x09)
                }
                if closing || plainEnd {
                    var end = i
                    if end > body.lowerBound, b[end - 1] == 0x0A {
                        end -= 1
                        if end > body.lowerBound, b[end - 1] == 0x0D { end -= 1 }
                    }
                    if let start = partStart, end >= start {
                        parts.append(start..<end)
                    }
                    if closing { return parts }
                    partStart = min(lineEnd + 1, body.upperBound)
                }
            }
            i = lineEnd + 1
        }
        if let start = partStart, start < body.upperBound {
            parts.append(start..<body.upperBound)
        }
        return parts
    }

    private static func containsCRLF(_ s: [UInt8]) -> Bool {
        var i = 1
        while i < s.count {
            if s[i] == 0x0A && s[i - 1] == 0x0D { return true }
            i += 1
        }
        return false
    }

    // MARK: - Quoted-printable

    private static func hexNibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x41...0x46: return c - 0x41 + 10
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }

    static func qpDecode(_ s: [UInt8]) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(s.count)
        let n = s.count
        var i = 0
        while i < n {
            let c = s[i]
            if c == 0x3D {
                if i + 1 < n, s[i + 1] == 0x0A { i += 2; continue }
                if i + 2 < n, s[i + 1] == 0x0D, s[i + 2] == 0x0A { i += 3; continue }
                if i + 2 < n, let high = hexNibble(s[i + 1]), let low = hexNibble(s[i + 2]) {
                    out.append(high * 16 + low)
                    i += 3
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    static func qpEncode(_ s: [UInt8], crlf: Bool) -> [UInt8] {
        let hexDigits = Array("0123456789ABCDEF".utf8)
        let softBreak: [UInt8] = crlf ? [0x3D, 0x0D, 0x0A] : [0x3D, 0x0A]
        var out = [UInt8]()
        out.reserveCapacity(s.count + s.count / 8)
        let n = s.count
        var column = 0
        var i = 0
        while i < n {
            let c = s[i]
            if c == 0x0D, i + 1 < n, s[i + 1] == 0x0A {
                out.append(0x0D)
                out.append(0x0A)
                column = 0
                i += 2
                continue
            }
            if c == 0x0A {
                out.append(0x0A)
                column = 0
                i += 1
                continue
            }
            var atLineEnd = (i + 1 == n)
            if !atLineEnd {
                let next = s[i + 1]
                if next == 0x0A { atLineEnd = true }
                if next == 0x0D && i + 2 < n && s[i + 2] == 0x0A { atLineEnd = true }
            }
            let isBlank = (c == 0x20 || c == 0x09)
            let literal = (c >= 33 && c <= 126 && c != 0x3D) || (isBlank && !atLineEnd)
            let width = literal ? 1 : 3
            if column + width > 75 {
                out.append(contentsOf: softBreak)
                column = 0
            }
            if literal {
                out.append(c)
            } else {
                out.append(0x3D)
                out.append(hexDigits[Int(c >> 4)])
                out.append(hexDigits[Int(c & 0x0F)])
            }
            column += width
            i += 1
        }
        return out
    }
}
