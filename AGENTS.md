# Navodila za vse agente v projektu ApricotPlayer

Ta datoteka je edini trajni vir pravil. Velja za Codex, Claude Code, Gemini in druge agente, na Windowsu in na Macu. `CLAUDE.md` jo samo vključi.

Kadar uporabnik pove pravilo, ki naj velja tudi v prihodnje, ga zapiši sem in commitaj. Lokalni spomin agenta ostane na enem računalniku in ga drugi agenti ne vidijo. Repozitorij je javen, zato sem ne sodijo osebni podatki, gesla in ključi.

## Komunikacija

- Odgovarjaj v slovenščini. Vsebino za tuje uporabnike (README, CHANGELOG, release notes, izdaje, PR-ji, commiti) piši v angleščini.
- Najprej povej rezultat, nato podrobnosti. Odgovor ne potrebuje naslova z imenom agenta.
- Pošteno povej, kaj je preizkušeno in kaj ni. Samodejni test ni preizkus z NVDA, VoiceOverjem ali pravim predvajanjem.
- Kar je za uporabnika novo, opiši s kratkim preizkusom: katere tipke naj pritisne in kaj naj sliši. Rezultat vedno opiši z besedilom, ne s posnetkom zaslona.
- Med daljšim delom na kratko povej, kaj je narejeno in kaj še ostane. Pred poročilom preveri, ali je uporabnik medtem kaj dodal.
- Javna besedila opisujejo samo ApricotPlayer. Ne omenjaj drugih predvajalnikov kot vzora in ne funkcij, ki jih je uporabnik umaknil. Takih funkcij tudi ne vračaj brez njegove zahteve.

## Izdelek in prioritete

ApricotPlayer je dostopen medijski predvajalnik in downloader za Windows in macOS. Od različice 2.0 je napisan v Rustu, z domačim vmesnikom na vsakem sistemu. Upokojena različica v Pythonu je odstranjena iz repozitorija; za primerjavo vedenja je v tagu `v1.0.21`.

Prioritete po vrstnem redu:

1. Dostopnost z NVDA, VoiceOverjem in drugimi bralniki zaslona.
2. Tipkovnična navigacija in predvidljiv fokus.
3. Zanesljivo predvajanje, iskanje, prenosi, uporabniški podatki in posodobitve.
4. Hiter začetek predvajanja, brez dodatnega dela na običajni uspešni poti.
5. Jasne, lokalizirane in uporabne napake.

## Oba sistema

- Vsaka funkcija in vsak popravek mora delovati na Windows in macOS. Izjema je le nekaj, česar drugi sistem ne pozna. To uporabniku izrecno povej.
- Windows še nima celotne logike v skupni lupini: `apricot-ui-windows` vsebuje svojo kopijo dela `apricot-shell`. Pri spremembi vedenja preveri in popravi oba.
- Vmesnik za iPhone ni kopija namiznega. Ponuditi mora iste funkcije, razporeditev in potek pa naj sledita Applovim smernicam in [DESIGN.md](docs/ios/DESIGN.md). Izvozno skladnost in TestFlight opisuje [DISTRIBUTION.md](docs/ios/DISTRIBUTION.md).
- Kode za Mac na Windowsu ni mogoče prevesti. Kadar jo spremeniš, jo pred združitvijo preveri v CI.
- Bližnjice, ki na Windowsu uporabljajo Control, na Macu uporabljajo Command. Bližnjica ne sme prekriti sistemske.
- Novo dejanje ne prevzame bližnjice, ki jo uporabnik že uporablja drugje; raje ostane brez nje.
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
- Obvestila gredo samo skozi skupno pot (`announcement_win32.rs` oziroma lupina na Macu), ki poskrbi tudi za brajico. Istega besedila ne pošlji še z drugim dogodkom. Vmesna stanja, kot je nalaganje, ostanejo tiha, razen če je čakanje dolgo. Spoštuj nastavitev kratkih obvestil (ključ s končnico `_short`).
- Po zaprtju okna se fokus vrne tja, kjer je bil. To naredi izrecno. Pri modalnem oknu na Windowsu uporabi `disable_owner` in `destroy_modal`, da sistem ne preklopi v drug program.
- Kontrole s fokusom med postavitvijo ne skrivaj. Enter na gumbu sproži ta gumb, Escape zapre okno, črke v seznamu iščejo.
- Obstoječi vrstni red menijev in tipke Tab ohrani. Nove možnosti dodaj za obstoječe, razen če se z uporabnikom dogovoriš drugače.
- Besedila vmesnika dodaj v vseh 27 jezikih v `rust/crates/apricot-app/locales/rust_strings.json`. Oznake v zavitih oklepajih morajo biti enake in v istem vrstnem redu kot v angleščini.
- Ime običajne kontrole na Windowsu nastavi `set_control_name`, imena polja za vnos pa `annotate_control_name`, ker prvi prepiše vsebino polja.
- Dostopnosti ne presojaj po videzu ali posnetku zaslona, ampak po imenih, vlogah, fokusu in dejansko izgovorjenem besedilu.
- Vsaka običajna možnost glavnega menija mora biti v `CUSTOMIZABLE_MAIN_MENU` (`rust/crates/apricot-core/src/menu.rs`), da jo uporabnik lahko skrije. Skrita možnost ohrani svojo globalno bližnjico. Posodobitev, `Settings` in `Exit` so vedno vidni.

