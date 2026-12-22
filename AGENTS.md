# Navodila za vse agente v projektu ApricotPlayer

Ta datoteka je edini trajni vir pravil. Velja za Codex, Claude Code, Gemini in druge agente, na Windowsu in na Macu. `CLAUDE.md` jo samo vključi.

Kadar uporabnik pove pravilo, ki naj velja tudi v prihodnje, ga zapiši sem in commitaj. Lokalni spomin agenta ostane na enem računalniku in ga drugi agenti ne vidijo. Repozitorij je javen, zato sem ne sodijo osebni podatki, gesla in ključi.

## Komunikacija

- Odgovarjaj v slovenščini. Vsebino za tuje uporabnike (README, CHANGELOG, release notes, izdaje, PR-ji, commiti) piši v angleščini.
- Najprej povej rezultat, nato podrobnosti. Odgovor ne potrebuje naslova z imenom agenta.
- Pošteno povej, kaj je preizkušeno in kaj ni. Samodejni test ni preizkus z NVDA, VoiceOverjem ali pravim predvajanjem.
- Kar je za uporabnika novo, opiši s kratkim preizkusom: katere tipke naj pritisne in kaj naj sliši.

## Izdelek in prioritete

ApricotPlayer je dostopen medijski predvajalnik in downloader za Windows in macOS. Od različice 2.0 je napisan v Rustu, z domačim vmesnikom na vsakem sistemu. Različica v Pythonu (`wx_main.py`, `apricot/`) je upokojena in služi le za primerjavo vedenja. Novih funkcij vanjo ne dodajaj.

Prioritete po vrstnem redu:

1. Dostopnost z NVDA, VoiceOverjem in drugimi bralniki zaslona.
2. Tipkovnična navigacija in predvidljiv fokus.
3. Zanesljivo predvajanje, iskanje, prenosi, uporabniški podatki in posodobitve.
4. Hiter začetek predvajanja, brez dodatnega dela na običajni uspešni poti.
5. Jasne, lokalizirane in uporabne napake.

## Oba sistema

- Vsaka funkcija in vsak popravek mora delovati na Windows in macOS. Izjema je le nekaj, česar drugi sistem ne pozna. To uporabniku izrecno povej.
- Windows še nima celotne logike v skupni lupini: `apricot-ui-windows` vsebuje svojo kopijo dela `apricot-shell`. Pri spremembi vedenja preveri in popravi oba.
- Bližnjice, ki na Windowsu uporabljajo Control, na Macu uporabljajo Command. Bližnjica ne sme prekriti sistemske.
- Česar na svojem računalniku ne moreš preizkusiti, preveri v CI in povej, da ročni preizkus manjka.

| | Windows | macOS |
|---|---|---|
| Bralnik zaslona | NVDA | VoiceOver |
| Gradnja paketa | lokalno: `rust/scripts/package_windows.ps1 -Channel beta` ali `stable` | Blacksmith: `rust-macos-package.yml` z `release_identity=true` in kanalom |
| Rezerva | `rust-windows-package.yml` | lokalno: `rust/scripts/build_macos_app.sh` |
| Lokalni zagon za razvoj | `cargo run -p apricot-player` | `rust/scripts/run_macos_app.sh` |

## Dostopnost

- Vse mora biti izvedljivo brez miške. Kontekstni meni se odpre tudi z Applications key oziroma `Shift+F10`, na Macu z ustreznim ukazom VoiceOverja in tipkovnice.
- Najprej uporabi domače kontrole sistema. Vsaka kontrola ima smiselno dostopno ime.
- Sprememba se pove enkrat. Osveževanje v ozadju ne premika fokusa, ne ponastavi izbire in ne povzroči ponovnega branja.
- Po zaprtju okna se fokus vrne tja, kjer je bil.
- Vsaka običajna možnost glavnega menija mora biti v `CUSTOMIZABLE_MAIN_MENU` (`rust/crates/apricot-core/src/menu.rs`), da jo uporabnik lahko skrije. Skrita možnost ohrani svojo globalno bližnjico. Posodobitev, `Settings` in `Exit` so vedno vidni.

## Struktura

- `rust/apps/`: program in pomočnik za YouTube.
- `rust/crates/apricot-app`, `apricot-core`, `apricot-storage`, `apricot-media`, `apricot-platform`, `apricot-playback`, `apricot-spotify`, `apricot-sync`, `apricot-updater`: logika, podatki, viri, predvajanje, računi in posodobitve.
- `rust/crates/apricot-shell`: skupna lupina, ki jo uporablja Mac in deloma Windows. `apricot-ui-windows` in `apricot-ui-macos` sta domača vmesnika.
- `rust/vendor/`: prilagojeni LibreSpot. Vsako spremembo opiši v pripadajoči datoteki `APRICOT-PATCH.md` ali `LISTENING-PATCH.md`.
- `apricot/locales/`: prevodi, ki jih Rust vgradi v program. Zato te mape ne briši skupaj s Pythonom.
- `apricot/__init__.py`: številka različice, ki mora biti enaka kot v `rust/Cargo.toml`.
- Kode za poskuse in enkratnih skript ne puščaj v repozitoriju, ko je delo končano.
- `docs/DECISIONS.md` in `docs/BACKLOG.md`: trajne odločitve in potrjeno prihodnje delo. Drugi dokumenti so večinoma zgodovinski. Če se razlikujejo, veljajo trenutna koda, Git zgodovina, `CHANGELOG.md` in zadnje release notes.

