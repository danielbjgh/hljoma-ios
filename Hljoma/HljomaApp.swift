import WebKit
import MediaPlayer
import SafariServices
import UniformTypeIdentifiers
import SwiftUI
import AVFoundation
import ShazamKit

@main
struct HljomaApp: App {
    var body: some Scene {
        WindowGroup { Home().preferredColorScheme(.dark) }
    }
}


@MainActor
final class Listener: ObservableObject {
    @Published var headline = "Hvaða lag er þetta?"
    @Published var note = ""
    @Published var busy = false
    @Published var results: [Song] = []
    @Published var history = (try? JSONDecoder().decode([Song].self, from: UserDefaults.standard.data(forKey:"songs") ?? Data())) ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(history),forKey:"songs") }
    }
    private var job: Task<Void,Never>?
    private var session: SHManagedSession?
    func cancel() {
        job?.cancel()
        session?.cancel()
    }
    func listen() {
        if busy { cancel(); return }
        busy = true
        results = []
        headline = "Tengist hljóðnema…"
        note = ""
        job = Task {
            defer { session?.cancel(); session = nil; busy = false; job = nil }
            guard await AVAudioApplication.requestRecordPermission() else {
                headline = "Aðgang vantar"
                note = "Leyfðu Hljóma að nota hljóðnemann í stillingum iOS."
                return
            }
            guard !Task.isCancelled else { headline = "Hvaða lag er þetta?"; return }
            let audio = AVAudioSession.sharedInstance()
            do {
                try audio.setCategory(.playAndRecord, mode:.default, options:[.mixWithOthers,.defaultToSpeaker])
                try audio.setActive(true)
            } catch {
                headline = "Hljóðnemi óaðgengilegur"
                note = "Athugaðu hljóðnemann og reyndu aftur."
                return
            }
            let live = SHManagedSession()
            session = live
            headline = "Hlusta…"
            let timeout = Task {
                do { try await Task.sleep(for:.seconds(22)) } catch { return }
                live.cancel()
            }
            let result = await live.result()
            timeout.cancel()
            live.cancel()
            try? audio.setActive(false,options:.notifyOthersOnDeactivation)
            guard !Task.isCancelled else { headline = "Hvaða lag er þetta?"; return }
            switch result {
            case .match(let match):
                guard let item = match.mediaItems.first, let title = item.title else {
                    headline = "Ekkert lag fannst"; return
                }
                headline = "Sæki upplýsingar…"
                var track = Song(title:title,artist:item.artist ?? "",album:"",year:"",sources:["ShazamKit"])
                do { track = try await Lookup.enrich(track) }
                catch { note = "Ekki náðist í MusicBrainz." }
                guard !Task.isCancelled else { headline = "Hvaða lag er þetta?"; return }
                results = [track]
                history = Array(([track] + history).prefix(30))
                headline = "Lag fannst"
            case .noMatch:
                headline = "Ekkert lag fannst"
                note = "Reyndu aftur eða skoðaðu lagalista stöðvarinnar í Útvarpi."
            case .error:
                headline = "Leitin mistókst"
                note = "Athugaðu nettenginguna eða skoðaðu Útvarp."
            @unknown default:
                headline = "Reyndu aftur"
            }
        }
    }
}

private let coral = Color(red:1,green:0.52,blue:0.43)
private let sunset = LinearGradient(colors:[Color(red:1,green:0.71,blue:0.45),coral,.pink],startPoint:.topLeading,endPoint:.bottomTrailing)