## Struktura

- `rust/apps/`: program in pomočnik za YouTube.
- `rust/crates/apricot-app`, `apricot-core`, `apricot-storage`, `apricot-media`, `apricot-platform`, `apricot-playback`, `apricot-spotify`, `apricot-sync`, `apricot-updater`: logika, podatki, viri, predvajanje, računi in posodobitve.
- `rust/crates/apricot-shell`: skupna lupina, ki jo uporablja Mac in deloma Windows. `apricot-ui-windows` in `apricot-ui-macos` sta domača vmesnika.
- `rust/vendor/`: prilagojeni LibreSpot. Vsako spremembo opiši v pripadajoči datoteki `APRICOT-PATCH.md` ali `LISTENING-PATCH.md`.
- `apricot/locales/`: prevodi, ki jih Rust vgradi v program.
- `site/`: spletna stran in politika zasebnosti. `installer/ApricotPlayer.iss`: namestitveni program za Windows. Uskladi ju, kadar sprememba vpliva na podatke, povezave ali namestitev.
- Kode za poskuse in enkratnih skript ne puščaj v repozitoriju, ko je delo končano.
- `docs/DECISIONS.md` in `docs/BACKLOG.md`: trajne odločitve in potrjeno prihodnje delo. Drugi dokumenti so večinoma zgodovinski. Če se razlikujejo, veljajo trenutna koda, Git zgodovina, `CHANGELOG.md` in zadnje release notes.

## Pravila dela

- Pred spremembami preveri `git status` in ohrani uporabnikove nepovezane ter nesledene datoteke. V commit daj samo svoje.
- `release-notes/v0.9.44.md` ne spreminjaj in ne vključuj, dokler uporabnik tega ne zahteva.
- Najprej sledi dejanskemu toku podatkov in poišči vzrok, šele nato popravljaj. Napake nikoli ne popravljaj na slepo: ponovi jo ali izmeri. Če je ne moreš ponoviti, to povej. Med ozkim popravkom ne delaj širokih refaktorjev.
- Funkcije so lastna izvedba. Vedenje drugih programov je lahko zgled, njihove kode pa ne kopiraj ali prevajaj.
- Spremembe vedenja, ki je uporabnik ni zahteval, najprej predlagaj.
- Na običajno uspešno pot ne dodajaj čakanja, dodatnega klica yt-dlp, piškotkov ali omrežne rezervne poti brez dokazane potrebe.
- Nastavitve, zgodovina, priljubljene, playliste, položaji, zaznamki, naročnine in računi se pri posodobitvi ne smejo izgubiti ali prepisati.
- Uporabnikovega odprtega ApricotPlayerja ne zapiraj in ne moti. Lokalno namesti novo verzijo samo na zahtevo. Če je program odprt, namestitev ne uspe; uporabnika prosi, naj ga zapre.
- Pri preizkusih ne pošiljaj tipk na uporabnikovo namizje, ne kradi fokusa in ne sproži govora v bralniku zaslona. Uporabi skrito okno ali ločeno namizje, ločeno mapo s podatki in glasnost 0. Razvojna gradnja ima svojo identiteto in svojo mapo `ApricotPlayer2Beta`.
- Preizkusov ne poganjaj na uporabnikovih pravih podatkih in računih, medtem ko program teče. Izvoza piškotkov ne preizkušaj z njegovim odprtim brskalnikom, ker ga zapre.
- Gesel, žetonov in osebnih podatkov ne izpisuj, ne commitaj in ne pošiljaj drugim storitvam. Zasebni naslovi virov, na primer IPTV, ne smejo v zgodovino, dnevnik ali sinhronizacijo.
- Računa, aplikacije ali plačljive storitve pri zunanjem ponudniku ne ustvari brez uporabnikove potrditve.
- Privzeto dela en agent. Podagente uporabi le, kadar uporabnik to zahteva ali ločen pregled res izboljša rezultat. Števila hkratnih podagentov ne omejuj, le z najdražjim modelom naj ne tečeta dva hkrati. Podagent ne zaganja novih podagentov. Zgolj zaradi hitrosti ali branja dokumentacije jih ne uporabljaj. Council je izjema, kadar ga uporabnik zahteva.
- Beri ciljno in ne ponavljaj branja velikih delov repozitorija.
- Claude Code: glavni potek dela je Superpowers, vendar brez samodejnega `subagent-driven-development` in `dispatching-parallel-agents`. Če je pri delu na vmesniku na voljo skill `windows-desktop-accessibility`, ga uporabi; če se razlikuje od te datoteke, velja ta datoteka.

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
- Pri posodabljanju programa preveri uspešno zamenjavo in povrnitev po napaki. Posodobiti se morajo tudi uporabniki stare različice v Pythonu: v vrh `ApricotPlayer.zip` ne dodajaj novih vnosov, `rust/scripts/qualify_python_updater.py` pa preveri posodobitev z nje.
- Ko dodaš dejanje, nastavitev ali možnost glavnega menija, popravi tudi števila v preverjanju `--qualification-smoke` (`rust/apps/apricot-player/src/main.rs`). Sicer pade šele gradnja paketa.
- Naenkrat naj v isti mapi `target` teče samo en `cargo`.
- CI in gradnja paketov porabljata omejeno kvoto Blacksmith. `rust-ci.yml` zaženi ročno enkrat, ko je sklop končan in lokalno preverjen, ne po vsakem commitu.
- `rust-ci.yml` običajno preveri samo macOS. Windows preveri lokalno. V CI se Windows zažene na `main` ali z možnostjo `windows=true`; to izberi, kadar spremembe Windowsa niso preverjene lokalno, na primer pri delu na Macu.