## Pravila dela

- Pred spremembami preveri `git status` in ohrani uporabnikove nepovezane ter nesledene datoteke. V commit daj samo svoje.
- `release-notes/v0.9.44.md` ne spreminjaj in ne vključuj, dokler uporabnik tega ne zahteva.
- Najprej sledi dejanskemu toku podatkov in poišči vzrok, šele nato popravljaj. Med ozkim popravkom ne delaj širokih refaktorjev.
- Na običajno uspešno pot ne dodajaj čakanja, dodatnega klica yt-dlp, piškotkov ali omrežne rezervne poti brez dokazane potrebe.
- Nastavitve, zgodovina, priljubljene, playliste, položaji, zaznamki, naročnine in računi se pri posodobitvi ne smejo izgubiti ali prepisati.
- Uporabnikovega odprtega ApricotPlayerja ne zapiraj in ne moti. Lokalno namesti novo verzijo samo na zahtevo.
- Gesel, žetonov in osebnih podatkov ne izpisuj, ne commitaj in ne pošiljaj drugim storitvam.
- Privzeto dela en agent. Podagente uporabi le, kadar uporabnik to zahteva ali ločen pregled res izboljša rezultat, največ dva hkrati. Council je izjema, kadar ga uporabnik zahteva.

## Prostor na disku

Mac ima 512 GB, Windows računalnik 1 TB diska.

- Delaj v obstoječem klonu, na veji. Ne ustvarjaj dodatnih klonov, kopij projekta ali delovnih map drugje.
- Začasne mape, prenesene pakete, dnevnike in testne profile pobriši takoj po testu.
- Ko `rust/target` preseže 20 GB, ga izprazni s `cargo clean`. V `rust/local-dist` ostaneta največ zadnji dve verziji.
- Kar je veliko in ga je treba shraniti, gre po dogovoru z uporabnikom v njegov Google Drive.
- Zunaj projekta ne briši ničesar brez dovoljenja, razen začasnih datotek, ki si jih v isti nalogi ustvaril sam.

## Preverjanje

Preverjanje prilagodi tveganju spremembe. V mapi `rust`, enako na obeh sistemih:

```
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
cargo test --locked -p librespot-core -p librespot-playback -p librespot-connect
git diff --check
```

- Nov test dodaj, kadar varuje podatke, račune, posodobitve, fokus, bližnjice ali branje, ali kadar ponovi napako, ki se je res zgodila. Ne testiraj števil, konstant in celotnih izpisov. Raje dopolni obstoječi test.
- Pri posodabljanju programa preveri uspešno zamenjavo in povrnitev po napaki.
- CI in gradnja paketov porabljata omejeno kvoto Blacksmith. `rust-ci.yml` zaženi ročno enkrat, ko je sklop končan in lokalno preverjen, ne po vsakem commitu.
- `rust-ci.yml` običajno preveri samo macOS. Windows preveri lokalno. V CI se Windows zažene na `main` ali z možnostjo `windows=true`; to izberi, kadar spremembe Windowsa niso preverjene lokalno, na primer pri delu na Macu.

## PR-ji, verzije in objave

- Končano delo sam commitaj, pushaj na delovno vejo in odpri PR. Združitev, tag, izdajo in lokalno namestitev naredi, ko uporabnik zahteva objavo ali novo verzijo.
- PR-jev ne spremljaj in ne čakaj na komentarje ali preglede, ker projekt izdajajo samo uporabnik in njegovi agenti. Preveri le rezultat CI, kadar ga potrebuje izdaja, nato združi in nadaljuj.
- Predizdaje nastajajo na veji `beta` in so na GitHubu označene kot prerelease. Stabilne izdaje nastajajo na `main`.
- Pri novi verziji uskladi `rust/Cargo.toml`, `rust/Cargo.lock`, `apricot/__init__.py`, `README.md`, `CHANGELOG.md` in `release-notes/v{verzija}.md`.
- Paketa zgradi iz združenega commita, ki ga objavljaš. Preveri kontrolne vsote, različico, commit in kanal.
- Vsaka izdaja vsebuje štiri datoteke: `ApricotPlayerSetup.exe`, `ApricotPlayer.zip`, `ApricotPlayer-macOS-arm64.dmg` in `ApricotPlayer-macos-arm64.zip`. Imen ne spreminjaj, ker se nanje zanaša posodabljanje.
- Mac paket ni notariziran. Release notes morajo opisati opozorilo Gatekeeperja in enkratno odobritev.
- Issue zapri šele, ko je popravek objavljen in preverjen.
