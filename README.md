# Hljóma

[![iOS](https://github.com/danielbjgh/hljoma-ios/actions/workflows/ios.yml/badge.svg)](https://github.com/danielbjgh/hljoma-ios/actions/workflows/ios.yml)

Íslenskt tónlistarforrit fyrir iPhone og iPad með iOS 17 eða nýrra. SwiftUI sér um viðmótið, AVFoundation um upptöku, URLSession um leit og Keychain um lykla. Engir ytri Swift-pakkar.

## Keyrsla

Opnaðu **Hljoma.xcodeproj** í Xcode 26 eða nýrra. Veldu Hljoma og iPhone-hermi og ýttu á Run. Veldu þitt Team í Signing & Capabilities fyrir síma. Til að nota annað auðkenni þarf einnig að breyta því í scripts/testflight.sh og ræsingarprófi í .github/workflows/ios.yml.

**Hlusta** biður um leyfi og tekur upp tíu sekúndur. Hætta má við með sama hnappi. Upptaka stöðvast þegar forritið fer í bakgrunn. Þegar netbeiðni hefst getur þjónustan þegar hafa fengið hljóðið. Til að prófa raunverulega tónlist skaltu nota iPhone og spila þekkta hljóðupptöku í öðru tæki.

### Þjónustur

- Án lykla notar Hljóma [prufulykil AudD](https://docs.audd.io/) með takmörkuðum kvóta. Settu eigin API token frá [AudD](https://dashboard.audd.io/) í **Þjónustur**.
- Fyrir [ACRCloud](https://console.acrcloud.com/) skaltu stofna Audio & Video Recognition verkefni með ACRCloud Music fyrir upptökur úr umhverfi. Sláðu inn Host án https://, Access Key og Access Secret í forritinu.
- Ef báðar þjónustur eru stilltar fá báðar sama hljóðbrot samhliða. Ef eingöngu ACRCloud er stillt er AudD óvirkt. Athugaðu kvóta og gjöld hjá veitendum. Forritið sýnir virkar þjónustur áður en hlustað er.
- [MusicBrainz](https://musicbrainz.org/) fær titil og flytjanda fyrstu niðurstöðu til að fylla í upplýsingar. Einungis samsvarandi titill og flytjandi eru notuð. Útgáfuár getur átt við endurútgáfu. Ef greinendur eru ósammála sjást báðar tillögur. Engin þjónusta nær yfir allt netið. Vefleit og YouTube opna frekari leit að fundnu lagi.
- Hljóðbrot er lesið úr tímaskrá sem er svo fjarlægð. Síðustu 30 niðurstöður vistast á tækinu. Hreinsa má þær í Ferli. Lyklar vistast í Keychain á tækinu. Tómir reitir og Vista fjarlægja eigin lykla úr stillingum. Athugaðu persónuverndarskilmála veitenda áður en þú sendir hljóð.

## GitHub Actions

[**iOS**](https://github.com/danielbjgh/hljoma-ios/actions/workflows/ios.yml) notar macOS og Xcode. Verkflæðið athugar Bash-skriftuna, smíðar fyrir hermi, ræsir appið í iPhone-hermi, tekur skjámynd og þýðir Release fyrir iOS án undirritunar. Hægt er að velja Run workflow á main. Hljoma-Simulator er fyrir hermi á Mac. Það er ekki hægt að setja þá skrá beint á síma.

## TestFlight

1. Skráðu þig í [Apple Developer Program](https://developer.apple.com/programs/enroll/). Skráðu App ID **com.danielbjgh.hljoma** í [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list). Auðkennið þarf að vera laust á þínu teymi.
2. Stofnaðu iOS-app í [App Store Connect](https://appstoreconnect.apple.com/apps) með sama Bundle ID, lausu nafni og eigin SKU. Ljúktu nauðsynlegum samningum Apple.
3. Útbúðu Apple Distribution-vottorð með einkalykli, fluttu út sem lykilorðsvarða .p12 og búðu til App Store Connect dreifingarsnið (.mobileprovision) fyrir sama vottorð og App ID. Stofnaðu Team API Key í Users and Access → Integrations með réttindi til að hlaða upp smíðum. Geymdu .p8 örugglega.
4. Í GitHub Settings → Environments skaltu stofna **testflight**. Takmarkaðu dreifingu við main og stilltu samþykkt útgáfu þar sem við á. Settu eftirfarandi inn sem **Environment secrets**. Aldrei setja einkalykla í Git, spjall eða keyrsluskrár.

| Heiti | Gildi |
| --- | --- |
| TEAM_ID | Apple Developer Team ID |
| DIST_P12_BASE64 | .p12 skrá í Base64 |
| DIST_PASSWORD | Lykilorð .p12 |
| PROFILE_BASE64 | .mobileprovision skrá í Base64 |
| ASC_KEY_BASE64 | .p8 skrá í Base64 |
| ASC_KEY_ID | Key ID |
| ASC_ISSUER_ID | Issuer ID |

Á macOS má afrita Base64 beint með `base64 -i skra.p12 | pbcopy`. Í PowerShell má nota `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path ./skra.p12).Path)) | Set-Clipboard`. Endurtaktu fyrir hinar skrárnar með réttum skráarheitum. Base64 er kóðun sem veitir enga leynd.

5. Veldu [TestFlight → Run workflow](https://github.com/danielbjgh/hljoma-ios/actions/workflows/testflight.yml) á main. Keyrslan býr til undirritað safn og sendir það til Apple. Hún birtir ekkert í App Store og býður engum prófurum sjálfkrafa.
6. Eftir [vinnslu Apple](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) skaltu svara spurningum um dulritun eftir því sem við á, yfirfara persónuvernd, velja smíðina í TestFlight og bæta henni í innri prófunarhóp. Ytri prófanir geta krafist yfirferðar Apple.

## Handvirk próf fyrir dreifingu

Prófaðu að synja hljóðnemaleyfi, leyfa aftur, hætta við upptöku og prófa þögn. Prófaðu síðan þekkt lag, aftengdu netið og athugaðu að hægt sé að reyna aftur. Staðfestu titil, flytjanda, plötu og ár þegar þau liggja fyrir, prófaðu vefleit og hreinsaðu feril.
