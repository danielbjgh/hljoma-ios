# Hljóma fyrir iPhone og iPad

Útgáfa 1.0 (2) notar ShazamKit í iOS 17 eða nýrra. Engir notendalyklar eru nauðsynlegir og forritið les ekki eldri þjónustulykla. Leyfðu aðgang að hljóðnema þegar þú ýtir á Hlusta. ShazamKit notar hljóðfingrafar og MusicBrainz fær lagatitil og flytjanda til að finna plötu og útgáfuár. Ferillinn geymir síðustu 30 niðurstöður á tækinu.

Veldu Útvarp fyrir lagalista TechnoBase.FM, HardBase.FM, TranceBase.FM, NPO 3FM og NPO Radio 2. Þú getur skoðað síðustu sex færslur, leitað á vefnum og vistað í ferli. Lagalistinn uppfærist á 30 sekúndna fresti meðan hann er opinn. Tímasetningar koma frá stöðvunum og geta verið á eftir útsendingu. Forritið spilar ekki hljóðstraum eða les gögn annarra forrita.

Opnaðu Hljoma.xcodeproj í Xcode 26 eða nýrra. Notaðu tæki og forritsauðkenni með [ShazamKit virkt](https://developer.apple.com/help/account/services/shazamkit/) til að prófa auðkenningu. Prófaðu leyfisbeiðni, þögn, truflun, tónlist og að hætta við. Prófaðu stöðvaskipti og nettengingarrof.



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

