// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Copyright (C) 2026 FixDock contributors

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Which links "Show link previews" may fetch (D-003): an `https` address
/// with no account in it, on a host on the public internet. A host is
/// refused by its name (localhost, `.local` and other private names, a name
/// with no dot), by its literal address (private, loopback, link-local,
/// shared, multicast or reserved), and, before any request, by every address
/// its name resolves to, so a copied intranet link is never requested.
enum LinkPreviewPolicy {
    static let timeout: TimeInterval = 5
    static let maxRedirects = 3
    static let maxPageBytes = 256 * 1_024
    static let maxIconBytes = ClipboardLinkPreview.maxIconBytes

    /// The address to fetch for a link entry's text; nil when it may not be fetched.
    static func url(forLink text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), isAllowed(url)
        else { return nil }
        return url
    }

    /// Scheme, account and host name or literal address; a name still needs
    /// `resolvesPublic` before a request.
    static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host, !host.isEmpty else { return false }
        return isPublicName(host)
    }

    private static let privateSuffixes = ["localhost", "local", "internal", "lan", "home.arpa", "intranet",
                                          "in-addr.arpa", "ip6.arpa"]

    static func isPublicName(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        if name.hasPrefix("["), name.hasSuffix("]") { name = String(name.dropFirst().dropLast()) }
        if name.contains(":") {
            guard let bytes = ipv6(name) else { return false }
            return isPublic(ipv6: bytes)
        }
        // inet_aton also takes the short and numeric forms (127.1, 0x7f.1).
        var v4 = in_addr()
        if inet_aton(name, &v4) != 0 {
            return isPublic(ipv4: withUnsafeBytes(of: v4.s_addr) { Array($0) })
        }
        guard name.contains("."), !name.split(separator: ".", omittingEmptySubsequences: false).contains(where: \.isEmpty)
        else { return false }
        return !privateSuffixes.contains { name == $0 || name.hasSuffix("." + $0) }
    }

    /// Every address the name resolves to is public; false when it resolves
    /// to none. Blocks while the name is looked up.
    static func resolvesPublic(_ host: String) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "443", &hints, &list) == 0, let first = list else { return false }
        defer { freeaddrinfo(list) }
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        var any = false
        while let info = cursor {
            if let address = info.pointee.ai_addr {
                switch Int32(address.pointee.sa_family) {
                case AF_INET:
                    let bytes = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        withUnsafeBytes(of: $0.pointee.sin_addr.s_addr) { Array($0) }
                    }
                    guard isPublic(ipv4: bytes) else { return false }
                case AF_INET6:
                    let bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                        withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
                    }
                    guard isPublic(ipv6: bytes) else { return false }
                default:
                    return false
                }
                any = true
            }
            cursor = info.pointee.ai_next
        }
        return any
    }

    /// Four bytes in network order.
    static func isPublic(ipv4 b: [UInt8]) -> Bool {
        guard b.count == 4 else { return false }
        switch (b[0], b[1]) {
        case (0, _), (10, _), (127, _): return false
        case (100, 64...127): return false          // shared address space (carrier NAT)
        case (169, 254): return false               // link-local
        case (172, 16...31): return false
        case (192, 168): return false
        case (192, 0) where b[2] == 0: return false // IETF protocol assignments
        case (198, 18...19): return false           // benchmarking
        case (224..., _): return false              // multicast, reserved, broadcast
        default: return true
        }
    }

    /// Sixteen bytes in network order.
    static func isPublic(ipv6 b: [UInt8]) -> Bool {
        guard b.count == 16 else { return false }
        if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xff, b[11] == 0xff { return isPublic(ipv4: Array(b[12...])) }
        if b[0..<12].allSatisfy({ $0 == 0 }) { return isPublic(ipv4: Array(b[12...])) } // ::, ::1, compatible
        if b[0] == 0x00, b[1] == 0x64, b[2] == 0xff, b[3] == 0x9b, b[4..<12].allSatisfy({ $0 == 0 }) {
            return isPublic(ipv4: Array(b[12...]))                                      // NAT64
        }
        if b[0] == 0x20, b[1] == 0x02 { return isPublic(ipv4: Array(b[2..<6])) }        // 6to4
        if b[0] & 0xfe == 0xfc { return false }                                         // unique local
        if b[0] == 0xfe, b[1] & 0xc0 == 0x80 || b[1] & 0xc0 == 0xc0 { return false }     // link/site-local
        if b[0] == 0xff { return false }                                                // multicast
        return true
    }

    private static func ipv6(_ text: String) -> [UInt8]? {
        // A zone (fe80::1%en0) is link-local anyway.
        guard !text.contains("%") else { return nil }
        var address = in6_addr()
        guard inet_pton(AF_INET6, text, &address) == 1 else { return nil }
        return withUnsafeBytes(of: address) { Array($0) }
    }
}

