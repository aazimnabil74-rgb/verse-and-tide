import Foundation

struct LyricLine: Identifiable, Equatable, Sendable {
    let id: Int
    let time: Double
    let text: String
}

enum LyricsResult: Equatable, Sendable {
    case synced([LyricLine])
    case plain([String])
    case instrumental
    case notFound
}

/// Fetches time-synced lyrics from LRCLIB (https://lrclib.net), a free, open lyrics API. No key needed.
actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: LyricsResult] = [:]

    private struct Record: Decodable {
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?

        var result: LyricsResult? {
            if let s = syncedLyrics, !s.isEmpty {
                let lines = LRC.parse(s)
                if !lines.isEmpty { return .synced(lines) }
            }
            if let p = plainLyrics, !p.isEmpty {
                return .plain(p.components(separatedBy: .newlines))
            }
            if instrumental == true { return .instrumental }
            return nil
        }
    }

    func lyrics(for track: Track) async -> LyricsResult {
        if let cached = cache[track.id] { return cached }

        var result = await exactMatch(track)
        if result == nil { result = await search(track, title: track.title) }
        let cleaned = Self.clean(track.title)
        if result == nil, cleaned != track.title { result = await search(track, title: cleaned) }

        let final = result ?? .notFound
        cache[track.id] = final
        return final
    }

    private func exactMatch(_ t: Track) async -> LyricsResult? {
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [
            .init(name: "track_name", value: t.title),
            .init(name: "artist_name", value: t.artist),
            .init(name: "album_name", value: t.album),
            .init(name: "duration", value: String(Int(t.duration.rounded())))
        ]
        let record: Record? = await fetch(c.url!)
        return record?.result
    }

    private func search(_ t: Track, title: String) async -> LyricsResult? {
        var c = URLComponents(string: "https://lrclib.net/api/search")!
        c.queryItems = [
            .init(name: "track_name", value: title),
            .init(name: "artist_name", value: t.artist)
        ]
        guard let records: [Record] = await fetch(c.url!), !records.isEmpty else { return nil }

        // Prefer results whose length matches the song (within 4s), synced first.
        let close = records.filter { abs(($0.duration ?? t.duration) - t.duration) < 4 }
        let pool = close.isEmpty ? records : close
        if let synced = pool.first(where: { !($0.syncedLyrics ?? "").isEmpty }) { return synced.result }
        return pool.lazy.compactMap(\.result).first
    }

    private func fetch<T: Decodable>(_ url: URL) async -> T? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Verse/1.0 (macOS lyrics viewer)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// "Song (feat. X) - Remastered 2011" -> "Song"
    static func clean(_ title: String) -> String {
        var t = title
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with)\.?[^\)\]]*[\)\]]"#,
                                   with: "", options: [.regularExpression, .caseInsensitive])
        return t.trimmingCharacters(in: .whitespaces)
    }
}

enum LRC {
    private static let regex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)

    static func parse(_ text: String) -> [LyricLine] {
        var entries: [(Double, String)] = []
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let lyric = ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                let minutes = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                entries.append((minutes * 60 + seconds, lyric))
            }
        }
        return entries
            .sorted { $0.0 < $1.0 }
            .enumerated()
            .map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}
