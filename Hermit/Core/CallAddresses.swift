import Foundation

/// Makes a call reachable on mobile networks that only carry IPv6.
///
/// The call service answers with IPv4 addresses. Many mobile networks have no IPv4 of their own and
/// reach it through a translator, at an IPv6 address made from the IPv4 one. Web requests get that
/// address for free, but a call is given bare addresses, so each one is offered a second time in the
/// form such a network can reach. On any other network nothing is added.
enum CallAddresses {
    /// The answer with an IPv6 twin after each IPv4 candidate that `translate` has one for.
    static func widened(_ sdp: String, translate: (String) -> String?) -> String {
        let ending = sdp.contains("\r\n") ? "\r\n" : "\n"
        var known: [String: String?] = [:]
        var lines: [String] = []
        for line in sdp.components(separatedBy: ending) {
            lines.append(line)
            guard line.hasPrefix("a=candidate:") else { continue }
            var parts = line.components(separatedBy: " ")
            guard parts.count >= 8, isIPv4(parts[4]) else { continue }
            let address = parts[4]
            if known[address] == nil { known[address] = translate(address) }
            guard let twin = known[address] ?? nil else { continue }
            // A candidate's first field names where it came from, so the twin needs its own.
            parts[0] += "6"
            parts[4] = twin
            lines.append(parts.joined(separator: " "))
        }
        return lines.joined(separator: ending)
    }

    /// The IPv6 address this network reaches an IPv4 one through, or nil when it reaches it directly.
    static func translated(_ address: String) -> String? {
        if let direct = resolve(address, family: AF_UNSPEC).first(where: { $0.contains(":") }) { return direct }
        guard let prefix = translatorPrefix(), let bytes = ipv4Bytes(address) else { return nil }
        return text(prefix + bytes)
    }

    /// Networks with a translator answer for this name, with a known IPv4 address in the last four bytes.
    private static func translatorPrefix() -> [UInt8]? {
        for found in resolve("ipv4only.arpa", family: AF_INET6) {
            var raw = in6_addr()
            guard inet_pton(AF_INET6, found, &raw) == 1 else { continue }
            let bytes = withUnsafeBytes(of: raw) { Array($0) }
            if Array(bytes[12...]) == [192, 0, 0, 170] || Array(bytes[12...]) == [192, 0, 0, 171] { return Array(bytes[..<12]) }
        }
        return nil
    }

    private static func resolve(_ name: String, family: Int32) -> [String] {
        var hints = addrinfo()
        hints.ai_family = family
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_flags = AI_DEFAULT
        var first: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &first) == 0 else { return [] }
        defer { freeaddrinfo(first) }
        var found: [String] = []
        var next = first
        while let entry = next {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(entry.pointee.ai_addr, entry.pointee.ai_addrlen, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                // A link's name after "%" belongs to this device, not to the address.
                found.append(String(cString: host).components(separatedBy: "%")[0])
            }
            next = entry.pointee.ai_next
        }
        return found
    }

    private static func isIPv4(_ text: String) -> Bool { ipv4Bytes(text) != nil }

    private static func ipv4Bytes(_ text: String) -> [UInt8]? {
        var raw = in_addr()
        guard inet_pton(AF_INET, text, &raw) == 1 else { return nil }
        return withUnsafeBytes(of: raw) { Array($0) }
    }

    private static func text(_ bytes: [UInt8]) -> String? {
        guard bytes.count == 16 else { return nil }
        var raw = in6_addr()
        withUnsafeMutableBytes(of: &raw) { $0.copyBytes(from: bytes) }
        var out = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &raw, &out, socklen_t(out.count)) != nil else { return nil }
        return String(cString: out)
    }
}
