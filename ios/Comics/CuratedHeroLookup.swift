import Foundation

func khCuratedHeroForGroup(_ name: String, heroes: [String]) -> String? {
    func key(_ n: String) -> String {
        let lowered = n.lowercased().replacingOccurrences(of: "\u{2026}", with: "...")
        return String(lowered.filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }
    let k = key(name)
    guard !k.isEmpty else { return nil }
    return heroes.sorted().first { key($0) == k }
}

