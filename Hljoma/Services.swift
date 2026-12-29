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
        guard !song.artist.isEmpty else { return song }
        async let mb = try? musicBrainz(song)
        async let de = try? catalog(song, country:"DE")
        async let nl = try? catalog(song, country:"NL")
        var result = await mb ?? song
        for other in await [de,nl].compactMap({ $0 }) {
            if result.album.isEmpty || result.album.localizedCaseInsensitiveCompare(other.album) == .orderedSame {
                result.supplement(other)
            }
        }
        return result
    }
    static func catalog(_ song:Song, country:String) async throws -> Song? {
        var parts = URLComponents(string:"https://itunes.apple.com/search")!
        parts.queryItems = [.init(name:"term",value:song.artist+" "+song.title),
            .init(name:"country",value:country),.init(name:"entity",value:"song"),.init(name:"limit",value:"12")]
        guard let url = parts.url else { return nil }
        let json = try await request(URLRequest(url:url,timeoutInterval:5))
        for r in json.items("results") {
            let match = Song(title:r.str("trackName"),artist:r.str("artistName"),album:r.str("collectionName"),
                             year:String(r.str("releaseDate").prefix(4)),sources:["iTunes " + country])
            if song.matches(match) && !match.album.isEmpty { return match }
        }
        return nil
    }
    static func musicBrainz(_ song: Song) async throws -> Song {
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
    case house = "HouseTime.FM"
    case three = "NPO 3FM"
    case two = "NPO Radio 2"
    case one = "NPO Radio 1"
    case five = "NPO Radio 5"
    case classic = "NPO Klassiek"
    case fun = "FunX"
    var id: String { rawValue }
    var dutch: Bool { !rawValue.hasSuffix(".FM") }
    var homepage: String {
        "https://www." + rawValue.lowercased().replacingOccurrences(of:" ",with:"") + (dutch ? ".nl" : "")
    }
    var playerPage: URL { URL(string:homepage + (dutch ? "/" : "/webplayer"))! }
    var label: String { (dutch ? "🇳🇱 " : "🇩🇪 ") + rawValue }
    var url: URL {
        URL(string:homepage + (dutch ? "/api/tracks" : "/trackliste"))!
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
        return Array(past.prefix(12))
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


struct DirectoryEntry: Identifiable {
    let id: String
    let name: String
    let site: URL
    static func find(country:String, term:String) async throws -> [DirectoryEntry] {
        var lastError: Error = URLError(.cannotConnectToHost)
        for host in ["de1","de2","fi1"] {
            try Task.checkCancellation()
            var parts = URLComponents(string:"https://"+host+".api.radio-browser.info/json/stations/search")!
            parts.queryItems = [.init(name:"countrycode",value:country), .init(name:"name",value:term),
                                .init(name:"hidebroken",value:"true"),.init(name:"limit",value:"120"),
                                .init(name:"order",value:"clickcount"),.init(name:"reverse",value:"true")]
            guard let url = parts.url else { continue }
            var req = URLRequest(url:url,timeoutInterval:7)
            req.setValue("Hljoma/1.0 (https://github.com/danielbjgh/hljoma-ios)",forHTTPHeaderField:"User-Agent")
            do {
                let (data,response) = try await URLSession.shared.data(for:req)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                    let rows = try JSONSerialization.jsonObject(with:data) as? [JSON] else { throw URLError(.badServerResponse) }
                var seen = Set<String>()
                return rows.compactMap { row -> DirectoryEntry? in
                    let name = row.str("name")
                    guard !name.isEmpty, row.str("countrycode") == country,
                          let site = URL(string:row.str("homepage")), site.scheme == "https",
                          let host = site.host, host.contains("."), site.user == nil, site.password == nil,
                          seen.insert(name.lowercased()).inserted else { return nil }
                    return DirectoryEntry(id:name,name:name,site:site)
                }
            } catch { lastError = error }
        }
        throw lastError
    }
}
