# ApricotPlayer za iPhone z VoiceOverjem

Oblikovna in vedenjska merila za [izvedbeni načrt](README.md). Primeri opisujejo pričakovani pomen. Točne sistemske besede, vrstni red namigov in izgovorjava vlog so odvisni od jezika in nastavitev VoiceOverja.

## Kako pridem do vsebine

Uporabimo sistemski `TabView` s štirimi stalnimi zavihki. Vsak ima svoj `NavigationStack`, položaj seznama, iskalni niz in zgodovino odpiranja. Nastavitve imajo vedno imenovan gumb v orodni vrstici začetnega zaslona. Zavihek se ob praznem seznamu ne umakne.

- **Poslušaj** začne z možnostjo Nadaljuj, nato sledijo nedokončano, Poslušaj pozneje, nove epizode in prilagodljive bližnjice do virov. Ob prvem zagonu sta prvi uporabni izbiri Odpri datoteko in Odpri povezavo. Prijava ni potrebna.
- **Knjižnica** je seznam z besedilom in simboli. Vsebuje priljubljene, sezname, podkaste, zaznamke, zgodovino, mape, radijske postaje in druge omogočene vire. Priljubljeni ukaz lahko pripnemo tudi na Poslušaj. V obeh primerih si zapomnimo dejansko mesto vstopa.
- **Prenosi** imajo razdelke V teku, Potrebno ukrepanje in Na napravi. Vrstica na zahtevo pove napredek in velikost. Brisanje prenosa obdrži epizodo, položaj in zaznamke.
- **Iskanje** je sistemski iskalni zavihek z iskalnim poljem, izbiro virov in razdelki rezultatov. Vrnitev iz rezultata ne odpre tipkovnice. Gumb za brisanje poizvedbe ohrani fokus v polju. Ob praznem zadetku ohranimo poizvedbo in ponudimo spremembo filtrov.

