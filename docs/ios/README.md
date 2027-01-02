# ApricotPlayer za iPhone

Izvedbeni načrt za prvo samostojno aplikacijo v SwiftUI. Izhodišče sta stabilna izdaja 2.2.2 in razvojna veja 2.3.0-beta.13 (`061bfba`). Izvedba je v [projektu za iOS](../../ios/). Spodnji koraki so merila za preverjanje.

**Prvi cilj je poslušanje na telefonu brez računalnika.** V Datotekah izberem zvočno knjigo, jo poslušam z zaklenjenim zaslonom, dodam zaznamek ter naslednji dan nadaljujem. Medtem lahko brskam po knjižnici. Ob zaprtju predvajalnika VoiceOver prebere isti gumb ali vrstico, s katere sem ga odprl. Za to pot ne potrebujem računa pri ponudniku vsebin, strežnika ali povezave v internet.

[Zasloni, dejanja in preizkus z VoiceOverjem](DESIGN.md) so del meril za dokončanje vsakega koraka. YouTube se predvaja v uradnem vidnem predvajalniku, Spotify pa v svoji aplikaciji, ki jo ApricotPlayer upravlja. Obstoječe knjižnice na drugih napravah morajo vseeno ohraniti njegove zapise.

## Namestitev brez javne objave

