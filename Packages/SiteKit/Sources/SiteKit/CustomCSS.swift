import Foundation

/// Wraps the app's CSS for Squarespace's Custom CSS panel, with begin/end lines so a later
/// version replaces it cleanly, and a marker rule that shows up in the live /site.css.
public enum CustomCSSBlock {
    /// A class name unique to this exact CSS, e.g. "website-app-3fa9c1d2e0".
    public static func marker(for css: String) -> String {
        let digest = Hashing.sha256Hex(css.trimmingCharacters(in: .whitespacesAndNewlines))
        return "website-app-" + String(digest.prefix(10))
    }

    public static func beginLine(name: String) -> String {
        "/* ===== Website app: \(name) (begin) ===== */"
    }

    public static func endLine(name: String) -> String {
        "/* ===== Website app: \(name) (end) ===== */"
    }

    public static func wrap(_ css: String, name: String) -> String {
        let body = css.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            beginLine(name: name),
            "/* Managed by the Website app. To update, replace everything from the begin line to the end line. */",
            body,
            "",
            "/* Lets the Website app confirm this version is live. */",
            ".\(marker(for: css)) { display: none; }",
            endLine(name: name)
        ].joined(separator: "\n")
    }

    /// True when the live site's CSS contains this exact version.
    public static func isLive(css: String, siteCSS: String) -> Bool {
        siteCSS.contains(marker(for: css))
    }

    /// True when there is CSS beyond comments and whitespace.
    public static func hasContent(_ css: String) -> Bool {
        let withoutComments = ContentNormalizer.replacing("/\\*[\\s\\S]*?\\*/", in: css, with: "")
        return !withoutComments.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Replaces an earlier app block in `existing`, or appends one. For Custom CSS text the person pastes in.
    public static func merge(_ css: String, name: String, into existing: String) -> String {
        let block = wrap(css, name: name)
        let begin = beginLine(name: name)
        let end = endLine(name: name)
        if let start = existing.range(of: begin),
           let finish = existing.range(of: end, range: start.upperBound..<existing.endIndex) {
            var result = existing
            result.replaceSubrange(start.lowerBound..<finish.upperBound, with: block)
            return result
        }
        let trimmed = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? block : trimmed + "\n\n" + block
    }
}
