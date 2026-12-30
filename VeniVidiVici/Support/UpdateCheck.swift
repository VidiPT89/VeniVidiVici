import Foundation

/// Asks GitHub, only when the owner presses the button, whether a newer version was published.
enum UpdateCheck {
    static let page = URL(string: "https://github.com/VidiPT89/VeniVidiVici/releases/latest")!
    static let project = URL(string: "https://github.com/VidiPT89/VeniVidiVici")!
    private static let latest = URL(string: "https://api.github.com/repos/VidiPT89/VeniVidiVici/releases/latest")!

    enum Outcome: Equatable {
        case upToDate
        case newer(String)
        case failed
    }

    static func run(current: String) async -> Outcome {
        var request = URLRequest(url: latest)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request), let version = parseVersion(data) else {
            return .failed
        }
        return isNewer(version, than: current) ? .newer(version) : .upToDate
    }

    /// The version in GitHub's answer, without the "v" of the tag.
    static func parseVersion(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return version.isEmpty ? nil : version
    }

    /// Compares versions number by number, so 1.10.0 comes after 1.9.2.
    static func isNewer(_ version: String, than current: String) -> Bool {
        let left = version.split(separator: ".").map { Int($0) ?? 0 }
        let right = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
