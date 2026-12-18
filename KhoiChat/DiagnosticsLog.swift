import Foundation
import UIKit

/// On-device diagnostic log so the owner can send exact evidence when the
/// page crashes or reloads. Records event types, error codes and counts
/// only — never message content, cookies, tokens or full URLs (the
/// conversation id in a path is masked).
final class DiagnosticsLog {
    static let shared = DiagnosticsLog()

    private let queue = DispatchQueue(label: "khoichat.diagnostics")
    private let maxBytes = 512 * 1024

    var fileURL: URL {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!
        let folder = documents.appendingPathComponent(
            "Logs", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("khoichat-diagnostics.log")
    }

    private init() { }

    func log(_ event: String, _ detail: String = "") {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let cleanDetail = Self.sanitize(detail)
        let line = cleanDetail.isEmpty
            ? "\(stamp) \(event)\n"
            : "\(stamp) \(event) \(cleanDetail)\n"
        queue.async { [self] in
            let url = fileURL
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                if let data = line.data(using: .utf8) {
                    handle.write(data)
                }
                try? handle.close()
            } else {
                try? line.write(to: url, atomically: true,
                                encoding: .utf8)
            }
            rotateIfNeeded(url)
        }
    }

    func recentText(maxLines: Int = 200) -> String {
        let url = fileURL
        guard let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    func clear() {
        queue.async { [self] in
            try? FileManager.default.removeItem(at: fileURL)
        }
        log("log_cleared")
    }

    /// Header + recent log, ready to share as one text file.
    func exportFile() -> URL {
        let header = """
        Khoi Chat \(Bundle.main.appVersion) — nhật ký chẩn đoán
        iOS \(UIDevice.current.systemVersion) · \(UIDevice.current.model)
        Xuất lúc \(ISO8601DateFormatter().string(from: Date()))
        Nhật ký không chứa mật khẩu, cookie, token hay nội dung chat.

        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("khoichat-diagnostics.txt")
        try? (header + recentText(maxLines: 1000))
            .write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func rotateIfNeeded(_ url: URL) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?
            .fileSize ?? 0
        guard size > maxBytes,
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return }
        let lines = text.split(separator: "\n",
                               omittingEmptySubsequences: true)
        let kept = lines.suffix(1000).joined(separator: "\n") + "\n"
        try? kept.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Mask conversation ids and strip query strings from anything logged.
    static func sanitize(_ text: String) -> String {
        var result = text
        // /c/<uuid> -> /c/<masked>
        if let regex = try? NSRegularExpression(
            pattern: #"/c/[0-9a-fA-F-]{8,}"#) {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "/c/<masked>")
        }
        // Drop query strings.
        if let queryStart = result.firstIndex(of: "?") {
            result = String(result[..<queryStart])
        }
        return String(result.prefix(300))
    }
}