1. **Razvoj.** Simulator in preizkus iz Xcoda s plačljivo ekipo. Začasna možnost je Personal Team. Na telefonu povežemo Mac, potrdimo zaupanje in način za razvijalce ter izberemo ekipo za podpis. [Profil velja 7 dni od izdaje](https://developer.apple.com/help/account/basics/about-your-developer-account/). Po izteku aplikacijo spet zgradimo in namestimo iz Xcoda. Predhodni izbris ni del postopka.
2. **Vsakodnevna osebna uporaba.** Za trajnejšo namestitev uporabimo [Apple Developer Program](https://developer.apple.com/programs/whats-included/) in razvojna namestitev iz Xcoda na registrirani iPhone. Za razpošiljanje podpisane gradnje registriranim napravam je na voljo tudi [Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/). Obe možnosti delujeta brez javne objave in brez TestFlighta. Zabeležimo dejanski datum poteka v podpisani gradnji. [Veljavnost profila je običajno največ eno leto](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles), lahko manj. Pred potekom preverimo članstvo, certifikat in profil ter znova podpišemo in namestimo gradnjo. Samo obnova članstva ne spremeni nameščene kopije.
3. **Prednostna pot za preizkušanje.** [TestFlight](https://testflight.apple.com/) omogoča samodejne posodobitve. Vsaka gradnja ima največ 90 dni od nalaganja. Novo številko gradnje naložimo in omogočimo preizkuševalcem na primer vsakih 60 dni. Preverimo namestitev nove različice. Časovnik stare se ne podaljša. Začnemo z [interno skupino](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/). Za zunanje preizkuševalce upoštevamo še [Beta App Review](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/). Apple za TestFlight pričakuje namen javne distribucije in skladnost s [pravili 2.2 in 5.2.3](https://developer.apple.com/app-store/review/guidelines/).

Začasni prototip uporablja ločen identifikator in poskusne podatke. Pred prvo trajno knjižnico določimo ekipo in stalni Bundle ID. Pred menjavo ekipe ali načina distribucije omogočimo izvoz in obnovo ter na poskusnih podatkih preverimo datoteke, zaznamke in dostop do Keychaina. Ne predpostavljamo, da iOS ob menjavi podpisa vse prenese.

## Vrstni red izvedbe

Vsak korak je samostojno preverljiva sprememba. Ob težavi s ponudnikom lahko nadaljujemo lokalne funkcije. Oznake P0–P6 določajo vrstni red dela in ne pomenijo datumov izida.

### P0 · Projekt in preizkus fokusa

- V obstoječem repozitoriju dodamo `ios/ApricotPlayer.xcodeproj`, aplikacijo, deljeno shemo, teste modelov in teste vmesnika. Swift 6.4, SwiftUI, brez zunanjih ogrodij za prvi korak. Podpiramo iOS 26 in novejše.
- Prva delujoča pot ima knjižnico, dolg seznam s ponovljenimi naslovi, podrobnosti in modalni predvajalnik. Akcije iz skupnega modela spreminjajo lokalno vrsto. Namensko preizkusimo pozni prihod podatkov, vrnitev na vrstico zunaj zaslona in izbris.
- **Prehod na P1** zahteva uspešno gradnjo in samodejne teste identitete ter navigacije. Že pri tem koraku preverimo vračanje fokusa na telefonu, če je na voljo. Brez ročne potrditve ostane dostopnost označena kot nepreverjena.

### P1 · Prva uporabna gradnja na telefonu

- Sistemski izbirnik datotek, ena lokalna datoteka in neposreden naslov HTTPS. Najprej MP3, M4A in podprti tokovi HLS. Zaščitenega ali nepodprtega vira ne zapišemo kot uspešno predvajanje. Ločimo odpiranje na mestu od izrecnega uvoza kopije za uporabo brez povezave.
- Predvajanje, premor, prejšnja in naslednja vsebina, nastavljiv preskok, hitrost, drsnik časa, zaznamki, priljubljene, vrsta in časovnik spanja. Obnovimo položaj, tudi po namernem skoku nazaj. Ponovni zagon ponudi nadaljevanje brez samodejnega zvoka.
- **Preizkus** na napravi vključuje vsaj 15 minut z zaklenjenim zaslonom, slušalke, prekinitev zaradi klica, odklop slušalk, premor, nov zagon brez omrežja in ponovno odprtje zaznamka. Poslušanje se ob odklopu ne prestavi glasno na zvočnik. Vsa dejanja so izvedljiva z VoiceOverjem.

### P2 · Podkasti, radio in prenosi

- RSS in Atom prek povezave, imenik podkastov, kategorije, OPML v obe smeri, epizode, sledenje, nepredvajano, označitev poslušanja in samodejni prenosi po izbiri. Radio Browser s filtri, lastne postaje, priljubljene, zadnje postaje, trenutno predvajana skladba in ponovitev informacije na zahtevo.
- Za dovoljen prenos datoteke uporabimo URLSession za prenos v ozadju. Za dovoljeni HLS preizkusimo AVAssetDownloadURLSession posebej. Prikažemo velikost, stanje, prekinitev, ponovitev in odstranitev lokalne kopije. Preverimo premalo prostora, prekinjen prenos, dvojnik ter obnovo čakalne vrste po ponovnem zagonu.
- Obvestila o novih epizodah hranimo tudi v aplikaciji. Sistem za obvestila vprašamo šele ob vklopu. Osvežitev ob odprtju in ročna osvežitev vedno delujeta. iOS določa čas izvajanja v ozadju.
- **Preizkus** zahteva uvoz dveh virov, prenos epizode, poslušanje v letalskem načinu in vrnitev v isto kategorijo. Prekinjen radijski tok ne sme izgubiti izbrane postaje ali neskončno ponavljati napake.

### P3 · Knjižnica in Poslušaj

- Mape iz Datotek z obnovo dovoljenj, lokalni zvok in video, podprte zvočne sledi, urejanje, preimenovanje in deljenje. Brisanje iz knjižnice je ločeno od brisanja datoteke. Dodamo urejevalnik seznamov, večkratno izbiro, uvoz M3U/M3U8, PLS, XSPF, ASX in CUE po preizkusu vsakega formata ter izvoz M3U8, M3U in JSON.
- Zgodovina z možnostjo izklopa, Poslušaj pozneje, nedokončano, pametni seznami, razvrščanje, naključno predvajanje in ponavljanje. Iskanje po knjižnici, podkastih, mapah in prepisih. Viri rezultatov imajo stalne razdelke. Deljenje povezave iz druge aplikacije naj omogoči shranjevanje za pozneje.
- Poglavja, SRT/VTT, skok na zadetek v prepisu, branje podnapisov po izbiri in besedila, kjer so na voljo. Hiter predogled se sproži le na zahtevo. Ob koncu obnovi vrsto, položaj in predhodno stanje, brez vpisa v zgodovino.
- **Preizkus** vključuje dva istoimenska posnetka, dvakrat isti posnetek v vrsti, manjkajočo mapo, spremembo vrstnega reda in iskanje med predvajanjem. Naslednja skladba sledi prikazanemu vrstnemu redu.

### P4 · Prenos podatkov med računalnikom in telefonom

- Že v P1 določimo identitete in zgradimo majhne umetne vzorce. Najprej lokalni izvoz, predogled in uvoz z možnostjo razveljavitve. Za Drive najprej branje v ločeno poskusno knjižnico, nato združevanje, šele nato pisanje. Ohranimo šifriranje in obstoječi format varnostnih kopij.
- Prvi sklop so položaji, zaznamki, priljubljene, Poslušaj pozneje, podkasti in seznami. Nato zgodovina, naročnine, postaje ter prenosljive nastavitve in EQ. Vrsta in obvestila ostanejo po izbiri. Namiznih bližnjic ali skritih menijev ne prepišemo z nastavitvami telefona. Zvočne datoteke se ne prenašajo s sinhronizacijo. Za manjkajočo mapo ponudimo povezavo z mapo v Datotekah.
- **Preizkus** na izoliranem profilu simulira dve napravi brez povezave, nameren skok nazaj, izbris, konflikt, napačen obnovitveni ključ, izpad med pisanjem in obnovo kopije. Poslušanje na računalniku se nadaljuje na telefonu in obratno. Brez uspešnega povratnega preizkusa ostane oddaljeno pisanje izklopljeno.

### P5 · Katalogi, računi in televizija

Izvedljivost preverimo že po P0 z majhnimi ločenimi preizkusi. Za vsak vir zapišemo, ali podpira iskanje, prijavo, predvajanje v aplikaciji, ozadje, skoke, prenose in spremembe računa. Vmesnik ponudi samo preverjene možnosti.

- **AudioVault** ima prednost med dodatnimi katalogi. Preverimo dovoljeni način prijave, filme z zvočnim opisom, serije, epizode, novosti, prenos in varno odpiranje paketov. Omejimo velikost in ciljne poti. Brez podprtega dostopa ponudimo odprtje pri viru.
- **IPTV** začnemo z M3U iz datoteke ali naslova in vodnikom EPG. Nato sledijo Xtream, Stalker, živi programi, filmi in serije glede na podporo protokolom in kodekom. Osvežitev ohrani kanal po ID-ju. Ob napaki ostane zadnji uspešen vodnik. Preverimo trenutno in naslednjo oddajo z VoiceOverjem.
- **SoundCloud** omogočimo prek uradnih povezav. Za predvajanje v aplikaciji preverimo dostop do uradnega vmesnika in dovoljenja glede vsebine. Pri posodobitvah knjižnice na računalniku ohranimo nedostopne zapise drugih ponudnikov.

### P6 · Napredni zvok in orodja

- Govor in knjige imajo prednost. Dodamo razveljavitev skoka, vračanje po premoru, preskok uvoda in zaključka, odstranitev tišine, preostali čas glede na hitrost, A–B in shranjene odlomke. Preizkusimo predvajanje brez premora in prelivanje med skladbama.
- Za lokalno vsebino preizkusimo AVAudioEngine, 15-pasovni EQ, prednastavitve, ReplayGain, bas, zaščito pred popačenjem, ločeno višino tona, zaznavo in popravek tempa ter sezname po BPM. Preverimo porabo baterije, premike časa in prehode med izhodi. Funkcije zvočnega procesiranja omogočimo le za preverjene načine predvajanja.
- Snemanje mikrofona z dovoljenjem, premorom in reševanjem nedokončane datoteke. Zajem zvoka drugih aplikacij ni del obljubljenega obsega. Izvoz odlomkov, lokalna obdelava ter pretvorba datoteke ali mape v podprtih formatih naj privzeto ustvarijo kopijo. Prepis govora preverimo glede na jezik in podporo naprave. Namiznih izvršljivih programov ne prenašamo na telefon.
- **Preizkus** za vsak podprti format preveri trajanje, oznake, predvajanje rezultata, preklic in nedotaknjen izvirnik. Za učinke primerjamo stanje pred in po premoru ter govor VoiceOverja med spremembo.

## Pokritost namiznega menija

Vsaka vrstica pove, kje funkcijo najdemo na telefonu. Oznaka koraka pomeni začetek izvedbe. Preverjanje celotne funkcije opisujejo merila zgoraj.

| Korak | Ukazi iz namiznega kataloga | Pot na telefonu |
| --- | --- | --- |
| P1 | `play_file`, `direct_link`, `resume_last_session` | Poslušaj in sistemski izbirnik datotek |
| P1 | `playback_queue`, `sleep_timer`, `bookmarks`, `favorites` | Predvajalnik in dejanja vrstice, shranjeno tudi v Knjižnici |
| P2 | `current_downloads`, `notification_center` | Prenosi in obvestila na zavihku Poslušaj |
| P2 | `rss_feeds`, `radio` | Knjižnica in iskanje po virih |
| P3 | `play_folder`, `history`, `playlists` | Knjižnica |
| P3 | `listening`, `search` | Poslušaj in Iskanje, najprej po lokalnih podatkih |
| P4 | `drive_sync` | Nastavitve, Sinhronizacija in kopije |
| P5 | `audiovault`, `iptv` | Knjižnica, če je vir omogočen |
| Delno | `trending`, `my_youtube`, `subscriptions` | Knjižnica → YouTube. Iskanje, trenutno priljubljene, naročnine, seznami in priljubljene prek uradnega API-ja. Poslušaj pozneje in zgodovina sta povezavi. Brez lokalnega uvoza naročnin in skupnega seznama novih videov. |
| P6 | `recording`, `file_converter`, `folder_converter` | Orodja v Knjižnici in dejanja datotek |
| Vsi | `diagnostic_report`, `settings` | Nastavitve in pomoč |
| iOS | `update_available`, `exit` | Distribucija upravlja posodobitve. Predvajalnik ima ukaz Ustavi, iOS upravlja življenjski cikel. |
| Delno | `spotify` | Knjižnica → Spotify. Iskanje, knjižnica, seznami, priljubljene, vrsta, naprave in upravljanje aplikacije Spotify. Brez razvrščanja po tempu in pametnih seznamov. |

## YouTube in Spotify

Na iPhonu uporabljamo samo uradne vmesnike. To določa, kaj je mogoče.

| | YouTube | Spotify |
|---|---|---|
| Predvajanje | Uradni predvajalnik IFrame, samo dokler je viden. Brez ozadja, prenosov in ločenega zvoka. | Aplikacija Spotify na iPhonu ali drugi napravi. ApricotPlayer jo upravlja prek Spotify Connect. |
| Prijava | Ni potrebna za iskanje in predvajanje. Isti odjemalec OAuth kot Google Drive, a ločena prijava. | Obvezna, z naročnino Premium. |
| Omejitev | Kvota YouTube Data API velja za vse uporabnike skupaj. Iskanje zato steče samo na ukaz. | V razvojnem načinu največ pet uporabnikov, dodanih na nadzorni plošči Spotify. |
| Ni na voljo | Poslušaj pozneje in zgodovina prek API-ja | Vsebina seznamov, ki jih je pripravil Spotify. Predvajati jih je mogoče. |

Vsaka storitev ima svoje zaslone. Njunih zadetkov ne mešamo med seboj ali z lokalnimi, ker tega pravila Spotifyja ne dovolijo. Vsebine ne shranjujemo. Žeton za osvežitev je v Keychainu.

## Kako uporabimo obstoječi Rust

- [Katalog menija](../../rust/crates/apricot-core/src/menu.rs) določa obseg. [Navigacija](../../rust/crates/apricot-core/src/navigation.rs) hrani `RouteFrame`, `FocusId` in izbrani element. SwiftUI naj vodi svoj sklad zaslonov. Rust in Swift ne smeta hkrati odločati, kam se uporabnik vrne.
- [MediaItem](../../rust/crates/apricot-core/src/media.rs) loči trajni naslov od začasnega toka. Identiteta zapisa, mesta v vrsti in dovoljenja za lokalno datoteko so različni podatki. Za P1 uporabimo majhno lokalno shrambo z različico sheme, atomskim zapisom in preizkusom selitve. Zgledujemo se po [shranjevanju položajev](../../rust/crates/apricot-storage/src/playback_position_file.rs). Položaj zapišemo po skoku, premoru, menjavi skladbe, prehodu v ozadje in občasno med poslušanjem. Ločimo začasni predpomnilnik, trajne prenose in uvožene izvirnike.
- Pred P2 preverimo gradnjo `apricot-core`, `apricot-media` in `apricot-storage` za `aarch64-apple-ios` in `aarch64-apple-ios-sim`. Prvi poskus naj isti [RSS](../../rust/crates/apricot-media/src/podcast_feed.rs) in [OPML](../../rust/crates/apricot-media/src/podcast_opml.rs) prebere na Macu in telefonu. Če je uporaben, pripravimo majhen statični XCFramework z vmesnikom C, jasno določenim lastništvom pomnilnika in obravnavo napak. Klici naj prenašajo cele rezultate, ne posameznih premikov fokusa. Ob težavi s prevajanjem izoliramo odvisnost in uporabimo iste vhodne primere za preverjanje začasne izvedbe v Swiftu.
- [Sinhronizacija](../../rust/crates/apricot-sync/src/profile.rs) izbere prenosljiva polja. [Združevanje](../../rust/crates/apricot-sync/src/merge.rs) razlikuje manjkajočo kategorijo od izbrisanega zapisa. Uporabimo preizkušeno skupno logiko in obstoječe šifriranje. Izločimo odvisnosti namizne platforme. [Prijava za računalnik](../../rust/crates/apricot-sync/src/oauth.rs) uporablja lokalni strežnik. Na telefonu predvidimo odjemalca OAuth za iOS, sistemsko prijavo s PKCE in Keychain. Pred pisanjem potrdimo, da isti projekt Google omogoči dostop do pričakovanih podatkov Drive. Ob neznani različici ustavimo uvoz in zadržimo vse zapise.
- [Namizni predvajalnik](../../rust/crates/apricot-playback/src/options.rs), [iskanje z yt-dlp](../../rust/crates/apricot-platform/src/ytdlp_youtube.rs) in [snemanje](../../rust/crates/apricot-platform/src/recording.rs) so opisi vedenja. Prva mobilna gradnja ne potrebuje mpv, izvajanja zunanjih procesov ali branja piškotkov iz brskalnika.

## Odgovornosti na iOS

1. **Vmesnik.** SwiftUI Pro in [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/) pri vsakem zaslonu. Funkcije ločimo po mapah. Opazljivi model na glavnem izvajalcu hrani izbor, navigacijo, napake in prikaz predvajanja. Omrežje, odpiranje arhivov in indeksiranje tečejo zunaj njega. Prekličemo zastarele zahteve. Rezultat starega iskanja ne sme prepisati novega.
2. **Zvok.** Ena seja predvajanja za celotno aplikacijo, AVPlayer in [AVAudioSession za predvajanje](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback) z ozadjem za zvok. Ukazi iz aplikacije, slušalk, zaklenjenega zaslona in nadzornega središča se stekajo v isto stanje. Za iOS 27 preizkusimo [Now Playing](https://developer.apple.com/videos/play/wwdc2026/312/). Za starejši cilj uporabimo MPNowPlayingInfoCenter in MPRemoteCommandCenter. Preverimo Bluetooth in AirPlay. Nikoli ne registriramo dveh izvajalcev istega ukaza.
3. **Zasebnost.** Izbira datoteke in dovoljenje zanjo ostaneta lokalna. Za zasebni IPTV shranimo samo sklic na vir in kanal. Prepovemo zasebne URL-je, prijave in žetone v zgodovini, deljenju, diagnostiki, medijskih metapodatkih ter sinhronizaciji. Izvoz diagnostike ima predogled. Brisanje lokalnih podatkov ločimo od oddaljenega izbrisa. Pred distribucijo preverimo licence, dovoljenja, zasebnost in popis dejansko prenesenih podatkov.
4. **Nastavitve.** Prilagajanje začetnega zaslona, privzeti skoki in hitrosti, pogostost obvestil, upravljanje prostora, jeziki, bližnjice za zunanjo tipkovnico ter izvoz in obnova. Uskladimo ključe z [namiznim katalogom](../../rust/crates/apricot-app/locales/rust_strings.json) in preverimo vseh 27 jezikov v katalogu String Catalog. Za nova besedila preverimo števila, čase, vrstni red parametrov in izgovorjavo. Posodobitve upravlja izbrani način distribucije. Sistemska dejanja nadomestijo namizni izhod iz aplikacije in globalne bližnjice.

## Preverjanje pred vsako naslednjo gradnjo

- Swift Testing za izbiro cilja fokusa, vrstni red, podvojene naslove, zaznamke, obnovo seje, časovnik in prehode med stanji. Za skupni Rust dodamo ciljne teste ustreznega paketa. Pri spremembah skupne logike ponovno preverimo obe namizni platformi.
- XCUITest za posamezne poti, [samodejni pregled dostopnosti](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app), velikost pisave in napake. Gradnja za simulator ter nepodpisana gradnja za napravo pred prvim podpisovanjem. Za preizkuse uporabljamo lastne majhne vzorce.
- Na napravi izvedemo [ročni preizkus](DESIGN.md#rocni-preizkus) in zapišemo različico iOS, gradnjo, izvorni element, dejanje, slišano in pričakovano. Izguba fokusa, nedosegljivo dejanje, izguba podatkov ali nepričakovan zagon zvoka zadržijo izdajo. Manjkajoč preizkus ostane označen kot nepreverjen.
- Ob vsaki večji namizni spremembi primerjamo katalog menija, [Poslušaj](../../rust/crates/apricot-shell/src/listening.rs), [politiko sinhronizacije](../../rust/crates/apricot-sync/src/policy.rs) in zadnje opombe ob izdaji. Vsako novo funkcijo uvrstimo v ustrezen korak ali opišemo omejitev za iOS.
