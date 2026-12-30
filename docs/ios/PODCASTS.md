# Podkasti na iPhonu

Podkasti so v Knjižnici in Iskanju. Omrežni viri morajo ustrezati pravilom App Transport Security. Uporabi HTTPS. Ob koncu predvajanja Player pokliče PodcastStore.shared.playbackFinished. Ob osvežitvi v ozadju aplikacija preda nove epizode upravljalniku prenosov.

iOS sam določi čas. Osvežitev ob odprtju, če je minilo 30 minut, in ročna osvežitev sta neodvisni od osveževanja v ozadju. Obvestilo ima v `userInfo` ključa `podcastFeedID` in `podcastEpisodeID` za morebitno odprtje epizode.

## Izmenjava z računalnikom

```swift
let data = try await PodcastStore.shared.exportSubscriptions(.desktop) // rss_feeds.json; .opml za druge aplikacije
let summary = try await PodcastStore.shared.importSubscriptions(data)  // sam prepozna OPML ali rss_feeds.json
```

`.desktop` je oblika namizne datoteke `rss_feeds.json` z naročninami, epizodami in stanjem poslušanja. Neznana polja, denimo poglavja in hitrost, se ohranijo. Uvoz združuje:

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
