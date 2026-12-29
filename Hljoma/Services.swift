import Foundation

struct Song: Identifiable, Codable {
    var id = UUID()
    var title: String
    var artist: String
    var album: String
    var year: String
    var sources: [String]
    func matches(_ other: Song) -> Bool {
        title.lowercased() == other.title.lowercased() && artist.lowercased() == other.artist.lowercased()
    }
    mutating func supplement(_ other: Song) {
        if album.isEmpty { album = other.album }
        if year.isEmpty && album.lowercased() == other.album.lowercased() { year = other.year }
        sources += other.sources
    }
}

typealias JSON = [String: Any]
private extension Dictionary where Key == String, Value == Any {
    func str(_ name: String) -> String { (self[name] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    func items(_ name: String) -> [JSON] { self[name] as? [JSON] ?? [] }
}

enum Lookup {
    static func request(_ request: URLRequest) async throws -> JSON {
        let (data,response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? JSON else { throw URLError(.badServerResponse) }
        return json
    }

    static func enrich(_ song: Song) async throws -> Song {
        var track = song
        var parts = URLComponents(string:"https://musicbrainz.org/ws/2/recording/")!
        func quote(_ s:String) -> String {
            "\"" + s.replacingOccurrences(of:"\\",with:" ").replacingOccurrences(of:"\"",with:" ") + "\""
        }
        let q = "recording:" + quote(song.title) + " AND artist:" + quote(song.artist)
        parts.queryItems = [.init(name:"fmt",value:"json"),.init(name:"limit",value:"8"),.init(name:"query",value:q)]
        guard let url = parts.url else { return track }
        var req = URLRequest(url:url,timeoutInterval:6)
        req.setValue("Hljoma/1.0 (https://github.com/danielbjgh/hljoma-ios)",forHTTPHeaderField:"User-Agent")
        let json = try await request(req)
        for r in json.items("recordings") {
            let artist = r.items("artist-credit").map { $0.str("name") + ($0["joinphrase"] as? String ?? "") }.joined()
            let releases = r.items("releases").filter {
                $0.str("status") == "Official" && (song.album.isEmpty || song.album.lowercased() == $0.str("title").lowercased())
            }
            let album = releases.first { ($0["release-group"] as? JSON)?.str("primary-type") == "Album" } ?? releases.first
            let match = Song(title:r.str("title"),artist:artist,album:album?.str("title") ?? "",
                             year:String((album?.str("date") ?? "").prefix(4)),sources:["MusicBrainz"])
            if song.matches(match) { track.supplement(match); break }
        }
        return track
    }
}


enum Station: String, CaseIterable, Identifiable {
    case techno = "TechnoBase.FM"
    case hard = "HardBase.FM"
    case trance = "TranceBase.FM"
    case three = "NPO 3FM"
    case two = "NPO Radio 2"
    var id: String { rawValue }
    var dutch: Bool { self == .three || self == .two }
    var label: String { (dutch ? "🇳🇱 " : "🇩🇪 ") + rawValue }
    var url: URL {
        if dutch { return URL(string:self == .three ? "https://www.npo3fm.nl/api/tracks" : "https://www.nporadio2.nl/api/tracks")! }
        return URL(string:"https://www." + rawValue.lowercased() + "/trackliste")!
    }
    func latest() async throws -> [Spin] {
        var req = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        req.setValue("Hljoma/1.0 (https://github.com/danielbjgh/hljoma-ios)",forHTTPHeaderField:"User-Agent")
        let (data,response) = try await URLSession.shared.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parse(data)
    }
    func parse(_ data:Data) throws -> [Spin] {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.timeZone = TimeZone(identifier:dutch ? "Europe/Amsterdam":"Europe/Berlin")
        fmt.dateFormat = dutch ? "yyyy-MM-dd'T'HH:mm:ss" : "dd.MM.yy HH:mm"
        var rows = [Spin]()
        if dutch {
            let json = try JSONSerialization.jsonObject(with:data) as? JSON
            for r in json?.items("data") ?? [] {
                guard let start = fmt.date(from:String(r.str("startdatetime").prefix(19))) else { continue }
                let title = r.str("title").replacingOccurrences(of:#"^#\d+:\s*"#,with:"",options:.regularExpression)
                guard !title.isEmpty else { continue }
                let end = fmt.date(from:String(r.str("enddatetime").prefix(19)))
                rows.append(Spin(start:start,end:end,song:Song(title:title,artist:r.str("artist"),album:"",year:"",sources:[rawValue])))
            }
        } else {
            let html = String(decoding:data,as:UTF8.self)
            guard let playlist = html.components(separatedBy:"id=\"playlist\"").dropFirst().first else { throw URLError(.cannotParseResponse) }
            for row in playlist.components(separatedBy:"itemprop=\"itemListElement\"").dropFirst().prefix(12) {
                guard let date = row.group(#"class="date">\s*([0-9.]+)"#),
                      let time = row.group(#"class="time">\s*(\d\d?:\d\d)"#),
                      let start = fmt.date(from:date+" "+time),
                      let raw = row.group(#"<h2[^>]*class="title"[^>]*>([\s\S]*?)</h2>"#) else { continue }
                let text = raw.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
                    .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
                    .trimmingCharacters(in:.whitespacesAndNewlines).unescaped
                guard !text.isEmpty else { continue }
                let split = text.components(separatedBy:" - ")
                let artist = split.count > 1 ? split[0] : ""
                let title = artist.isEmpty ? text : split.dropFirst().joined(separator:" - ")
                rows.append(Spin(start:start,end:nil,song:Song(title:title,artist:artist,album:"",year:"",sources:[rawValue])))
            }
        }
        let past = rows.filter { $0.start <= Date() }.sorted { $0.start > $1.start }
        guard !past.isEmpty else { throw URLError(.cannotParseResponse) }
        return Array(past.prefix(6))
    }
}
struct Spin: Identifiable {
    let start: Date
    let end: Date?
    let song: Song
    var id: UUID { song.id }
    var recent: Bool { (end ?? start.addingTimeInterval(600)) > Date() }
}
private extension String {
    func group(_ pattern:String) -> String? {
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let m = regex.firstMatch(in:self,range:NSRange(startIndex...,in:self)),
              let r = Range(m.range(at:1),in:self) else { return nil }
        return String(self[r])
    }
    var unescaped: String {
        var s = self
        for (a,b) in [("&quot;","\""),("&#039;","'"),("&#39;","'"),("&apos;","'"),("&nbsp;"," "),("&amp;","&")] {
            s = s.replacingOccurrences(of:a,with:b)
        }
        return s
    }
}
