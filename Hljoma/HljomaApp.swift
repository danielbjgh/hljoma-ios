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
                            Text("ShazamKit greinir hljóðið · MusicBrainz bætir við upplýsingum")
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                        }.frame(maxWidth:.infinity).frame(minHeight:geo.size.height)
                    }
                }
                Button { settings = true } label: {
                    Label("TechnoBase.FM · Lagalisti",systemImage:"waveform")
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
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text(song.title).font(.title2.bold())
            Text(song.artist).foregroundStyle(coral).font(.headline)
            Text((song.album.isEmpty ? "Óþekkt plata" : song.album) + " · " + (song.year.isEmpty ? "Óþekkt ár" : song.year))
            Text(song.sources.joined(separator:" / ")).foregroundStyle(.secondary).font(.footnote)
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
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Picker("Stöð",selection:$station) {
                        ForEach(Station.allCases) { st in Text(st.label).tag(st) }
                    }.pickerStyle(.menu).buttonStyle(.bordered)
                    if !issue.isEmpty { Text(issue).foregroundStyle(.secondary) }
                    if spins.isEmpty && fetching { ProgressView("Sæki lagalista…") }
                    if let first = spins.first {
                        Text(first.recent ? "Nýjast á lagalista" : "Síðasta skráða lag · eldri gögn")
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
            .task(id:station.rawValue + refresh.uuidString + String(phase == .active)) {
                guard phase == .active else { return }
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
                    do { try await Task.sleep(for:.seconds(30)) } catch { return }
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
