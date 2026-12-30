# ApricotPlayer za iPhone

Aplikacija uporablja SwiftUI, AVFoundation in MediaPlayer. Izhodišče je namizna različica 2.3.0-beta.13. Vmesnik je preveden v istih 27 jezikov kot na računalniku. [Načrt](../docs/ios/README.md) ločuje cilje pred izdajo od funkcij, ki so že v projektu.

## Prvi zagon

Potrebuješ Mac z Apple Silicon, Xcode s podporo za iOS 26 ali novejši in rustup. Za odpiranje šifriranih varnostnih kopij uporabimo isto kodo Rust kot na računalniku. Iz korena repozitorija izvedi

```sh
(cd rust && rustup target add aarch64-apple-ios aarch64-apple-ios-sim)
open ios/ApricotPlayer.xcodeproj
```

V Xcodu izberi shemo ApricotPlayer in simulator iPhona. Za preizkus na telefonu v Xcode → Settings → Apple Accounts dodaj račun. Priključi in odkleni iPhone, potrdi zaupanje ter vklopi Developer Mode. Dvoklik na [Install.command](Install.command) pripravi razvojno gradnjo in jo namesti. Pri več ekipah v lokalni, iz Git izključeni datoteki Signing.xcconfig nastavi `DEVELOPMENT_TEAM = ID_EKIPE`. Pred menjavo ekipe shrani kopijo podatkov. Namestitveni program sam ne odstrani prejšnje različice.

## Poslušanje

- Na zavihku Poslušaj odpri datoteko ali neposredno povezavo. V Knjižnici lahko uvoziš mapo brez začetka predvajanja. Zunanji posnetki se kopirajo v aplikacijo.
- Na posnetku z VoiceOverjem podrsaj gor ali dol za dejanja. Izbira vrstice začne predvajanje. Nad zavihki odpreš predvajalnik z vrsto, poglavji, hitrostjo, časovnikom in zaznamki. Izenačevalnik in ReplayGain delujeta na lokalnih datotekah.
- V Knjižnici so še podkasti, radio, IPTV, AudioVault in orodja za snemanje, izrezovanje, pretvorbo in branje uvoženih prepisov. Podpora za kodeke je odvisna od AVFoundation. Javne radijske postaje in podkasti se odprejo prek HTTPS, prek HTTP pa samo, če strežnik HTTPS ne ponuja. Vir s prijavo prek HTTP moraš enkrat izrecno dovoliti, ker je prijavo mogoče prebrati v omrežju. Filmi in epizode iz AudioVaulta se predvajajo sproti. AudioVault šteje zahtevke, zato [VaultSpool](ApricotPlayer/Vault/VaultSpool.swift) z eno povezavo polni začasno datoteko, iz katere bere predvajalnik. Nova povezava se odpre samo ob skoku daleč naprej ali po prekinitvi, iz paketa serije pa se preberejo samo seznam na koncu in izbrana epizoda. Prenos ostaja na voljo za poslušanje brez povezave. Tudi posamezne epizode v razdelku Serije so lahko neposredne zvočne datoteke.
- V Iskanju vpiši del besedila in izberi Išči po uvoženih prepisih. Dotik zadetka začne predvajanje pri izbrani vrstici. Na lokalnem posnetku izberi Preimenuj ali deli datoteko za spremembo naslova ali izvoz kopije.
- Na zavihku Poslušaj odpri Uredi začetni zaslon. Spremeni vrstni red razdelkov in bližnjic z vlečenjem ali dejanjema VoiceOverja Premakni višje in Premakni nižje. Na spodnjem drsniku s potegom gor ali dol preskočiš toliko sekund kot na velikem. Korak določiš v Nastavitve → Predvajanje → Skoki, hitrost in nadaljevanje.
- Odprtje filma ali epizode podkasta začne predvajanje. Gumb Premor oziroma Predvajaj ohrani dejanja za vrsto in priljubljene. Odprtje obvestila samo prikaže podrobnosti. Ob prvem zagonu lahko vključiš obvestila o novih epizodah. Pozneje jih najdeš v Nastavitve → Podkasti in prenosi → Sistemska obvestila. Gumb Naročeno odjavi podkast, gumb Naroči se ga spet doda.
- V Knjižnici izberi YouTube, Spotify ali SoundCloud. Vnesi iskanje ali prilepi javno povezavo. Iskanje in osebne zbirke se odprejo pri izbrani storitvi. YouTubove videe in sezname lahko odpreš tudi v vdelanem predvajalniku. Predvajanje v ozadju, izločanje zvoka in prenosi s teh storitev niso na voljo.

## Daljinski upravljalnik za Windows

