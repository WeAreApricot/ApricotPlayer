# Potrjeni backlog

Ta datoteka vsebuje samo potrjeno prihodnje delo. Stare ideje iz chatov niso avtomatsko del backloga.

## ApricotPlayer za iPhone in sinhronizacija z računalniki

Potrjeno 30. decembra 2026. [Aplikacija za iPhone](ios/README.md) izhaja iz
2.3.0-beta.13 in nadomesti zamisel o spletnem vmesniku. [VoiceOver](ios/DESIGN.md)
je pogoj za vsako funkcijo. YouTube in Spotify sta v aplikaciji od gradnje 8,
v mejah [uradnih vmesnikov](ios/README.md#youtube-in-spotify).

- Nadaljuj na iPhonu, kjer se je poslušanje končalo na Windows ali macOS, in obratno.
  Preizkusi tudi namerni skok nazaj in različne poti do iste lokalne datoteke.
- Sinhroniziraj zaznamke, priljubljene, Poslušaj pozneje, sezname, podkaste,
  zgodovino, postaje in prenosljive nastavitve z obstoječim formatom Drive.
  Ohrani nepodprte zapise drugih naprav, šifriranje in obnovo kopije.
- Preizkusi dve napravi brez omrežja, konflikt, izbris, obnovo in povratno
  združevanje, preden omogočiš pisanje v pravo oddaljeno knjižnico.
- TestFlight za preizkus na napravi. Pred stabilno izdajo 2.3 potrdi delovanje
  iPhona ter podpis Developer ID in notarizacijo paketa za macOS.

## Razvrščanje možnosti v menijih

Status: potrjeno 2026-12-22, po `2.3.0-beta.5`; obseg je treba še določiti z uporabnikom.

Uporabnik naj lahko sam določi vrstni red možnosti v menijih, poleg skrivanja v
Customize main menu. Razvrščanje mora delovati samo s tipkovnico, ohraniti fokus
na premaknjeni možnosti in na kratko povedati novo mesto. Vrstni red se ob
posodobitvah ne sme izgubiti; nova možnost se pojavi na svojem privzetem mestu.

## Filmi in serije za vire Stalker (IPTV)

Status: potrjeno 2026-11-15 za pozneje. Zdaj viri Stalker podpirajo samo TV v živo.

## Že zaključeno, ne backlog

Rust 2.0, izdaja za macOS, AudioVault in `docs/ROADMAP_1.0.md` so izvedeni. Kaj je
bilo dodano, piše v `CHANGELOG.md`.