struct Home: View {
    @StateObject private var model = Listener()
    @State private var settings = false
    @State private var history = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            RadialGradient(colors:[Color(red:0.25,green:0.1,blue:0.22),Color(red:0.07,green:0.055,blue:0.12)],
                           center:.center,startRadius:0,endRadius:350).ignoresSafeArea()
            VStack(spacing:12) {
                HStack {
                    HStack(spacing:3) {
                        ForEach(0..<3) { i in Capsule().fill(sunset).frame(width:6,height:i == 1 ? 32:16) }
                    }.rotationEffect(.degrees(24)).padding(.trailing,4)
                    Text("Hljóma").font(.title2.bold())
                    Spacer()
                    Button { settings = true } label: { Label("Útvarp",systemImage:"radio") }.disabled(model.busy)
                }.padding(.horizontal,24)
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing:18) {
                            Text(model.headline).font(.largeTitle.bold()).multilineTextAlignment(.center).padding(.horizontal)
                            if model.busy { ProgressView() }
                            ForEach(model.results) { song in SongCard(song:song).padding(.horizontal) }
                            if !model.note.isEmpty { Text(model.note).multilineTextAlignment(.center).padding(.horizontal) }
                            listenButton
                            Text("ShazamKit · MusicBrainz · iTunes DE og NL")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                        }.frame(maxWidth:.infinity).frame(minHeight:geo.size.height)
                    }
                }
                Button { settings = true } label: {
                    Label("Útvarp · Bein hlustun",systemImage:"waveform")
                }.disabled(model.busy)
                Button { history = true } label: {
                    Label("Ferill (\(model.history.count))", systemImage:"clock.arrow.circlepath")
                }.buttonStyle(.bordered).disabled(model.busy).padding(.bottom,8)
            }
        }
        .tint(coral)
        .onChange(of:phase) { _,new in if new == .background { model.cancel() } }
        .sheet(isPresented:$settings) { RadioView(model:model) }
        .sheet(isPresented:$history) {
            NavigationStack {
                List {
                    if model.history.isEmpty { Text("Hér birtast lög sem Hljóma finnur.") }
                    ForEach(model.history) { song in SongCard(song:song) }
                    if !model.history.isEmpty { Button("Hreinsa feril",role:.destructive) { model.history = [] } }
                }.navigationTitle("Ferill").toolbar { Button("Loka") { history = false } }
            }
        }
    }
    private var listenButton: some View {
        ZStack {
            Canvas { context,size in
                var path = Path()
                for x in stride(from:0.0,to:Double(size.width),by:6.0) {
                    let distance = abs(x - Double(size.width)/2)
                    if distance < 104 { continue }
                    let h = 3 + 32 * abs(sin(x*0.14) * cos(x*0.05))
                    path.move(to:CGPoint(x:x,y:Double(size.height)/2-h))
                    path.addLine(to:CGPoint(x:x,y:Double(size.height)/2+h))
                }
                context.stroke(path,with:.color(coral.opacity(0.7)),style:StrokeStyle(lineWidth:3,lineCap:.round))
            }.allowsHitTesting(false)
            ForEach([195,230,270],id:\.self) { d in
                Circle().stroke(coral.opacity(0.16)).frame(width:CGFloat(d),height:CGFloat(d))
            }
            Button { model.listen() } label: {
                VStack(spacing:12) {
                    Image(systemName:model.busy ? "stop.fill":"mic").font(.system(size:44))
                    Text(model.busy ? "Hætta við":"Hlusta").bold()
                }.foregroundStyle(.white).frame(width:170,height:170)
                    .background(Circle().fill(sunset).shadow(color:.pink.opacity(0.38),radius:24))
                    .contentShape(Circle())
            }.buttonStyle(.plain)
        }.frame(height:280)
    }
}

struct SongCard: View {
    let song: Song
    @State private var playing = false
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text(song.title).font(.title2.bold())
            Text(song.artist).foregroundStyle(coral).font(.headline)
            Text((song.album.isEmpty ? "Óþekkt plata" : song.album) + " · " + (song.year.isEmpty ? "Óþekkt ár" : song.year))
            Text(song.sources.joined(separator:" / ")).foregroundStyle(.secondary).font(.footnote)
            Button { playing = true } label: {
                Label("Spila úr safninu mínu",systemImage:"play.circle.fill")
            }.buttonStyle(.bordered).tint(coral)
            .sheet(isPresented:$playing) { LibraryView(song:song).presentationDetents([.medium,.large]) }
            HStack {
                search("Vefleit","https://www.google.com/search","q")
                search("YouTube","https://www.youtube.com/results","search_query")
            }.buttonStyle(.borderless)
        }.frame(maxWidth:.infinity,alignment:.leading).padding().background(.thinMaterial,in:RoundedRectangle(cornerRadius:18))
    }
    @ViewBuilder func search(_ label:String,_ base:String,_ key:String) -> some View {
        if let url = URL(string:base)?.appending(queryItems:[URLQueryItem(name:key,value:song.artist+" "+song.title)]) {
            Link(label,destination:url)
        }
    }
}


