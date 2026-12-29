import SwiftUI
import AVFoundation

@main
struct HljomaApp: App {
    var body: some Scene {
        WindowGroup { Home().preferredColorScheme(.dark) }
    }
}

enum CaptureFailure: Error { case denied, interrupted, quiet }

@MainActor
final class Listener: ObservableObject {
    @Published var keys = Keys.load()
    @Published var progress = 0.0
    @Published var headline = "Hvaða lag er þetta?"
    @Published var note = ""
    @Published var busy = false
    @Published var results: [Song] = []
    @Published var history = (try? JSONDecoder().decode([Song].self, from: UserDefaults.standard.data(forKey:"songs") ?? Data())) ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(history),forKey:"songs") }
    }
    private var job: Task<Void,Never>?
    func cancel() { job?.cancel() }

    private func capture() async throws -> Data {
        guard await AVAudioApplication.requestRecordPermission() else { throw CaptureFailure.denied }
        try Task.checkCancellation()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode:.measurement, options:[.mixWithOthers,.defaultToSpeaker])
        try session.setActive(true)
        defer { try? session.setActive(false,options:.notifyOthersOnDeactivation) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at:url) }
        let recorder = try AVAudioRecorder(url:url, settings:[
            AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:44100.0, AVNumberOfChannelsKey:1,
            AVLinearPCMBitDepthKey:16, AVLinearPCMIsFloatKey:false, AVLinearPCMIsBigEndianKey:false
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record(forDuration:10) else { throw CaptureFailure.interrupted }
        defer { recorder.stop() }
        headline = "Hlusta…"
        var peak: Float = -160
        for _ in 0..<120 {
            try await Task.sleep(for:.milliseconds(100))
            recorder.updateMeters()
            peak = max(peak,recorder.peakPower(forChannel:0))
            if !recorder.isRecording { break }
            progress = min(1,recorder.currentTime / 10)
        }
        recorder.stop()
        let data = try Data(contentsOf:url)
        guard data.count > 800000 else { throw CaptureFailure.interrupted }
        guard peak > -72 else { throw CaptureFailure.quiet }
        return data
    }

    func listen() {
        if busy { cancel(); return }
        busy = true
        results = []
        headline = "Tengist hljóðnema…"
        note = ""
        job = Task {
            defer { progress = 0; busy = false; job = nil }
            do {
                let data = try await capture()
                try Task.checkCancellation()
                progress = 0
                headline = "Leita að lagi…"
                var (songs,failed) = await Lookup.search(data,keys:keys)
                try Task.checkCancellation()
                let count = (keys.acr ? 1:0) + (keys.audd.isEmpty ? 0:1)
                guard let first = songs.first else {
                    headline = failed.count == count ? "Leitin mistókst" : "Ekkert lag fannst"
                    note = failed.isEmpty ? "Færðu símann nær tónlistinni og reyndu aftur." :
                        "Svar vantar frá " + failed.joined(separator:" og ") + ". Athugaðu tengingu og lykla."
                    return
                }
                headline = "Sæki upplýsingar…"
                do { songs[0] = try await Lookup.enrich(first) }
                catch { failed.append("MusicBrainz") }
                try Task.checkCancellation()
                results = songs
                history = Array((songs + history).prefix(30))
                headline = songs.count > 1 ? "Möguleg lög" : "Lag fannst"
                if !failed.isEmpty { note = "Svar vantar frá " + failed.joined(separator:" og ") }
            } catch is CancellationError { headline = "Hvaða lag er þetta?" }
            catch CaptureFailure.denied {
                headline = "Aðgang vantar"
                note = "Leyfðu Hljóma að nota hljóðnemann í stillingum iOS."
            } catch CaptureFailure.quiet {
                headline = "Ekkert hljóð greindist"
                note = "Hækkaðu í tónlistinni og reyndu aftur."
            } catch {
                headline = "Upptaka mistókst"
                note = "Athugaðu hljóðnemann og reyndu aftur."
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
                    Button("Þjónustur") { settings = true }.disabled(model.busy)
                }.padding(.horizontal,24)
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing:18) {
                            Text(model.headline).font(.largeTitle.bold()).multilineTextAlignment(.center).padding(.horizontal)
                            if model.busy {
                                if model.progress > 0 {
                                    Text("\(Int(ceil((1-model.progress)*10))) sek. eftir").monospacedDigit()
                                } else { ProgressView() }
                            }
                            ForEach(model.results) { song in SongCard(song:song).padding(.horizontal) }
                            if !model.note.isEmpty { Text(model.note).multilineTextAlignment(.center).padding(.horizontal) }
                            listenButton
                            Text("Hljóma sendir 10 sek. upptöku til " + model.keys.providers)
                                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal)
                        }.frame(maxWidth:.infinity).frame(minHeight:geo.size.height)
                    }
                }
                Button { history = true } label: {
                    Label("Ferill (\(model.history.count))", systemImage:"clock.arrow.circlepath")
                }.buttonStyle(.bordered).disabled(model.busy).padding(.bottom,8)
            }
        }
        .tint(coral)
        .onChange(of:phase) { _,new in if new == .background { model.cancel() } }
        .sheet(isPresented:$settings) { SettingsView(model:model,keys:model.keys) }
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
            Circle().trim(from:0,to:CGFloat(model.progress)).stroke(coral,lineWidth:4)
                .frame(width:195,height:195).rotationEffect(.degrees(-90))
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

struct SettingsView: View {
    @ObservedObject var model: Listener
    @State var keys: Keys
    @State private var error = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("AudD") {
                    SecureField("API token",text:$keys.token)
                    Link("Sækja lykil",destination:URL(string:"https://dashboard.audd.io/")!)
                }
                Section("ACRCloud") {
                    TextField("identify-eu-west-1.acrcloud.com",text:$keys.host)
                    SecureField("Access Key",text:$keys.access)
                    SecureField("Access Secret",text:$keys.secret)
                    Link("Opna ACRCloud",destination:URL(string:"https://console.acrcloud.com/")!)
                }
                Section("Gögn og aðgangur") {
                    Text("Án lykla er notaður takmarkaður prufulykill AudD. Eigin lyklar vistast í Keychain.")
                    Text("Upptakan er fjarlægð úr tímabundinni skrá eftir upptöku og send til virkra þjónusta. MusicBrainz fær titil og flytjanda. Síðustu 30 niðurstöður vistast á tækinu.")
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }.textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle("Þjónustur")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Loka") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Vista") {
                        if !keys.acr && !(keys.host + keys.access + keys.secret).isEmpty {
                            error = "Fylltu út alla þrjá ACRCloud-reiti. Sleppið https:// í vélarheiti."
                        } else if keys.save() { model.keys = keys; dismiss() }
                        else { error = "Ekki tókst að vista í Keychain." }
                    }
                }
            }
        }
    }
}
