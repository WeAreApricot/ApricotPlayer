# ApricotPlayer za iPhone

Aplikacija uporablja SwiftUI, AVFoundation in MediaPlayer. Izhodišče je namizna različica 2.3.0-beta.13. Vmesnik je trenutno v slovenščini. [Načrt](../docs/ios/README.md) ločuje cilje pred izdajo od funkcij, ki so že v projektu.

## Prvi zagon

Potrebuješ Mac z Apple Silicon, Xcode s podporo za iOS 26 ali novejši in rustup. Za odpiranje šifriranih varnostnih kopij uporabimo isto kodo Rust kot na računalniku. Iz korena repozitorija izvedi

```sh
(cd rust && rustup target add aarch64-apple-ios aarch64-apple-ios-sim)
open ios/ApricotPlayer.xcodeproj
```

V Xcodu izberi shemo ApricotPlayer in simulator iPhona. Za preizkus na telefonu v Xcode → Settings → Apple Accounts dodaj račun. Priključi in odkleni iPhone, potrdi zaupanje ter vklopi Developer Mode. Dvoklik na [Install.command](Install.command) pripravi razvojno gradnjo in jo namesti. Pri več ekipah v lokalni, iz Git izključeni datoteki Signing.xcconfig nastavi `DEVELOPMENT_TEAM = ID_EKIPE`. Pred menjavo ekipe shrani kopijo podatkov. Namestitveni program sam ne odstrani prejšnje različice.

## Poslušanje

- Na zavihku Poslušaj odpri datoteko ali neposredno povezavo HTTPS. V Knjižnici lahko uvoziš mapo brez začetka predvajanja. Zunanji posnetki se kopirajo v aplikacijo.
- Na posnetku z VoiceOverjem podrsaj gor ali dol za dejanja. Izbira vrstice začne predvajanje. Nad zavihki odpreš predvajalnik z vrsto, poglavji, hitrostjo, časovnikom in zaznamki. Izenačevalnik in ReplayGain delujeta na lokalnih datotekah.
- V Knjižnici so še podkasti, radio, IPTV, AudioVault in orodja za snemanje, izrezovanje, pretvorbo in branje uvoženih prepisov. Podpora za kodeke je odvisna od AVFoundation. Za spletno predvajanje uporabi HTTPS. Pri prenosu iz AudioVaulta pusti aplikacijo odprto do konca prenosa. Spotify in YouTube sta izpuščena.
- V Iskanju vpiši del besedila in izberi Išči po uvoženih prepisih. Dotik zadetka začne predvajanje pri izbrani vrstici. Na lokalnem posnetku izberi Preimenuj ali deli datoteko za spremembo naslova ali izvoz kopije.
- V Nastavitvah pripni najpogosteje uporabljene možnosti in spremeni njihov vrstni red.

## Prenos med računalnikom in iPhonom

Zapri namizno aplikacijo in za prvi preizkus uporabi kopijo podatkov. V Datotekah omogoči dostop do mape prek omrežja ali ponudnika datotek. V Knjižnici odpri Sinhronizacijo in izberi mapo. Preglej razlike in reši konflikte pred potrditvijo. Razveljavitev ohrani datoteke, ki jih je računalnik medtem spremenil.

Izmenjujejo se priljubljene, seznam za pozneje, seznami predvajanja, zaznamki, položaji in zgodovina. Izmenjava ne kopira medijskih datotek. Pri kopiji mape se izvirna mapa na računalniku ne spremeni. Datoteke JSON v deljeni mapi so berljive, zato uporabi zasebno mapo. Možen je tudi enosmerni uvoz namizne kopije .apricot. Naročnine uvozi ali izvozi posebej v [Podkastih](../docs/ios/PODCASTS.md). Neposredna prijava za Google Drive in samodejna sinhronizacija še nista vključeni.

## Preverjanje

V Xcodu sproži Product → Test na simulatorju. Testi predvajanja uporabljajo začasne lokalne posnetke in utišano predvajanje. Testi vmesnika uporabljajo poskusno povezavo. Za preverjanje na namenskem simulatorju uporabi ločen identifikator aplikacije.

```sh
cd ios
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project ApricotPlayer.xcodeproj -scheme ApricotPlayer \
  -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -derivedDataPath .build -parallel-testing-enabled NO \
  APRICOT_ID=org.weareapricot.ApricotPlayer.Integration test
```

Pred distribucijo na napravi preveri [VoiceOver](../docs/ios/DESIGN.md), predvajanje z zaklenjenim zaslonom, slušalke, prekinitve, prenose v ozadju in posodobitev s prejšnje gradnje. Za TestFlight uporabi Release, novo številko gradnje in App Store Connect. Pri izvozu upoštevaj tudi šifriranje namiznih kopij v VaultBridge.