/// Where a page's icon comes from: inside the page, or one more request to
/// the page's own host.
enum LinkPreviewIconSource: Equatable {
    case none
    case inline(Data)
    case fetch(URL)
}

/// Reads a title and an icon from the start of a page, without rendering it
/// and without any other library: `og:title` when there is one, else the
/// `<title>`; the first `icon` link (an SVG or a mask icon is skipped), else
/// an `apple-touch-icon`, else `/favicon.ico`. An icon on another host is
/// not fetched, so the link's address goes to no one but its own host.
enum LinkPreviewPage {
    static func parse(_ data: Data, textEncodingName: String?, pageURL: URL) -> (title: String?, icon: LinkPreviewIconSource) {
        let html = clean(decode(data, textEncodingName: textEncodingName))
        var ogTitle: String?
        var icons: [(rel: Set<String>, href: String, type: String)] = []
        for tag in matches(tagPattern, in: html) {
            let attributes = attributes(of: tag)
            if tag.lowercased().hasPrefix("<meta") {
                let property = (attributes["property"] ?? attributes["name"])?.lowercased()
                if property == "og:title", ogTitle == nil, let content = attributes["content"] { ogTitle = content }
            } else if let rel = attributes["rel"], let href = attributes["href"] {
                icons.append((Set(rel.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)), href,
                              (attributes["type"] ?? "").lowercased()))
            }
        }
        let title = [ogTitle, firstMatch(titlePattern, in: html)].lazy.compactMap { $0 }
            .map { decodeEntities($0) }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let usable = icons.filter { !$0.rel.contains("mask-icon") && !$0.type.contains("svg")
            && !$0.href.lowercased().hasSuffix(".svg") }
        let chosen = usable.first { $0.rel.contains("icon") }
            ?? usable.first { $0.rel.contains("apple-touch-icon") || $0.rel.contains("apple-touch-icon-precomposed") }
        return (title, iconSource(chosen.map { decodeEntities($0.href) }, pageURL: pageURL))
    }

    /// Same scheme, host and port as the page, or inline; anything else is none.
    static func iconSource(_ href: String?, pageURL: URL) -> LinkPreviewIconSource {
        guard let href = href?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty else {
            return URL(string: "/favicon.ico", relativeTo: pageURL).map { .fetch($0.absoluteURL) } ?? .none
        }
        if href.lowercased().hasPrefix("data:") { return inlineImage(href).map { .inline($0) } ?? .none }
        guard let url = URL(string: href, relativeTo: pageURL)?.absoluteURL, url.scheme?.lowercased() == "https",
              url.host?.lowercased() == pageURL.host?.lowercased(), url.port == pageURL.port,
              url.user == nil, url.password == nil else { return .none }
        return .fetch(url)
    }

    /// A base64 `data:` image within the icon limit.
    private static func inlineImage(_ href: String) -> Data? {
        guard href.utf8.count <= LinkPreviewPolicy.maxIconBytes * 4 / 3 + 256,
              let comma = href.firstIndex(of: ","), href[..<comma].lowercased().hasSuffix(";base64"),
              href[..<comma].lowercased().hasPrefix("data:image/") else { return nil }
        guard let data = Data(base64Encoded: String(href[href.index(after: comma)...]),
                              options: .ignoreUnknownCharacters),
              data.count <= LinkPreviewPolicy.maxIconBytes else { return nil }
        return data
    }

    /// The header's charset, else a `<meta>` charset in the page, else UTF-8.
    private static func decode(_ data: Data, textEncodingName: String?) -> String {
        let declared = textEncodingName ?? metaCharset(data)
        if let declared {
            let cf = CFStringConvertIANACharSetNameToEncoding(declared as CFString)
            if cf != kCFStringEncodingInvalidId,
               let text = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))) {
                return text
            }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func metaCharset(_ data: Data) -> String? {
        let ascii = String(decoding: data.prefix(4_096).map { $0 < 0x80 ? $0 : 0x20 }, as: UTF8.self)
        return firstMatch(#"<meta[^>]+charset\s*=\s*["']?\s*([A-Za-z0-9_\-:.]+)"#, in: ascii)
    }

    /// Without comments, scripts and styles, whose text could look like tags.
    private static func clean(_ html: String) -> String {
        var text = html
        for pattern in [#"<!--.*?-->"#, #"<script\b.*?</script\s*>"#, #"<style\b.*?</style\s*>"#] {
            text = text.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return text
    }

    private static let tagPattern = #"<(?:meta|link)\b[^>]*>"#
    private static let titlePattern = #"<title\b[^>]*>(.*?)</title\s*>"#
    private static let attributePattern = #"([A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#

    private static func expression(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = expression(pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// The first capture group of the first match.
    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = expression(pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func attributes(of tag: String) -> [String: String] {
        guard let regex = expression(attributePattern) else { return [:] }
        var result: [String: String] = [:]
        for match in regex.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
            guard let name = Range(match.range(at: 1), in: tag).map({ tag[$0].lowercased() }),
                  result[name] == nil else { continue }
            let value = (2...4).lazy.compactMap { Range(match.range(at: $0), in: tag) }.first.map { String(tag[$0]) }
            result[name] = value ?? ""
        }
        return result
    }

    private static let namedEntities: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"",
                                                          "apos": "'", "nbsp": " ", "#39": "'"]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            guard let semi = after.prefix(10).firstIndex(of: ";") else {
                result += "&"
                rest = after
                continue
            }
            let name = String(after[..<semi])
            if let named = namedEntities[name.lowercased()] {
                result += named
            } else if name.hasPrefix("#"), let scalar = numericEntity(name.dropFirst()) {
                result.unicodeScalars.append(scalar)
            } else {
                result += "&" + name + ";"
            }
            rest = after[after.index(after: semi)...]
        }
        return result + rest
    }

    private static func numericEntity(_ digits: Substring) -> Unicode.Scalar? {
        let value = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init)
    }
}