## PR-ji, verzije in objave

- Končano delo sam commitaj, pushaj na delovno vejo in odpri PR.
- Po pregledu Council, odpravi ugotovljenih težav in uspešnih potrebnih preverjanjih sam združi PR, ko je pripravljen za združitev. Ne spremljaj ga v nedogled in ne čakaj na komentarje drugih oseb. Upoštevaj posebne pogoje uporabnika za izdajo ali združitev. Za Council uporabi modele, ki so v tistem trenutku na voljo. Na model, ki je dosegel limit, ne čakaj; v PR-ju napiši, kateri je manjkal.
- Tag, izdajo in lokalno namestitev naredi, ko uporabnik zahteva objavo, novo verzijo ali namestitev.
- Predizdaje nastajajo na veji `beta` in so na GitHubu označene kot prerelease. Stabilne izdaje nastajajo na `main`.
- Pri novi verziji uskladi `rust/Cargo.toml`, `rust/Cargo.lock`, `README.md`, `CHANGELOG.md` in `release-notes/v{verzija}.md`.
- Ko uporabnik naroči izdajo, jo izpelji do konca: združitev, paketa, tag, objava z vsemi datotekami in preverjanje objavljenega. Vmes ne sprašuj znova.
- CHANGELOG in release notes razdeli na Added, Changed in Fixed ter opiši, kaj uporabnik opazi. Stabilna izdaja povzame vse iz svojih bet.
- Paketa zgradi iz združenega commita, ki ga objavljaš. Preveri kontrolne vsote, različico, commit in kanal.
- `package_windows.ps1` zaženi brez preusmeritve `*>` ali `2>&1`, ker PowerShell izpis programa cargo sicer obravnava kot napako.
- Vsaka izdaja vsebuje štiri datoteke: `ApricotPlayerSetup.exe`, `ApricotPlayer.zip`, `ApricotPlayer-macOS-arm64.dmg` in `ApricotPlayer-macos-arm64.zip`. Imen ne spreminjaj, ker se nanje zanaša posodabljanje.
- Mac paket je podpisan z Developer ID in notariziran. Potrdilo in ključ sta v skrivnostih repozitorija (`MACOS_DEVELOPER_ID_*`, `MACOS_NOTARY_*`); potrdilo velja do 29. januarja 2028. Dokler ključa `MACOS_NOTARY_*` ni, paket zgradi z `notarize_later=true` in ga na Macu dokončaj z `rust/scripts/notarize_macos_with_xcode.sh`, ki uporabi račun v Xcodu. Pred objavo preveri `spctl` in `stapler validate` na prenesenem paketu.
- Issue zapri šele, ko je popravek objavljen in preverjen.
