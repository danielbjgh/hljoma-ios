import Foundation
import CryptoKit
import Security

struct Keys: Codable {
    var token = ""
    var host = ""
    var access = ""
    var secret = ""
    var acr: Bool {
        !access.isEmpty && !secret.isEmpty &&
        host.range(of: #"^identify-[a-z0-9-]+\.acrcloud\.com$"#, options: .regularExpression) != nil
    }
    var audd: String { token.isEmpty && !acr ? "test" : token }
    var providers: String {
        [audd.isEmpty ? "" : (audd == "test" ? "AudD (prufa)" : "AudD"), acr ? "ACRCloud" : ""]
            .filter { !$0.isEmpty }.joined(separator: " og ")
    }
    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Hljoma", kSecAttrAccount as String: "providers"]
    }
    static func load() -> Keys {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let keys = try? JSONDecoder().decode(Keys.self, from: data) else { return Keys() }
        return keys
    }
    func save() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let fields: [String:Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let result = SecItemUpdate(Self.query as CFDictionary, fields as CFDictionary)
        if result == errSecItemNotFound {
            return SecItemAdd(Self.query.merging(fields) { _,new in new } as CFDictionary, nil) == errSecSuccess
        }
        return result == errSecSuccess
    }
}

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

    static func recognize(_ audio: Data, keys: Keys, acr: Bool) async throws -> Song? {
        let boundary = UUID().uuidString
        var fields = ["api_token":keys.audd]
        var url = "https://api.audd.io/"
        if acr {
            guard keys.acr else { throw URLError(.badURL) }
            let time = String(Int(Date().timeIntervalSince1970))
            let message = ["POST","/v1/identify",keys.access,"audio","1",time].joined(separator:"\n")
            let signature = HMAC<Insecure.SHA1>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(keys.secret.utf8)))
            fields = ["timestamp":time,"signature":Data(signature).base64EncodedString(),"signature_version":"1",
                      "access_key":keys.access,"data_type":"audio","sample_bytes":String(audio.count)]
            url = "https://\(keys.host)/v1/identify"
        }
        guard let endpoint = URL(string:url) else { throw URLError(.badURL) }
        var req = URLRequest(url:endpoint, timeoutInterval:15)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField:"Content-Type")
        var body = Data()
        func write(_ s: String) { body.append(Data(s.utf8)) }
        for (k,v) in fields {
            write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        let name = acr ? "sample" : "file"
        write("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"clip.wav\"\r\nContent-Type: audio/wav\r\n\r\n")
        body.append(audio)
        write("\r\n--\(boundary)--\r\n")
        req.httpBody = body
        let json = try await request(req)
        let record: JSON
        if acr {
            let code = (json["status"] as? JSON)?["code"] as? Int
            if code == 1001 { return nil }
            guard code == 0, let r = (json["metadata"] as? JSON)?.items("music").first else { throw URLError(.cannotParseResponse) }
            record = r
        } else {
            if (json["error"] as? JSON)?["error_code"] as? Int == 300 { return nil }
            guard json.str("status") == "success" else { throw URLError(.badServerResponse) }
            if json["result"] is NSNull { return nil }
            guard let r = json["result"] as? JSON else { throw URLError(.cannotParseResponse) }
            record = r
        }
        let artist = acr ? record.items("artists").map { $0.str("name") }.joined(separator:", ") : record.str("artist")
        let album = (record["album"] as? JSON)?.str("name") ?? record.str("album")
        guard !artist.isEmpty, !record.str("title").isEmpty else { throw URLError(.cannotParseResponse) }
        return Song(title:record.str("title"), artist:artist, album:album,
                    year:String(record.str("release_date").prefix(4)), sources:[acr ? "ACRCloud":"AudD"])
    }

    static func search(_ data: Data, keys: Keys) async -> ([Song],[String]) {
        await withTaskGroup(of: (String,Song?,Bool).self) { group in
            for acr in [false,true] where acr ? keys.acr : !keys.audd.isEmpty {
                group.addTask {
                    let name = acr ? "ACRCloud" : "AudD"
                    do { return (name,try await recognize(data,keys:keys,acr:acr),false) }
                    catch { return (name,nil,true) }
                }
            }
            var tracks = [Song](), failed = [String]()
            for await (name,song,error) in group {
                if error { failed.append(name) }
                if let song {
                    if let i = tracks.firstIndex(where: { $0.matches(song) }) { tracks[i].supplement(song) }
                    else { tracks.append(song) }
                }
            }
            return (tracks,failed)
        }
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
