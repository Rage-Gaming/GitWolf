import Foundation

enum MarkdownRenderer {
    static func document(_ markdown: String, theme: EditorTheme) -> String {
        let dark = theme.isDark
        let background = theme.isSystem ? (dark ? "#1E1E1E" : "#FFFFFF") : theme.css(theme.background)
        let foreground = theme.isSystem ? (dark ? "#E6E6E6" : "#1F2328") : theme.css(theme.foreground)
        let link = theme.isSystem ? "#4F8CFF" : theme.css(theme.number)
        let faint = dark ? "rgba(255,255,255,0.08)" : "rgba(0,0,0,0.06)"
        let line = dark ? "rgba(255,255,255,0.16)" : "rgba(0,0,0,0.14)"
        return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root { color-scheme: \(dark ? "dark" : "light"); }
        body { margin: 0; padding: 28px 36px 60px; background: \(background); color: \(foreground);
               font: 15px/1.65 -apple-system, BlinkMacSystemFont, sans-serif; }
        .doc { max-width: 880px; margin: 0 auto; }
        h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.5em 0 .6em; }
        h1 { font-size: 2em; padding-bottom: .3em; border-bottom: 1px solid \(line); }
        h2 { font-size: 1.5em; padding-bottom: .3em; border-bottom: 1px solid \(line); }
        a { color: \(link); text-decoration: none; } a:hover { text-decoration: underline; }
        code { font: 0.9em ui-monospace, Menlo, monospace; background: \(faint); padding: .15em .4em; border-radius: 5px; }
        pre { background: \(faint); padding: 14px 16px; border-radius: 8px; overflow: auto; }
        pre code { background: none; padding: 0; }
        blockquote { margin: 1em 0; padding: 0 1em; border-left: 4px solid \(line); opacity: .85; }
        table { border-collapse: collapse; margin: 1em 0; } th, td { border: 1px solid \(line); padding: 6px 12px; }
        th { background: \(faint); }
        img { max-width: 100%; } hr { border: 0; border-top: 1px solid \(line); margin: 2em 0; }
        ul, ol { padding-left: 1.6em; } li { margin: .25em 0; } li > input { margin-right: .4em; }
        </style></head><body><div class="doc">\(html(markdown))</div></body></html>
        """
    }

    static func html(_ markdown: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out = ""
        var i = 0

        func isBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }
        func match(_ pattern: String, _ s: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let m = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
        }
        func isHR(_ s: String) -> Bool { match("^ {0,3}([-*_])( *\\1){2,} *$", s) != nil }
        func isFence(_ s: String) -> Bool { match("^ {0,3}(```|~~~)", s) != nil }
        func isHeading(_ s: String) -> Bool { match("^ {0,3}#{1,6}\\s", s) != nil }
        func isItem(_ s: String) -> Bool { match("^\\s*([-*+]|\\d+[.)])\\s+", s) != nil && !isHR(s) }
        func isTableStart(_ index: Int) -> Bool {
            index + 1 < lines.count && lines[index].contains("|")
                && match("^\\s*\\|?\\s*:?-{2,}:?\\s*(\\|\\s*:?-{2,}:?\\s*)*\\|?\\s*$", lines[index + 1]) != nil
        }
        func startsBlock(_ index: Int) -> Bool {
            let s = lines[index]
            return isBlank(s) || isFence(s) || isHeading(s) || isHR(s) || s.hasPrefix(">") || isItem(s) || isTableStart(index)
        }

        while i < lines.count {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }

            if let fence = match("^ {0,3}(```|~~~)\\s*([\\w+#.-]*)", line) {
                var body: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence[1]) { body.append(lines[i]); i += 1 }
                i += 1
                let language = fence[2].isEmpty ? "" : " class=\"language-\(escape(fence[2]))\""
                out += "<pre><code\(language)>\(escape(body.joined(separator: "\n")))</code></pre>\n"
                continue
            }
            if let heading = match("^ {0,3}(#{1,6})\\s+(.*?)\\s*#*\\s*$", line) {
                let level = heading[1].count
                out += "<h\(level) id=\"\(slug(heading[2]))\">\(inline(heading[2]))</h\(level)>\n"
                i += 1
                continue
            }
            if isHR(line) { out += "<hr>\n"; i += 1; continue }
            if line.hasPrefix(">") {
                var inner: [String] = []
                while i < lines.count, lines[i].hasPrefix(">") {
                    var s = String(lines[i].dropFirst())
                    if s.hasPrefix(" ") { s.removeFirst() }
                    inner.append(s)
                    i += 1
                }
                out += "<blockquote>\(html(inner.joined(separator: "\n")))</blockquote>\n"
                continue
            }
            if isTableStart(i) {
                func cells(_ s: String) -> [String] {
                    var t = s.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("|") { t.removeFirst() }
                    if t.hasSuffix("|") { t.removeLast() }
                    return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                }
                let header = cells(lines[i])
                i += 2
                out += "<table><thead><tr>" + header.map { "<th>\(inline($0))</th>" }.joined() + "</tr></thead><tbody>"
                while i < lines.count, !isBlank(lines[i]), lines[i].contains("|") {
                    out += "<tr>" + cells(lines[i]).map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
                    i += 1
                }
                out += "</tbody></table>\n"
                continue
            }
            if isItem(line) {
                var block: [String] = []
                while i < lines.count {
                    let s = lines[i]
                    if isItem(s) || (!isBlank(s) && s.hasPrefix(" ")) { block.append(s); i += 1; continue }
                    if isBlank(s), i + 1 < lines.count, isItem(lines[i + 1]) || lines[i + 1].hasPrefix("  ") { i += 1; continue }
                    break
                }
                out += list(block) + "\n"
                continue
            }
            if line.hasPrefix("<"), match("^<(/?[a-zA-Z][^>]*|!--.*)>", line) != nil {
                var block: [String] = []
                while i < lines.count, !isBlank(lines[i]) { block.append(lines[i]); i += 1 }
                out += sanitizeBlock(block.joined(separator: "\n")) + "\n"
                continue
            }
            var paragraph: [String] = []
            while i < lines.count, paragraph.isEmpty || !startsBlock(i) { paragraph.append(lines[i]); i += 1 }
            out += "<p>\(inline(paragraph.joined(separator: "\n")))</p>\n"
        }
        return out
    }

    private static func list(_ block: [String]) -> String {
        struct Level { var indent: Int; var tag: String }
        var stack: [Level] = []
        var out = ""
        let item = try? NSRegularExpression(pattern: "^(\\s*)([-*+]|\\d+[.)])\\s+(.*)$")
        for raw in block {
            let line = raw.replacingOccurrences(of: "\t", with: "    ")
            guard let m = item?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let indentRange = Range(m.range(at: 1), in: line), let markerRange = Range(m.range(at: 2), in: line),
                  let textRange = Range(m.range(at: 3), in: line) else {
                out += " " + inline(line.trimmingCharacters(in: .whitespaces))
                continue
            }
            let indent = line[indentRange].count
            let tag = line[markerRange].first?.isNumber == true ? "ol" : "ul"
            var text = String(line[textRange])
            while let top = stack.last, indent < top.indent { out += "</li></\(top.tag)>"; stack.removeLast() }
            if let top = stack.last, top.indent == indent, top.tag != tag {
                out += "</li></\(top.tag)><\(tag)><li>"
                stack[stack.count - 1].tag = tag
            } else if let top = stack.last, top.indent == indent { out += "</li><li>" } else {
                out += "<\(tag)><li>"
                stack.append(Level(indent: indent, tag: tag))
            }
            if text.hasPrefix("[ ] ") { out += "<input type=\"checkbox\" disabled> "; text.removeFirst(4) }
            else if text.lowercased().hasPrefix("[x] ") { out += "<input type=\"checkbox\" checked disabled> "; text.removeFirst(4) }
            out += inline(text)
        }
        while let top = stack.popLast() { out += "</li></\(top.tag)>" }
        return out
    }

    private static let allowedTags = "a|b|i|u|em|strong|br|img|code|kbd|sup|sub|p|div|span|details|summary|h[1-6]|picture|source|table|thead|tbody|tr|th|td|ul|ol|li|blockquote|pre|hr|center|small|del|ins|mark"

    private static func sanitizeBlock(_ html: String) -> String {
        var s = html
        for pattern in ["<script[\\s\\S]*?</script>", "<iframe[\\s\\S]*?</iframe>", "<style[\\s\\S]*?</style>"] {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "\\son\\w+\\s*=\\s*(\"[^\"]*\"|'[^']*')", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "javascript:", with: "", options: .caseInsensitive)
        return s
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func slug(_ s: String) -> String {
        let plain = s.replacingOccurrences(of: "[`*_\\[\\]()]", with: "", options: .regularExpression).lowercased()
        return plain.replacingOccurrences(of: "[^\\p{L}\\p{N}\\s-]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-")
    }

    private static func inline(_ source: String) -> String {
        var stash: [String] = []
        func hold(_ html: String) -> String {
            stash.append(html)
            return "\u{1}\(stash.count - 1)\u{2}"
        }
        func replace(_ pattern: String, in text: String, _ transform: ([String]) -> String) -> String {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
            var result = ""
            var last = text.startIndex
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let whole = Range(m.range, in: text) else { continue }
                result += text[last..<whole.lowerBound]
                let groups = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
                result += transform(groups)
                last = whole.upperBound
            }
            return result + text[last...]
        }
        func safeURL(_ url: String) -> String {
            let trimmed = url.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("javascript:") { return "#" }
            return trimmed.replacingOccurrences(of: "\"", with: "%22")
        }

        var text = source
        text = replace("`([^`]+)`", in: text) { hold("<code>\(escape($0[1]))</code>") }
        text = replace("</?(?:\(allowedTags))\\b[^>]*>", in: text) { hold(sanitizeBlock($0[0])) }
        text = replace("<(https?://[^>\\s]+)>", in: text) { hold("<a href=\"\(safeURL($0[1]))\">\(escape($0[1]))</a>") }
        text = escape(text)
        text = replace("!\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+\"[^)]*)?\\)", in: text) {
            hold("<img alt=\"\($0[1])\" src=\"\(safeURL($0[2]))\">")
        }
        text = replace("\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+\"[^)]*)?\\)", in: text) { "<a href=\"\(safeURL($0[2]))\">\($0[1])</a>" }
        text = replace("\\*\\*(.+?)\\*\\*", in: text) { "<strong>\($0[1])</strong>" }
        text = replace("(?<![\\w])__(.+?)__(?![\\w])", in: text) { "<strong>\($0[1])</strong>" }
        text = replace("(?<![\\*\\w])\\*(?!\\s)(.+?)(?<!\\s)\\*(?!\\*)", in: text) { "<em>\($0[1])</em>" }
        text = replace("(?<![_\\w])_(?!\\s)(.+?)(?<!\\s)_(?![_\\w])", in: text) { "<em>\($0[1])</em>" }
        text = replace("~~(.+?)~~", in: text) { "<del>\($0[1])</del>" }
        text = text.replacingOccurrences(of: "  \n", with: "<br>\n")

        for _ in 0..<3 {
            for (index, html) in stash.enumerated() { text = text.replacingOccurrences(of: "\u{1}\(index)\u{2}", with: html) }
        }
        return text
    }
}
