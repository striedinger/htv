import AVFoundation
import Foundation
import os

extension PlayerViewModel {
    func blockingHTTPStatus(for item: AVPlayerItem) -> Int? {
        if let status = item.errorLog()?.events.last?.errorStatusCode,
           Self.isBlockingHTTPStatus(status)
        {
            return status
        }

        guard let error = item.error as NSError? else { return nil }

        if let status = Self.httpStatus(in: error.localizedDescription),
           Self.isBlockingHTTPStatus(status)
        {
            return status
        }

        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
           let status = Self.httpStatus(in: underlying.localizedDescription),
           Self.isBlockingHTTPStatus(status)
        {
            return status
        }

        return nil
    }

    static func isBlockingHTTPStatus(_ status: Int) -> Bool {
        switch status {
        case 400, 401, 403, 404, 405, 410, 451, 458:
            true
        default:
            false
        }
    }

    static func blockingHTTPMessage(for status: Int) -> String {
        switch status {
        case 401:
            appLocalized("Your login for this playlist was rejected (HTTP 401). Please check your account details.")
        case 404, 410:
            appLocalized("This channel is currently offline (HTTP \(status)).")
        case 403, 451, 458:
            appLocalized("This channel couldn't start (HTTP \(status)). Another device may already be watching, or your connection is blocked.")
        default:
            appLocalized("This channel couldn't be played right now (HTTP \(status)).")
        }
    }

    static func httpStatus(in text: String) -> Int? {
        guard let range = text.range(of: #"HTTP\s+(\d{3})"#, options: .regularExpression) else { return nil }
        let match = String(text[range])
        return Int(match.filter(\.isNumber))
    }

    func playbackFailureDescription(for item: AVPlayerItem, fallback: String) -> String {
        var parts: [String] = [Self.redacted(item.error?.localizedDescription ?? fallback)]

        if let event = item.errorLog()?.events.last {
            if event.errorStatusCode != 0 {
                parts.append("status \(event.errorStatusCode)")
            }
            if let comment = event.errorComment, !comment.isEmpty {
                parts.append(Self.redacted(comment))
            }
            if !event.errorDomain.isEmpty {
                parts.append(event.errorDomain)
            }
            if let serverAddress = event.serverAddress, !serverAddress.isEmpty {
                parts.append("server \(Self.redactedHost(serverAddress))")
            }
        }

        return "Cannot play: \(parts.joined(separator: " | "))"
    }

    func logErrorLog(for item: AVPlayerItem) {
        guard let event = item.errorLog()?.events.last else {
            Self.logger.error("ErrorLog empty")
            if let url = currentChannel?.streamURL {
                logHTTPProbe(for: url)
            }
            return
        }

        Self.logger.error(
            """
            ErrorLog status=\(event.errorStatusCode, privacy: .public) \
            domain=\(event.errorDomain, privacy: .public) \
            comment=\(event.errorComment ?? "none", privacy: .private) \
            uri=\(event.uri ?? "none", privacy: .private) \
            server=\(event.serverAddress ?? "none", privacy: .private)
            """
        )

        if let headers = event.allHTTPResponseHeaderFields {
            Self.logger.error("ErrorLog headers=\(String(describing: headers), privacy: .private)")
        }
    }

    func logItemErrorDetails(for item: AVPlayerItem) {
        guard let error = item.error as NSError? else { return }

        Self.logger.error(
            """
            Item error details domain=\(error.domain, privacy: .public) \
            code=\(error.code, privacy: .public) \
            description=\(Self.redacted(error.localizedDescription), privacy: .private)
            """
        )

        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            Self.logger.error(
                """
                Item underlying error domain=\(underlying.domain, privacy: .public) \
                code=\(underlying.code, privacy: .public) \
                description=\(Self.redacted(underlying.localizedDescription), privacy: .private)
                """
            )
        }
    }

    func logHTTPProbe(for url: URL) {
        #if DEBUG
            httpProbeTask?.cancel()
            httpProbeTask = Task {
                let ranged = await Self.httpProbeResult(for: url, usesRange: true)
                guard !Task.isCancelled else { return }
                Self.logger.error("HTTP probe ranged \(ranged.summary, privacy: .private)")
                if let bodySnippet = ranged.bodySnippet {
                    Self.logger.error("HTTP probe ranged body \(bodySnippet, privacy: .private)")
                }
            }
        #endif
    }

    static func httpProbeResult(for url: URL, usesRange: Bool) async -> HTTPProbeResult {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        if usesRange {
            request.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return HTTPProbeResult(summary: "non-http-response bytes=\(data.count)", bodySnippet: bodySnippet(from: data))
            }

            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "none"
            return HTTPProbeResult(
                summary: "status=\(http.statusCode) bytes=\(data.count) contentType=\(contentType)",
                bodySnippet: bodySnippet(from: data)
            )
        } catch {
            let nsError = error as NSError
            return HTTPProbeResult(
                summary: "failed domain=\(nsError.domain) code=\(nsError.code)",
                bodySnippet: nil
            )
        }
    }

    static func bodySnippet(from data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let prefix = data.prefix(500)
        guard let string = String(data: prefix, encoding: .utf8) else {
            return "non-utf8-body bytes=\(data.count)"
        }

        return string
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func redacted(_ text: String) -> String {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        var result = text
        for match in detector.matches(in: text, range: range).reversed() {
            guard let swiftRange = Range(match.range, in: result),
                  let url = match.url else { continue }
            result.replaceSubrange(swiftRange, with: redactedURL(url))
        }
        return result
    }

    static func redactedURL(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return "[redacted URL]"
        }
        components.user = nil
        components.password = nil
        components.query = nil
        let pathComponents = components.path.split(separator: "/")
        if pathComponents.first == "live", pathComponents.count >= 4 {
            components.path = "/live/redacted/redacted/\(pathComponents.last ?? "stream")"
        }
        return components.string ?? "[redacted URL]"
    }

    static func redactedHost(_ value: String) -> String {
        URL(string: value).flatMap(\.host) ?? value
    }
}

struct HTTPProbeResult: Sendable {
    let summary: String
    let bodySnippet: String?
}