1. Na računalniku z odprtim ApricotPlayerjem v zasebnem domačem omrežju zaženi [ApricotRemote.ps1](../rust/scripts/ApricotRemote.ps1) v Windows PowerShellu. Če sistem blokira preneseno datoteko, najprej preveri njeno vsebino in izvor. Upoštevaj pravilnik računalnika za izvajanje skript. Požarni zid naj dovoli promet UDP na vratih 48631 samo v zasebnem omrežju. Če imaš več omrežnih kartic, uporabi parameter `-Address` z lokalnim naslovom IPv4.
2. V iPhonu na istem omrežju odpri Knjižnica → Daljinski upravljalnik. Celotno kodo iz konzole prenesi zasebno, jo prilepi v polje in izberi Poveži. Dovoli dostop do lokalnega omrežja. Čas na obeh napravah mora biti usklajen.
3. Na računalniku začni predvajanje. Na telefonu lahko nadaljuješ, ustaviš za premor, zamenjaš posnetek in skočiš po nastavljenem koraku drsnika. Potrditev pomeni, da je okno sprejelo ukaz. Trenutni naslov in čas se ne prenašata.
4. Zapri okno skripte, ko končaš. Ob novem zagonu dobiš novo kodo. Prekini povezavo na telefonu jo odstrani iz pomnilnika. Ukazi so overjeni, njihova vsebina pa je v omrežju vidna.

## Sinhronizacija prek Google Drive

V Nastavitvah odpri Sinhronizacija z računalnikom in nato Google Drive. Prijavi se, vnesi geslo za sinhronizacijo ali obnovitveni ključ in preglej prvo združitev. Pred potrditvijo se ne zapiše nič. iPhone, ki se poveže z geslom, odobriš na računalniku pod Naprave. Z obnovitvenim ključem odobritev ni potrebna.

Usklajujejo se priljubljene, Poslušaj pozneje, seznami, zaznamki, položaji in zgodovina. Velja zadnja sprememba, tudi če se namenoma vrneš nazaj. Samodejna sinhronizacija se sproži ob odprtju aplikacije, ob odhodu iz nje in po koncu poslušanja. Zapise, ki jih iPhone ne prikaže, na primer podkaste, postaje, YouTube in Spotify, pusti v Google Drive nespremenjene.

Pravila združevanja, šifriranje in oblika podatkov so ista koda Rust kot na računalniku. [VaultBridge](VaultBridge/src/lib.rs) jo prevede iz `rust/crates/apricot-sync/src`. Po spremembi teh datotek poženi `cargo test` v mapi VaultBridge, kjer se na nadomestkih za iOS izvedejo tudi namizni testi.

Prijava potrebuje odjemalca OAuth za iOS iz istega projekta Google kot namizna aplikacija, sicer iPhone ne vidi podatkov z računalnika. Njegov ID vpiši v Signing.xcconfig kot `APRICOT_GOOGLE_IOS_CLIENT_ID`. Brez njega aplikacija sinhronizira samo prek mape.

## Prenos prek mape

Zapri namizno aplikacijo in za prvi preizkus uporabi kopijo podatkov. V Datotekah omogoči dostop do mape prek omrežja ali ponudnika datotek. V Knjižnici odpri Sinhronizacijo in izberi mapo. Preglej razlike in reši konflikte pred potrditvijo. Razveljavitev ohrani datoteke, ki jih je računalnik medtem spremenil.

Izmenjujejo se priljubljene, seznam za pozneje, seznami predvajanja, zaznamki, položaji in zgodovina. Izmenjava ne kopira medijskih datotek. Pri kopiji mape se izvirna mapa na računalniku ne spremeni. Datoteke JSON v deljeni mapi so berljive, zato uporabi zasebno mapo. Možen je tudi enosmerni uvoz namizne kopije .apricot. Naročnine uvozi ali izvozi posebej v [Podkastih](../docs/ios/PODCASTS.md).

## Prevodi

Izvirna besedila v kodi so slovenska. Prevodi so v katalogih `Localizable.xcstrings` aplikacije, pripomočkov in razširitve za deljenje, izgovorjeni ukazi Siri v `AppShortcuts.xcstrings`, razlogi za dovoljenja pa v `InfoPlist.xcstrings`. V drugih jezikih aplikacija uporabi angleščino.

Novo besedilo dodaj v vseh 27 jezikih. Število in samostalnik zapiši kot en ključ, na primer `"\(count) posnetkov"`, in vse oblike vpiši v katalog, ne v kodo. Kadar ima slovenska beseda dva pomena, uporabi različna ključa. Test `LocalizationTests` najde manjkajoče prevode in napačne spremenljivke. Testi tečejo v slovenščini, kot določa shema.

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