struct RadioView: View {
    @ObservedObject var model: Listener
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("station") private var station = Station.techno
    @State private var spins = [Spin]()
    @State private var issue = ""
    @State private var fetching = false
    @State private var refresh = UUID()
    @State private var selection: Song?
    @State private var player = false
    @State private var directory = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Picker("Stöð",selection:$station) {
                        ForEach(Station.allCases) { st in Text(st.label).tag(st) }
                    }.pickerStyle(.menu).buttonStyle(.bordered)
                    Button { player = true } label: {
                        Label("Hlusta á " + station.rawValue,systemImage:"play.fill")
                            .font(.headline).frame(maxWidth:.infinity).padding(.vertical,9)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Button { directory = true } label: {
                        Label("Fleiri stöðvar í Þýskalandi og Hollandi",systemImage:"magnifyingglass")
                    }
                    if !issue.isEmpty { Text(issue).foregroundStyle(.secondary) }
                    if spins.isEmpty && fetching { ProgressView("Sæki lagalista…") }
                    if let first = spins.first {
                        Text(first.recent ? "Núna samkvæmt stöðinni" : "Síðasta skráða lag · eldri gögn")
                            .font(.headline).foregroundStyle(coral)
                        Text(first.start,format:.dateTime.day().month().hour().minute())
                        SongCard(song:first.song)
                        Button("Skoða lag og útgáfu") { selection = first.song }
                        if spins.count > 1 { Text("Áður í spilun").font(.headline) }
                        ForEach(spins.dropFirst()) { spin in
                            Button { selection = spin.song } label: {
                                HStack {
                                    Text(spin.start,style:.time).font(.caption.monospacedDigit())
                                    VStack(alignment:.leading) {
                                        Text(spin.song.title).foregroundStyle(.primary).bold()
                                        Text(spin.song.artist).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName:"chevron.right")
                                }
                            }.buttonStyle(.plain)
                            Divider()
                        }
                    }
                    Text("Stöðin birtir lagalistann. Tímar miðast við tækið þitt. Upplýsingar geta tafist, sérstaklega í beinum DJ-settum. Notaðu Hlusta til að greina hljóðið sjálft.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }
            .navigationTitle("Útvarp")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Loka") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button { refresh = UUID() } label: { Label("Endurhlaða",systemImage:"arrow.clockwise") }
                }
            }
            .onChange(of:station) { _,_ in spins.removeAll(); issue = "" }
            .sheet(isPresented:$directory) { DirectoryView() }
            .fullScreenCover(isPresented:$player) {
                BroadcastView(station:station, spins:$spins, issue:$issue)
            }
            .task(id:station.rawValue + refresh.uuidString + String(phase == .active) + String(player)) {
                guard phase == .active && !player else { return }
                let choice = station
                spins = []; issue = ""
                while !Task.isCancelled {
                    fetching = true
                    do {
                        let data = try await choice.latest()
                        guard !Task.isCancelled else { return }
                        spins = data; issue = ""
                    } catch {
                        guard !Task.isCancelled else { return }
                        issue = "Ekki tókst að uppfæra lagalista. Reyndu aftur."
                    }
                    fetching = false
                    do { try await Task.sleep(for:.seconds(20)) } catch { return }
                }
            }
            .sheet(item:$selection) { song in
                RadioDetail(model:model,song:song).presentationDetents([.medium,.large])
            }
        }.tint(coral)
    }
}
struct RadioDetail: View {
    @ObservedObject var model: Listener
    @State var song: Song
    @State private var loading = true
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(spacing:18) {
                Button("Loka") { dismiss() }
                SongCard(song:song)
                if loading { ProgressView() }
                Button("Vista í ferli") {
                    model.history = Array(([song] + model.history.filter { $0.id != song.id }).prefix(30))
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(loading)
            }.padding()
        }.task {
            if !song.artist.isEmpty, let result = try? await Lookup.enrich(song) { song = result }
            loading = false
        }
    }
}