/// Fetches a link's title and icon for clipboard history. Exists only while
/// "Show link previews" is granted and the history records: the history
/// makes one when that starts and `invalidate`s it when it ends, so while it
/// is off no session exists and nothing is requested.
///
/// Ephemeral session: no cookies, no cache, no stored credentials, header
/// `User-Agent: FixDock`. Each link gets one page request (redirects at most
/// `maxRedirects`, each checked like the link) and at most one icon request
/// to the same host, all within `timeout`. A page is read only up to the end
/// of its `<head>`; one whose head goes past `maxPageBytes`, or an icon past
/// `maxIconBytes`, is dropped. Every outcome is final: no retry.
final class LinkPreviewFetcher: NSObject, URLSessionDataDelegate {
    /// True when every address of the name is public.
    typealias Resolver = (String) -> Bool

    private let resolvesPublic: Resolver
    /// URLSession calls back here, and all state below is touched only here.
    private let queue: OperationQueue
    private var session: URLSession!
    private var gets: [Int: Get] = [:]
    private var invalidated = false

    private final class Get {
        let isPage: Bool
        let host: String
        var data = Data()
        var redirects = 0
        var response: HTTPURLResponse?
        var finish: ((Data?, HTTPURLResponse?) -> Void)?

        init(isPage: Bool, host: String, finish: @escaping (Data?, HTTPURLResponse?) -> Void) {
            self.isPage = isPage
            self.host = host
            self.finish = finish
        }

        var limit: Int { isPage ? LinkPreviewPolicy.maxPageBytes : LinkPreviewPolicy.maxIconBytes }

        func end(_ data: Data?) {
            let finish = finish
            self.finish = nil
            finish?(data, response)
        }
    }