**Mini predvajalnik** uporabimo kot [sistemski dodatek zavihkom](https://developer.apple.com/videos/play/wwdc2025/323/). Pojavi se po prvi izbiri in nikoli sam ne dobi fokusa. Ima dve ločeni tarči, naslov za odprtje predvajalnika in Predvajaj oziroma Premor. V ožjem prostoru najprej umaknemo sliko. Obe tarči ostaneta dosegljivi tudi z največjo pisavo.

**Celotni predvajalnik** se odpre izrecno. Vrstni red branja je Zapri, naslov in avtor, položaj, nazaj za izbrani čas, Predvajaj ali Premor, naprej za izbrani čas, prejšnja in naslednja vsebina, hitrost, zaznamek, vrsta, poglavja, časovnik in dodatne možnosti. Prvi fokus je naslov. Pri živem toku brez časovnega zamika namesto drsnika podamo stanje V živo. Spreminjanje skladbe posodobi vsebino obstoječega zaslona. Ob odprtju vrste se vrnemo na njen gumb, ko jo zapremo.

**Primer poti.** Iz Knjižnice odprem Podkaste, oddajo in podrobnosti 37. epizode. Izberem Predvajaj. Predvajanje steče, fokus ostane na istem gumbu, ki zdaj omogoča premor. Če odprem predvajalnik prek mini predvajalnika in ga zaprem, sem na naslovu mini predvajalnika. Nato se z Nazaj vrnem na 37. epizodo, z naslednjim Nazaj na oddajo in s tretjim na Podkaste. Če sem do iste epizode prišel z iskanjem, je cilj moj rezultat iskanja.

## Videz in vedenje

- [Applove smernice za dostopnost](https://developer.apple.com/design/human-interface-guidelines/accessibility) in [VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover) določajo vedenje. Iz [analize Apple DESIGN.md](https://github.com/VoltAgent/awesome-design-md/blob/main/design-md/apple/DESIGN.md) uporabimo zadržano barvno paleto in jasno hierarhijo. Mere za spletne pasice ne določajo velikosti v aplikaciji.
- Sistemski naslovi, seznami, obrazci, iskanje, meniji in gumb Nazaj. SF Symbols ob besedilu. En marelični poudarek za aktivne ukaze z ločenimi različicami za svetli, temni in povečani kontrast. Za običajno besedilo preverimo vsaj 4,5 proti 1, za velike napise in bistvene grafične kontrole vsaj 3 proti 1. Izbor označimo tudi s kljukico in dostopnim stanjem. Izognemo se lastnim prosojnim plastem nad besedilom.
- Sistemske sloge Dynamic Type uporabimo za naslov, telo in podatek o trajanju. Aktivno območje najmanj 44 × 44 točk. Pri večjih pisavah zložimo podatke v več vrstic in premaknemo ukaze pod besedilo. Naslov in ime dejanja ostaneta dosegljiva v celoti. Preverimo zmanjšano gibanje, zmanjšano prosojnost, krepko besedilo, večji kontrast, ležečo postavitev in daljše prevode.
- Med počasnim osveževanjem obdržimo zadnje rezultate. Če jih še ni, prikažemo stanje nalaganja. Napaka ponudi konkreten popravek, denimo Ponovno izberi mapo. Prazna knjižnica vodi do uvoza. Preklic izbirnika vrne na izvor. Dovoljenje zahtevamo šele v trenutku uporabe.

## Vrnitev fokusa

1. Ob aktiviranju shranimo zavihek, primerek zaslona, razdelek, trajni ID pojavitve vrstice, vlogo gumba znotraj vrstice, vidno mesto ter sosednja ID-ja. Ista pesem je lahko v vrsti dvakrat. Sam naslov, ID posnetka ali indeks zato ne zadošča. Isti zapis ohranimo tudi za meni, dialog, izbirnik datoteke in modalni zaslon.
2. Ob običajnem prehodu uporabimo sistemsko navigacijo. Za nov zaslon s podrobnostmi predlagamo naslov, za urejanje prvo smiselno polje. Privzeti fokus velja samo ob prvem vstopu. Preklop zavihka ohrani stanje in spoštuje sistemski fokus zavihka.
3. Po končanem koraku Nazaj ali zaprtju najprej preverimo, ali je sistem fokus že vrnil. Enako ravnamo pri gumbu, sistemski gesti za vrnitev, dvoprstnem cikcaku VoiceOverja in zaprtju lista s potegom. Prekinjena gesta ne porabi shranjenega cilja. Lastno dejanje Escape uporabimo le, če sistemsko zapiranje manjka.
4. Če je potreben popravek, obnovimo prejšnji filter in položaj, prikažemo pravo vrstico po ID-ju in počakamo, da ciljni element obstaja v prikazanem seznamu. Nato enkrat zahtevamo [AccessibilityFocusState](https://developer.apple.com/documentation/swiftui/accessibilityfocusstate) za VoiceOver z `accessibilityFocused(_:equals:)`. Fokus tipkovnice vodimo ločeno. Brez naključnih časovnih zamikov, nenehnih poskusov ali ponovnega branja ob vsaki osvežitvi.
5. Dokler se podatki nalagajo, cilja ne razglasimo za izbrisanega. Če ga res ni več, izberemo naslednjo preživelo vrstico, nato prejšnjo, nato naslov razdelka ali gumb v praznem stanju. Ob izginotju gumba znotraj ohranjene vrstice izberemo to vrstico. Če je uporabnik že sam premaknil fokus ali zapustil zaslon, prekličemo čakajočo zahtevo.
6. Predvajanje, nov podatek o trajanju, naslov radijske skladbe, rezultat sinhronizacije ali odstotek prenosa ne premaknejo fokusa. Ohranimo stabilne vrstice med osvežitvijo. Ne ustvarimo novega seznama ob vsakem dogodku.

## Dejanja s potegom navzgor ali navzdol

Vsaka vsebinska vrstica ima eno glavno aktivacijo. S [poimenovanimi dejanji SwiftUI](https://developer.apple.com/documentation/swiftui/view-accessibility) uporabnik v rotorju Dejanja izbere ukaz s potegom enega prsta gor ali dol in ga izvede z dvojnim dotikom. Vrstica, meni Več, kontekstni meni in tipkovnica kličejo isti ukaz. Ne lovimo sistemskih gest. Predolgo zbirko manj pogostih ukazov odpremo prek Več dejanj.

| Element | Dvojni dotik | Primeri dodatnih dejanj |
| --- | --- | --- |
| Bližnjica Podkasti | Odpre podkaste | Pripni na Poslušaj, Skrij bližnjico |
| Oddaja | Odpre epizode | Osveži, Označi vse kot poslušano, Prenehaj spremljati |
| Epizoda | Odpre podrobnosti | Predvajaj ali Nadaljuj, Predvajaj naslednje, Prenesi, Poslušaj pozneje |
| Posnetek med zadetki | Predvaja na mestu | Predvajaj naslednje, Dodaj med priljubljene, Dodaj na seznam, Podrobnosti |
| Vnos v vrsti | Predvaja ta vnos | Premakni višje, Premakni nižje, Odstrani iz vrste |
| Prenos | Prikaže stanje ali odpre dokončano vsebino | Prekini, Ponovi ali Odstrani prenos glede na stanje |
| Zaznamek | Skoči na shranjeni čas | Preimenuj, Uredi čas, Izbriši zaznamek |
| Radijska postaja ali kanal | Začne predvajanje | Trenutna oddaja, Dodaj med priljubljene, Osveži vir |
| Mini predvajalnik, naslov | Odpre predvajalnik | Naslednja vsebina, Dodaj zaznamek, Odpri vrsto |

- Po dodajanju med priljubljene se dejanje preimenuje v Odstrani iz priljubljenih. Ne ponudimo Premakni višje pri prvem vnosu. Po premiku ostane fokus na premaknjenem vnosu in uporabnik izve nov položaj. Za dejanje ni treba vleči elementa po zaslonu. Brisanje izvirnika zahteva izrecno potrditev.
- Na drsniku položaja, hitrosti ali pasu EQ poteg gor oziroma dol [neposredno spremeni vrednost](https://developer.apple.com/videos/play/wwdc2026/220/). Uporabimo sistemski drsnik ali `accessibilityAdjustableAction`. Vrednost naj bo razumljiva, denimo »12 minut in 30 sekund od 48 minut«, »1,25-krat« ali »plus 2 decibela«. Za pogosta dejanja ostanejo na voljo ločeni gumbi.
- Predvajaj in Premor ohranita isto identiteto. Dvoprstni dvojni dotik preverimo kot sistemski Magic Tap. Dodamo lastno obravnavo le, če ukaz manjka. Ena gesta spremeni stanje natančno enkrat. Za dolge sezname zagotovimo naslove razdelkov in po potrebi rotor za poglavja ali zaznamke.
- Informativni rezultat sporočimo enkrat, na primer »Dodano v vrsto«. Če ga že pove kontrola, dodatno obvestilo izpustimo. Napredek in čas ne prekinjata branja. Napake ostanejo tudi v besedilu za brajico. Dekorativne naslovnice in simboli niso dodatne postaje fokusa. Hiter predogled se ne začne s premikom VoiceOverja.

<a id="rocni-preizkus"></a>
## Ročni preizkus

Na iPhonu z vklopljenim VoiceOverjem in po možnosti z zatemnjenim zaslonom izvedemo vsako pot brez vizualnega iskanja. Rezultat pri vsaki označimo kot uspešen, neuspešen ali nepreverjen. Pred izvedbo so vsi spodnji primeri nepreverjeni.

1. **Tri ravni.** Izvedi primer s 37. epizodo. Ponovi z gumbom Nazaj in cikcakom. Vsakič moraš slišati točno izvorno vrstico, tudi če je bila izven vidnega dela.
2. **Isti naslov dvakrat.** Odpri drugi istoimenski zadetek iz iskanja. Medtem dodaj nov rezultat nad njim. Zapri podrobnosti. Ostani na drugem izvirnem zadetku s staro poizvedbo in zaprto tipkovnico.
3. **Pozna osvežitev.** Zapri zaslon in takoj premakni fokus drugam. Dokončanje osvežitve ga ne vzame nazaj. Poskusi še z izbrisanim elementom in s praznim seznamom.
4. **Dejanja.** Na epizodi izberi Predvajaj naslednje in se dvakrat dotakni. Preveri en dodan vnos, eno potrditev in isto vrstico. V vrsti premakni drugi pojav iste epizode višje, ga odstrani in preveri soseda.
5. **Predvajalnik.** Z mini predvajalnika odpri celotni prikaz in vrsto. Zapri oba po vrsti. Preveri najprej gumb Vrsta in nato naslov mini predvajalnika. Ponovi s preklicem menija in potrditvenega okna.
6. **Med poslušanjem.** Spremeni hitrost in čas, uporabi Magic Tap, zakleni telefon, uporabi slušalke in se vrni v knjižnico. Ob novi skladbi in prenosu druge epizode se branje seznama ne prekine.
7. **Napaka in ponovitev.** Prekini omrežje, odpri vir in izberi Ponovi. Preveri dosegljivo napako, ohranjene vnose in smiselno vrnitev po uspehu. Pri zavrnjenem dostopu do mape naj bo dosegljiva nova izbira.
8. **Drugi načini upravljanja.** Ponovi z največjo pisavo, povečanim kontrastom, zmanjšanim gibanjem ter zunanjo tipkovnico. Posebej zabeleži preizkus z brajevo vrstico, če je na voljo. Preveri, da kratke potrditve ostanejo razumljive brez govora.