struct BroadcastView: View {
    let station: Station
    @Binding var spins: [Spin]
    @Binding var issue: String
    @Environment(\.dismiss) private var dismiss
    @State private var reload = UUID()
    @State private var failed = false
    @State private var loading = true
    @State private var own = [Spin]()
    @State private var stale = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Text(station.label).bold()
                Spacer()
                Button { failed = false; loading = true; reload = UUID() } label: {
                    Label("Endurhlaða",systemImage:"arrow.clockwise").labelStyle(.iconOnly)
                }.padding(.trailing,8)
                Button("Loka") { dismiss() }
            }.padding(.horizontal)
            VStack(alignment:.leading,spacing:5) {
                if let spin = own.first ?? spins.first {
                    HStack {
                        Image(systemName:"waveform")
                        Text(spin.recent && !stale && issue.isEmpty ? "Nú á lagalista" : "Síðast skráð")
                        Spacer()
                        Text(spin.start,style:.time)
                    }.font(.caption.bold()).foregroundStyle(coral)
                    Text(spin.song.title).font(.title3.bold()).lineLimit(2)
                    if !spin.song.artist.isEmpty { Text(spin.song.artist).lineLimit(1) }
                } else {
                    Text(stale ? "Lagaupplýsingar vantar" : "Sæki lagaupplýsingar…")
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding()
                .background(coral.opacity(0.12),in:RoundedRectangle(cornerRadius:16)).padding(.horizontal)
            Text(station.dutch ? "Ýttu á spilunarhnapp stöðvarinnar eða „Luister live“." : "Ýttu á ▶ í spilara stöðvarinnar.")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            if loading { ProgressView() }
            if failed {
                ContentUnavailableView("Spilarinn svarar ekki",systemImage:"radio",description:Text("Athugaðu tenginguna og ýttu á endurhlaða."))
            } else {
                StationPage(url:station.playerPage,failed:$failed,loading:$loading).id(reload)
            }
        }
        .padding(.top,8).tint(coral).background(Color(red:0.08,green:0.06,blue:0.12))
        .task(id:phase == .active) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                do {
                    let list = try await station.latest()
                    try Task.checkCancellation()
                    own = list; spins = list; stale = false; issue = ""
                } catch {
                    guard !Task.isCancelled else { return }
                    stale = true; issue = "Ekki tókst að uppfæra lagalistann."
                }
                do { try await Task.sleep(for:.seconds(15)) } catch { return }
            }
        }
    }
}

struct StationPage: UIViewRepresentable {
    let url: URL
    @Binding var failed: Bool
    @Binding var loading: Bool
    final class Delegate: NSObject, WKNavigationDelegate, WKUIDelegate {
        let owner: StationPage
        init(_ owner:StationPage) { self.owner = owner }
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { owner.loading = false }
        func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.loading = false; owner.failed = true }
        }
        func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) {
            if (error as NSError).code != NSURLErrorCancelled { owner.loading = false; owner.failed = true }
        }
        func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { owner.loading = false; owner.failed = true }
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,
                     decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            guard action.targetFrame?.isMainFrame == true else { decisionHandler(.allow); return }
            guard let link = action.request.url,link.scheme == "https",link.host == owner.url.host else {
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
        func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,
                     for action:WKNavigationAction,windowFeatures:WKWindowFeatures) -> WKWebView? {
            if action.targetFrame == nil, action.request.url?.host == owner.url.host { webView.load(action.request) }
            return nil
        }
    }
    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeUIView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url:url,timeoutInterval:25))
        return view
    }
    func updateUIView(_ uiView:WKWebView,context:Context) {}
    static func dismantleUIView(_ view:WKWebView,coordinator:Delegate) {
        view.navigationDelegate = nil; view.uiDelegate = nil
        view.pauseAllMediaPlayback(completionHandler:nil); view.stopLoading()
    }
}

struct DirectoryView: View {
    @State private var country = "DE"
    @State private var query = ""
    @State private var rows = [DirectoryEntry]()
    @State private var site: DirectoryEntry?
    @State private var status = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Picker("Land",selection:$country) {
                    Text("🇩🇪 Þýskaland").tag("DE")
                    Text("🇳🇱 Holland").tag("NL")
                }.pickerStyle(.segmented)
                Text("Radio Browser · Veldu stöð til að opna vefsíðu hennar í Hljóma. Lagaupplýsingar fara eftir stöð.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !status.isEmpty { Text(status) }
                ForEach(rows) { row in
                    Button { site = row } label: {
                        VStack(alignment:.leading) {
                            Text(row.name).bold()
                            Text(row.site.host ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }.navigationTitle("Stöðvar")
            .searchable(text:$query,prompt:"Leita eftir nafni")
            .toolbar { Button("Loka") { dismiss() } }
            .sheet(item:$site) { entry in StationBrowser(url:entry.site) }
            .task(id:country+query) {
                rows = []; status = "Leita…"
                do {
                    try await Task.sleep(for:.milliseconds(450))
                    let found = try await DirectoryEntry.find(country:country,term:query)
                    try Task.checkCancellation()
                    rows = found; status = rows.isEmpty ? "Engin stöð fannst." : ""
                } catch { if !Task.isCancelled { status = "Ekki náðist í stöðvaskrána." } }
            }
        }
    }
}
struct StationBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context:Context) -> SFSafariViewController { SFSafariViewController(url:url) }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
}


@MainActor
final class LibraryPlayer: ObservableObject {
    @Published var message = ""
    @Published var playing = false
    @Published var ready = false
    @Published var looking = false
    @Published var display = ""
    private var player: MPMusicPlayerController?
    private var audio: AVAudioPlayer?
    private var heldURL: URL?
    private var attempt: Task<Void,Never>?
    private var watchdog: Task<Void,Never>?