    init(resolvesPublic: @escaping Resolver = LinkPreviewPolicy.resolvesPublic) {
        self.resolvesPublic = resolvesPublic
        queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        super.init()
        session = URLSession(configuration: Self.configuration(), delegate: self, delegateQueue: queue)
    }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = LinkPreviewPolicy.timeout
        configuration.timeoutIntervalForResource = LinkPreviewPolicy.timeout
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": "FixDock", "Accept": "text/html,application/xhtml+xml,image/*"]
        return configuration
    }

    /// Cancels what is in flight; nothing is requested afterwards.
    func invalidate() {
        queue.addOperation { [self] in
            invalidated = true
            session.invalidateAndCancel()
            for get in gets.values { get.end(nil) }
            gets.removeAll()
        }
    }

    /// `done` runs on the main thread once: the preview, empty when the
    /// link was refused, failed or held nothing; nil when cancelled.
    func fetch(_ url: URL, done: @escaping (ClipboardLinkPreview?) -> Void) {
        var delivered = false
        let deliver: (ClipboardLinkPreview?) -> Void = { preview in
            DispatchQueue.main.async {
                guard !delivered else { return }
                delivered = true
                done(preview)
            }
        }
        let attempt = Attempt()
        // One deadline for the whole fetch. Past it during the page, nothing
        // is kept; during the icon, the title is. No request starts after it.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + LinkPreviewPolicy.timeout) { [weak self] in
            self?.queue.addOperation {
                attempt.expired = true
                attempt.cancel()
                deliver(attempt.pageRead ? ClipboardLinkPreview(title: attempt.title, icon: nil) : .empty)
            }
        }
        get(url, isPage: true, attempt: attempt) { [weak self] data, response in
            guard let self else { return deliver(nil) }
            guard let data, let response, let pageURL = response.url else {
                return deliver(self.invalidated ? nil : .empty)
            }
            let page = LinkPreviewPage.parse(data, textEncodingName: response.textEncodingName, pageURL: pageURL)
            attempt.title = page.title
            attempt.pageRead = true
            switch page.icon {
            case .none:
                deliver(ClipboardLinkPreview(title: page.title, icon: nil))
            case .inline(let bytes):
                deliver(ClipboardLinkPreview(title: page.title, icon: Self.iconPNG(bytes)))
            case .fetch(let iconURL):
                self.get(iconURL, isPage: false, attempt: attempt) { data, _ in
                    if data == nil, self.invalidated { return deliver(nil) }
                    deliver(ClipboardLinkPreview(title: page.title, icon: data.flatMap(Self.iconPNG)))
                }
            }
        }
    }

    /// One link's fetch, touched only on `queue`.
    private final class Attempt {
        var expired = false
        var cancel: () -> Void = {}
        var pageRead = false
        var title: String?
    }

    /// One bounded GET after the policy and name checks; `finish` gets the
    /// body (a page's up to its head's end) or nil, on `queue`.
    private func get(_ url: URL, isPage: Bool, attempt: Attempt, finish: @escaping (Data?, HTTPURLResponse?) -> Void) {
        guard LinkPreviewPolicy.isAllowed(url), let host = url.host else {
            return queue.addOperation { finish(nil, nil) }
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let resolved = self?.resolvesPublic(host) ?? false
            self?.queue.addOperation {
                guard let self, resolved, !self.invalidated, !attempt.expired else { return finish(nil, nil) }
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
                                         timeoutInterval: LinkPreviewPolicy.timeout)
                request.httpShouldHandleCookies = false
                let task = self.session.dataTask(with: request)
                let get = Get(isPage: isPage, host: host.lowercased(), finish: finish)
                self.gets[task.taskIdentifier] = get
                attempt.cancel = { [weak self, weak task] in
                    guard let task, let get = self?.gets.removeValue(forKey: task.taskIdentifier) else { return }
                    task.cancel()
                    get.end(nil)
                }
                task.resume()
            }
        }
    }

    /// A picture as a PNG of at most 64 pixels a side, the largest frame of
    /// an `.ico`; nil when it does not decode or does not fit.
    static func iconPNG(_ data: Data) -> Data? {
        guard data.count <= LinkPreviewPolicy.maxIconBytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let index = (0..<count).max { width(source, $0) < width(source, $1) } ?? 0
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 64,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), out.length <= LinkPreviewPolicy.maxIconBytes else { return nil }
        return out as Data
    }

    private static func width(_ source: CGImageSource, _ index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    // MARK: URLSessionDataDelegate (on `queue`)

    /// Each hop is checked like the link: https, a public name and address,
    /// at most `maxRedirects`; an icon stays on its host. A refused hop ends
    /// the request with the redirect itself, which is not a page.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let get = gets[task.taskIdentifier], let url = request.url else { return completionHandler(nil) }
        get.redirects += 1
        guard get.redirects <= LinkPreviewPolicy.maxRedirects, LinkPreviewPolicy.isAllowed(url),
              let host = url.host?.lowercased(), get.isPage || host == get.host,
              resolvesPublic(host) else { return completionHandler(nil) }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let get = gets[dataTask.taskIdentifier], let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode), http.expectedContentLength <= Int64(get.limit) || get.isPage,
              !get.isPage || ["text/html", "application/xhtml+xml"].contains(http.mimeType?.lowercased() ?? "")
        else {
            gets.removeValue(forKey: dataTask.taskIdentifier)?.end(nil)
            return completionHandler(.cancel)
        }
        get.response = http
        completionHandler(.allow)
    }

    private static let headEnds = ["</head", "</HEAD", "<body", "<BODY"].map { Data($0.utf8) }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let get = gets[dataTask.taskIdentifier] else { return }
        let searchFrom = max(0, get.data.count - 6)
        get.data.append(data)
        if get.isPage, let end = Self.headEnds.compactMap({ get.data.range(of: $0, in: searchFrom..<get.data.count) })
            .map(\.lowerBound).min(), end <= get.limit {
            gets.removeValue(forKey: dataTask.taskIdentifier)
            dataTask.cancel()
            return get.end(get.data.prefix(end))
        }
        if get.data.count > get.limit {
            gets.removeValue(forKey: dataTask.taskIdentifier)
            dataTask.cancel()
            get.end(nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let get = gets.removeValue(forKey: task.taskIdentifier) else { return }
        get.end(error == nil && get.response != nil ? get.data : nil)
    }
}
