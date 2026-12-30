# Podkasti na iPhonu

Podkasti so v Knjižnici in Iskanju, nove epizode pa tudi na začetnem zavihku Poslušaj. Omrežni viri morajo uporabljati HTTPS. Ob koncu predvajanja Player pokliče `PodcastStore.playbackFinished`.

iOS sam določi čas osvežitve v ozadju. Ob zagonu aplikacija uporabi omrežje samo, če uporabnik v možnostih podkastov vklopi Osveži ob zagonu aplikacije. Zaslon Podkasti osveži vire, ki niso bili preverjeni zadnjih 30 minut.

## Samodejni prenosi

- `PodcastStore.pendingDownloads` hrani epizode, ki čakajo na prenos. Zapis se odstrani šele, ko jih `Downloads` shrani, zato jih ponovni zagon ne izgubi.
- `AutomaticDownloads.run` začne čakajoče prenose in uporabi pravila podkasta. Kliče ga RootView ob novih epizodah, menjavi posnetka in odhodu v ozadje, `runInBackground` pa naloga v ozadju.
- Pravilo Ohrani prenesene odstranjuje samo samodejne prenose. Datoteke, ki se predvaja ali je začeta, ne odstrani nobeno pravilo.
- Omejitev prostora velja za vse samodejne prenose skupaj. Dokler strežnik ne pove velikosti, se ocenjuje po trajanju.

## Obvestila

`NoticeCenter` hrani zadnjih 200 vnosov v `Application Support/Notices/notices.json`. Vnos posnetek imenuje z oznako, nikoli z naslovom URL. Dotik sistemskega obvestila odpre `OpenRequests.target`.

## Zasebni viri

Uporabniško ime in geslo sta samo v Keychainu pod ključem `podcast.<id>`. V datoteki podkastov je le `hasLogin`. Glava se pošlje viru in zvoku na istem strežniku prek HTTPS. V izvozu za računalnik takšen vir nima epizod.

## Izmenjava z računalnikom

```swift
let data = try await PodcastStore.shared.exportSubscriptions(.desktop) // rss_feeds.json; .opml za druge aplikacije
let summary = try await PodcastStore.shared.importSubscriptions(data)  // sam prepozna OPML ali rss_feeds.json
```

`.desktop` je oblika namizne datoteke `rss_feeds.json` z naročninami, epizodami in stanjem poslušanja. Hitrost, uvod, zaključek in poglavja uporabljajo ista polja v `extra` kot na računalniku. Neznana polja se ohranijo. Uvoz združuje:

- naročnin ne odstrani in ne prenaša izbrisov;
- epizoda, poslušana na eni napravi, postane poslušana, preklic poslušanosti pa se ne prenese;
- kategorija na telefonu ima prednost pred uvoženo.

Za sinhronizacijo, ki mora prenašati tudi izbrise in konflikte, je potrebno združevanje iz `rust/crates/apricot-sync`.

## Podatki

`Application Support/Podcasts/podcasts.json` se zapisuje atomsko in ima različico sheme. Poškodovano datoteko preimenujemo in ohranimo. Datoteke novejše različice ne prepišemo. Epizode, ki jih založnik umakne iz vira, ostanejo v arhivu, največ 5000 na podkast.

## Ročni preizkus z VoiceOverjem

Fokusa in izgovorjave samodejni testi ne preverijo.

1. Odpri podkast, nato epizodo nižje na seznamu, in se vrni z gumbom Nazaj ter s cikcakom. Fokus mora biti na isti epizodi.
2. Na epizodi s potegom gor ali dol preveri Predvajaj, Prenesi, Označi kot poslušano in Dodaj med priljubljene. Vsako dejanje se pojavi enkrat.
3. Odstrani srednjo naročnino. Fokus mora biti na naslednji.
4. Dodaj neveljaven naslov. Fokus mora biti na napaki, vnos pa ohranjen.