    private func normalized(_ value:String) -> String {
        value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .lowercased().filter { $0.isLetter || $0.isNumber }
    }
    func find(_ song:Song) {
        stop()
        looking = true
        message = "Leita í tónlistarsafninu…"
        attempt = Task {
            defer { looking = false }
            let permission = await withCheckedContinuation { continuation in
                MPMediaLibrary.requestAuthorization { result in continuation.resume(returning:result) }
            }
            guard !Task.isCancelled else { return }
            guard permission == .authorized else {
                message = "Leyfðu aðgang að tónlistarsafninu í stillingum eða veldu hljóðskrá."; return
            }
            let query = MPMediaQuery.songs()
            query.addFilterPredicate(MPMediaPropertyPredicate(value:song.title,forProperty:MPMediaItemPropertyTitle,comparisonType:.contains))
            let artist = normalized(song.artist)
            let title = normalized(song.title)
            let items = (query.items ?? []).filter { item in
                let other = normalized(item.artist ?? "")
                return !artist.isEmpty && !title.isEmpty && normalized(item.title ?? "") == title && other == artist
            }
            guard let match = items.first(where:{ $0.albumTitle == song.album }) ?? items.first else {
                message = "Lagið fannst ekki í safninu þínu. Þú getur valið eigin hljóðskrá."; return
            }
            let music = MPMusicPlayerController.applicationMusicPlayer
            player = music
            music.setQueue(with:MPMediaItemCollection(items:[match]))
            do {
                try await music.prepareToPlay()
                guard !Task.isCancelled else { return }
                display = match.title ?? song.title
                ready = true; message = ""; music.play(); playing = true
                watch()
            } catch { message = "Ekki tókst að spila lagið úr safninu. Prófaðu hljóðskrá." }
        }
    }
    func open(_ url:URL) {
        stop()
        if url.startAccessingSecurityScopedResource() { heldURL = url }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            let file = try AVAudioPlayer(contentsOf:url)
            audio = file
            guard file.play() else { throw URLError(.cannotOpenFile) }
            display = url.lastPathComponent
            message = ""; ready = true; playing = true; watch()
        } catch { stop(); message = "Ekki tókst að spila skrána." }
    }
    func toggle() {
        if playing { player?.pause(); audio?.pause(); playing = false }
        else {
            if let audio { playing = audio.play() }
            else { player?.play(); playing = true }
        }
    }
    func watch() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { return }
                guard let self else { return }
                self.playing = self.audio?.isPlaying ?? (self.player?.playbackState == .playing)
            }
        }
    }
    func stop() {
        attempt?.cancel(); watchdog?.cancel()
        player?.stop(); player = nil
        if let audio { audio.stop(); try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
        audio = nil
        heldURL?.stopAccessingSecurityScopedResource(); heldURL = nil
        ready = false; playing = false; looking = false; display = ""
    }
}

struct LibraryView: View {
    let song: Song
    @StateObject private var library = LibraryPlayer()
    @Environment(\.dismiss) private var dismiss
    @State private var picker = false
    var body: some View {
        ScrollView {
            VStack(spacing:17) {
                HStack { Spacer(); Button("Loka") { dismiss() } }
                Image(systemName:"music.note.list").font(.largeTitle).foregroundStyle(coral)
                Text(song.title).font(.title2.bold())
                Text(song.artist).foregroundStyle(.secondary)
                if library.looking { ProgressView() }
                if !library.message.isEmpty { Text(library.message).font(.callout) }
                if library.ready {
                    Text(library.display).font(.caption)
                    Button { library.toggle() } label: {
                        Label(library.playing ? "Gera hlé" : "Spila",systemImage:library.playing ? "pause.fill":"play.fill")
                    }.buttonStyle(.borderedProminent)
                } else {
                    Button("Finna og spila í tónlistarsafni") { library.find(song) }
                        .buttonStyle(.borderedProminent).disabled(library.looking)
                }
                Button("Velja eigin hljóðskrá") { picker = true }.disabled(library.looking)
                Text("Leitað er eftir titli og flytjanda í þínu eigin safni á tækinu.").font(.footnote).foregroundStyle(.secondary)
            }.multilineTextAlignment(.center).padding()
        }
        .fileImporter(isPresented:$picker,allowedContentTypes:[.audio]) { result in
            if case .success(let url) = result { library.open(url) }
        }
        .onDisappear { library.stop() }
        .tint(coral)
    }
}
