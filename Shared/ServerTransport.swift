import Foundation
import Darwin

/// HTTP is an explicit choice for one private server, never a fallback from HTTPS.
enum ServerAddress {
    enum Problem: LocalizedError {
        case invalid, publicHTTP, approvalRequired
        var errorDescription: String? {
            switch self {
            case .invalid: "Use an http:// or https:// server address without a username, password, query or fragment."
            case .publicHTTP: "Use HTTPS for public addresses. HTTP is available for Tailscale addresses, local names and private IP addresses."
            case .approvalRequired: "Turn on Allow HTTP for this server to connect over your private network."
            }
        }
    }

    static func origin(_ url: URL) -> String {
        "\(url.scheme?.lowercased() ?? "")://\(url.host()?.lowercased() ?? ""):\(url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80))"
    }

    static func validate(_ text: String, approvedHTTPOrigin: String? = nil) throws -> URL {
        guard let parts = URLComponents(string: text), let url = parts.url,
              let host = parts.host, !host.isEmpty,
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { throw Problem.invalid }
        if parts.scheme?.lowercased() == "http" {
            guard isPrivateHost(host) else { throw Problem.publicHTTP }
            guard origin(url) == approvedHTTPOrigin else { throw Problem.approvalRequired }
        }
        return url
    }

    static func isPrivateHost(_ raw: String) -> Bool {
        let host = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            let n = UInt32(bigEndian: v4.s_addr)
            return n >> 24 == 10 || n >> 24 == 127 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8 || n >> 22 == 0x191
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            return withUnsafeBytes(of: v6) { bytes in
                (bytes[0] & 0xfe) == 0xfc || (bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1)
            }
        }
        if host.hasSuffix(".ts.net") || host.hasSuffix(".local") { return true }
        // URL loaders can interpret a single hexadecimal number as a public IPv4 address.
        if host.hasPrefix("0x"), host.dropFirst(2).allSatisfy(\.isHexDigit) { return false }
        return !host.isEmpty && host.contains(where: { $0.isLetter }) && host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// An HTTP claim must keep the approved origin; an HTTPS claim must never return HTTP credentials.
    static func acceptsReply(_ reply: URL, from requested: URL) -> Bool {
        guard reply.host()?.lowercased() == requested.host()?.lowercased() else { return false }
        if requested.scheme?.lowercased() == "https" { return reply.scheme?.lowercased() == "https" }
        return origin(reply) == origin(requested)
    }
}

/// Authenticated requests never forward bodies or service headers to another origin or downgrade TLS.
final class ServerRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = ServerRedirectGuard()
    static func allows(from: URL, to: URL) -> Bool {
        to.user == nil && to.password == nil && ServerAddress.origin(from) == ServerAddress.origin(to)
    }
    static func blockedDestination(_ response: HTTPURLResponse, for request: URLRequest) -> URL? {
        guard (300..<400).contains(response.statusCode), let asked = request.url,
              let location = response.value(forHTTPHeaderField: "Location"),
              let destination = URL(string: location, relativeTo: asked)?.absoluteURL,
              !allows(from: asked, to: destination) else { return nil }
        return destination
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let from = response.url, let to = request.url, Self.allows(from: from, to: to) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

enum ServerTransport {
    static let session = URLSession(configuration: .default, delegate: ServerRedirectGuard.shared, delegateQueue: nil)
}
