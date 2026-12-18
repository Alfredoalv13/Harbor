import Foundation

/// A small Markdown to HTML converter for the product doc: headings, lists, tables, quotes, code, bold, italic, links.
/// Everything is HTML-escaped first, and only http(s) and mailto links survive, so a doc written by an agent cannot inject markup.
public enum MiniMarkdown {
    public static func html(_ source: String) -> String {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeSubrange(0...end) }   // front matter
        var out = "", i = 0
        var para: [String] = []
        var list: [(indent: Int, ordered: Bool)] = []

        func flushPara() { if !para.isEmpty { out += "<p>" + inline(para.joined(separator: " ")) + "</p>\n"; para = [] } }
        func closeLists(to depth: Int = 0) { while list.count > depth { out += list.removeLast().ordered ? "</li></ol>\n" : "</li></ul>\n" } }
        func isTableSep(_ s: String) -> Bool { let t = s.trimmingCharacters(in: .whitespaces); return t.contains("-") && t.contains("|") && t.allSatisfy { "|-: ".contains($0) } }
        func cells(_ s: String) -> [String] {
            var t = s.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("|") { t.removeFirst() }
            if t.hasSuffix("|") { t.removeLast() }
            return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        while i < lines.count {
            let line = lines[i], trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flushPara(); closeLists()
                var code: [String] = []; i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(lines[i]); i += 1 }
                out += "<pre><code>" + escape(code.joined(separator: "\n")) + "</code></pre>\n"; i += 1; continue
            }
            if trimmed.isEmpty { flushPara(); closeLists(); i += 1; continue }
            if let h = trimmed.firstMatch(#"^(#{1,6})\s+(.*?)\s*#*$"#) {
                flushPara(); closeLists(); let n = h[1].count
                out += "<h\(n)>" + inline(h[2]) + "</h\(n)>\n"; i += 1; continue
            }
            if trimmed.firstMatch(#"^(-{3,}|\*{3,}|_{3,})$"#) != nil { flushPara(); closeLists(); out += "<hr>\n"; i += 1; continue }
            if trimmed.hasPrefix(">") {
                flushPara(); closeLists(); var q: [String] = []
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    q.append(String(lines[i].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces)); i += 1
                }
                out += "<blockquote>" + inline(q.joined(separator: " ")) + "</blockquote>\n"; continue
            }
            if trimmed.hasPrefix("|"), i + 1 < lines.count, isTableSep(lines[i + 1]) {
                flushPara(); closeLists()
                out += "<div class=\"tw\"><table><thead><tr>" + cells(trimmed).map { "<th>" + inline($0) + "</th>" }.joined() + "</tr></thead><tbody>\n"
                i += 2
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    out += "<tr>" + cells(lines[i]).map { "<td>" + inline($0) + "</td>" }.joined() + "</tr>\n"; i += 1
                }
                out += "</tbody></table></div>\n"; continue
            }
            if let m = line.firstMatch(#"^(\s*)([-*+]|\d+[.)])\s+(.*)$"#) {
                flushPara()
                let indent = m[1].replacingOccurrences(of: "\t", with: "    ").count, ordered = m[2].first!.isNumber
                if let top = list.last, indent > top.indent { out += ordered ? "<ol>" : "<ul>"; list.append((indent, ordered)) }
                else {
                    while let top = list.last, indent < top.indent { out += top.ordered ? "</li></ol>" : "</li></ul>"; list.removeLast() }
                    if list.isEmpty { out += ordered ? "<ol>" : "<ul>"; list.append((indent, ordered)) } else { out += "</li>" }
                }
                var item = m[3]
                if let t = item.firstMatch(#"^\[([ xX])\]\s+(.*)$"#) { item = (t[1] == " " ? "☐ " : "☑ ") + t[2] }
                out += "<li>" + inline(item); i += 1; continue
            }
            closeLists(); para.append(trimmed); i += 1
        }
        flushPara(); closeLists()
        return out
    }

    public static func page(_ body: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        :root{--bg:#F7EFE6;--surface:#fff;--line:#EADBCB;--text:#2B1D16;--muted:#7A6458;--accent:#C2410C;--code:#FBF4EC}
        @media(prefers-color-scheme:dark){:root{--bg:#140E0B;--surface:#1F1511;--line:#3A2A22;--text:#F6EBE2;--muted:#B39A8A;--accent:#FB923C;--code:#2A1D17}}
        *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:15px/1.65 -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;-webkit-font-smoothing:antialiased}
        main{max-width:860px;margin:0 auto;padding:32px 28px 80px}
        h1,h2,h3,h4{line-height:1.25;margin:1.6em 0 .5em;font-weight:800}h1{font-size:30px;margin-top:0}h2{font-size:22px;padding-top:.4em;border-top:1px solid var(--line)}h3{font-size:17px}
        a{color:var(--accent)}p,ul,ol{margin:.6em 0}li{margin:.2em 0}hr{border:0;border-top:1px solid var(--line);margin:2em 0}
        code{background:var(--code);padding:1px 6px;border-radius:6px;font:.88em ui-monospace,Menlo,monospace}pre{background:var(--code);padding:14px 16px;border-radius:12px;overflow:auto}pre code{padding:0;background:none}
        blockquote{margin:1em 0;padding:8px 16px;border-left:4px solid var(--accent);background:var(--surface);border-radius:0 12px 12px 0;color:var(--muted)}
        .tw{overflow-x:auto;margin:1em 0}table{border-collapse:collapse;width:100%;font-size:14px;background:var(--surface);border:1px solid var(--line)}
        th,td{padding:8px 12px;border-bottom:1px solid var(--line);text-align:left;vertical-align:top}th{font-size:12px;letter-spacing:.04em;text-transform:uppercase;color:var(--muted)}
        </style></head><body><main>\(body)</main></body></html>
        """
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func inline(_ raw: String) -> String {
        var s = escape(raw)
        var codes: [String] = []
        s = s.rewrite(#"`([^`]+)`"#) { codes.append("<code>" + $0[1] + "</code>"); return "\u{1}\(codes.count - 1)\u{1}" }
        s = s.rewrite(#"\[\[([^\]|]+)(?:\|([^\]]+))?\]\]"#) { $0[2].isEmpty ? $0[1] : $0[2] }                        // [[wikilink|alias]]
        s = s.rewrite(#"\[([^\]]+)\]\(((?:https?://|mailto:)[^)\s]+)\)"#) { "<a href=\"\($0[2])\">\($0[1])</a>" }
        s = s.rewrite(#"\*\*(.+?)\*\*"#) { "<strong>\($0[1])</strong>" }
        s = s.rewrite(#"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])"#) { "<em>\($0[1])</em>" }
        s = s.rewrite("\u{1}(\\d+)\u{1}") { codes[Int($0[1])!] }
        return s
    }
}

private extension String {
    /// Capture groups of the first match (index 0 is the whole match), or nil.
    func firstMatch(_ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: self).map { String(self[$0]) } ?? "" }
    }
    func rewrite(_ pattern: String, _ with: ([String]) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return self }
        var out = "", last = startIndex
        for m in re.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let r = Range(m.range, in: self) else { continue }
            out += self[last..<r.lowerBound]
            out += with((0..<m.numberOfRanges).map { Range(m.range(at: $0), in: self).map { String(self[$0]) } ?? "" })
            last = r.upperBound
        }
        return out + self[last...]
    }
}

/// Rules for showing a document an agent wrote (the founder's pitch is full HTML with scripts). Shared by the Mac and companion readers.
public enum DocSandbox {
    public enum Decision: Equatable, Sendable { case allow, openExternally, cancel }

    /// Blocks every network request the page itself would make (scripts, images, forms, frames); inline script and style still run.
    public static let csp = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; font-src data:; media-src data:; form-action 'none'; base-uri 'none'"

    /// The document with the policy as the very first thing the parser sees. No searching for an insertion point: the parser builds the head itself and
    /// applies the policy before reading anything else, so nothing in the document (a `<header>`, a comment, a script string) can come first.
    /// A doctype is written ahead of it to keep standards mode; the document's own doctype, if any, is then ignored by the parser.
    public static func harden(_ html: String) -> String {
        "<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"\(csp)\">" + html
    }

    /// Whatever the page does, the only place it may go is itself: the in-memory document (about:blank, with or without a #fragment).
    /// A link the user taps to a web page or mail address opens outside the app; everything else (script navigation, forms, files, other schemes) is cancelled.
    public static func decide(url: URL?, userTappedLink: Bool) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased() else { return .cancel }
        if scheme == "about" { return url.absoluteString.lowercased().hasPrefix("about:blank") ? .allow : .cancel }
        if userTappedLink, ["http", "https", "mailto"].contains(scheme) { return .openExternally }
        return .cancel
    }
}
