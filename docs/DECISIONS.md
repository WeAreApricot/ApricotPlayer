# Trajne projektne odločitve

## D-001: Dostopnost je osnovna zahteva

Vse uporabniške funkcije morajo delovati s tipkovnico ter z NVDA in VoiceOverjem. Focus order, dostopna imena, kontekstni meniji, Escape vedenje in screen-reader obvestila so del funkcionalnosti, ne naknadna izboljšava.

## D-002: Beta razvoj ostane ločen od stable veje

Predizdaje se pripravljajo na `beta` in objavljajo kot prerelease, stabilne izdaje pa na `main`. Updater na stable kanalu ne sme ponujati beta izdaje.

## D-003: Imena datotek izdaje so nespremenljiva

Vsaka izdaja vsebuje:

- `ApricotPlayerSetup.exe`
- `ApricotPlayer.zip`
- `ApricotPlayer-macOS-arm64.dmg`
- `ApricotPlayer-macos-arm64.zip` (za posodabljanje na Macu)

Updater in uporabniška dokumentacija se zanašata na ta imena.

## D-004: Uporabniški podatki imajo prednost pred udobjem implementacije

Nastavitve, zgodovina, favorites, playlisti, queue, bookmarks, subscriptions, RSS podatki, pozicije in zadnja seja se zapisujejo varno in se pri namestitvi ali posodobitvi ne smejo izgubiti. Updater mora preveriti paket in omogočiti rollback celotnega runtimea.

## D-005: Običajna predvajalna pot mora ostati hitra

Fallbacki za cookies, alternativne YouTube cliente, HLS ali poškodovane streame se sprožijo šele po dokazani napaki. Običajen uspešen video ne sme zaradi njih dobiti dodatnega extraction klica ali zamika.

## D-006: Trenutni repo ima prednost pred starimi chati

Stari chati so pomembni za namen in razloge, vendar vsebujejo tudi že odpravljene buge, stare poti, prejšnjo monolitno arhitekturo in zaključene načrte. Ob konfliktu veljajo trenutna koda, testi, Git zgodovina, changelog in release notes.

## D-007: AudioVault spada v 1.0

AudioVault je potrjen pomemben feature ApricotPlayerja 1.0. Integracija je bila razvita in stabilizirana skozi beta izdaje ter ostaja del stabilnega izdelka.

## D-008: macOS mora imeti popolno funkcijsko pariteto

macOS izdaja ni okrnjena različica ApricotPlayerja. Imeti mora vse funkcije,
nastavitve, shortcute, kontekstne menije, podatkovne operacije in dostopne
tipkovnične poti, ki obstajajo na Windows. Windows uporablja Control, macOS pa
Command kot primarni modifier. Razlike so dovoljene samo za native sistemske
površine, kjer mora macOS implementacija ohraniti isto uporabniško dejanje.

Koda ostane v enem skupnem codebaseu s platformnimi adapterji. Vsak nov feature
mora biti implementiran in preverjen na obeh platformah v istem razvojnem ciklu.

## D-009: macOS paket je podpisan z Developer ID in notariziran

Od različice 2.3.1 je vsak objavljeni macOS paket podpisan z Developer ID, teče
v zaščitenem načinu (hardened runtime) in je notariziran. `build_macos_app.sh`
objavne identitete brez tega ne zgradi. Dovoljenje
`allow-unsigned-executable-memory` potrebuje LuaJIT v libmpv; brez njega macOS
program konča ob prvem predvajanju. Lastna preverjanja updaterja ostanejo
obvezna.

## D-010: ApricotPlayer je od 2.0 napisan v Rustu

Rust je nadomestil različico v Pythonu, z istimi imeni paketov in istimi
uporabniškimi podatki. mpv, yt-dlp, FFmpeg, Node in Rubber Band ostanejo zunanji
programi; njihovo ponovno pisanje ni del izdelka. Različica v Pythonu je od
2.3.0-beta.8 odstranjena iz repozitorija in ostaja v tagu `v1.0.21`.

## D-011: (zaključena) Rust 2.0 je bil do javne izdaje samo lokalen

Omejitev je veljala do objave 2.0. Zdaj za vse izdaje velja D-002.

## D-012: Sinhronizacija naprav najprej samo prek Google Drive

Sinhronizacija in varnostne kopije uporabniških podatkov (nastavitve, favorites, zgodovina, playlisti, pozicije, bookmarks, subscriptions, RSS, queue, obvestila) tečejo prek uradne ApricotPlayer registracije za Google Drive z omejenima dovoljenjema `drive.appdata` in `drive.file`. Drugi ponudniki počakajo.

- Sinhronizirano stanje je skrita datoteka v appDataFolder, varnostne kopije so v vidni mapi "ApricotPlayer Backups". Medijske datoteke se ne nalagajo; mape se preslikajo z aliasi, manjkajoče datoteke so označene kot nedosegljive.
- Šifriranje (Argon2id + XChaCha20-Poly1305) je privzeto vklopljeno, z geslom v Credential Managerju oziroma Keychainu in obnovitvenim ključem. Nova naprava se odobri z obstoječe naprave ali z obnovitvenim ključem.
- Privzeti način je v ozadju, privzeta strategija pametno združevanje; izbrisi se prenesejo, pri pozicijah zmaga zadnje poslušanje, nerazrešeni spori gredo v center za obvestila brez kraje fokusa.
- Ob prvi sinhronizaciji uporabnik izbere združevanje (privzeto), lokalno ali oblak; prepis zahteva dodatno potrditev in pred njim se naredi varnostna kopija.
- Hramba kopij: 7 dnevnih, 4 tedenske, 3 mesečne; ročne kopije ostanejo.
- OAuth odjemalca se vgradita ob gradnji iz `APRICOT_GOOGLE_CLIENT_ID`/`APRICOT_GOOGLE_CLIENT_SECRET`; skrivnost se nikoli ne commita.
