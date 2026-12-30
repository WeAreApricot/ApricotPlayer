# TestFlight, App Store in izvozna skladnost

Preverjeno 30. decembra 2026. To je povzetek pravil in dejstev iz kode, ne pravno mnenje. Pred javno objavo pravila preveri znova.

## Kaj aplikacija šifrira

| Namen | Algoritem | Izvedba |
| --- | --- | --- |
| Varnostne kopije in sinhronizacija z računalnikom | Argon2id in XChaCha20-Poly1305 | lastna knjižnica [VaultBridge](../../ios/VaultBridge/) iz [vault.rs](../../rust/crates/apricot-sync/src/vault.rs) |
| Shranjeni viri IPTV in radia | CryptoKit in Keychain | iOS |
| Daljinski upravljalnik za računalnik | ChaCha20-Poly1305 in PBKDF2 | CryptoKit in CommonCrypto (iOS) |
| Omrežne povezave | TLS | iOS |

Algoritmi so standardni in javno objavljeni. Lastnega algoritma ni. Ker prve vrstice ne izvaja iOS, aplikacija **ne sodi** med tiste, ki uporabljajo samo šifriranje sistema.

## Odgovori v App Store Connect

1. Vrsta šifriranja: **standardni algoritmi namesto šifriranja v Applovem sistemu ali poleg njega**. Ne izberi »None of the algorithms mentioned above« in ne lastniškega šifriranja.
2. Distribucija v Franciji: za TestFlight pred objavo **ne**. Odgovor mora ustrezati državam, ki so izbrane za App Store.

[Applova tabela](https://developer.apple.com/help/app-store-connect/reference/export-compliance-documentation-for-encryption) pri standardnih algoritmih zunaj sistema zahteva samo francosko izjavo, in to le ob distribuciji v Franciji. Ameriški CCATS zahteva za lastniške algoritme.

Ključ `ITSAppUsesNonExemptEncryption` ostane izpuščen, dokler App Store Connect po teh odgovorih ne pokaže vrednosti, ki jo pričakuje za to aplikacijo. Brez ključa na vprašanji odgovorimo pri vsaki gradnji. Vrednosti `false` ne dodajaj samo zato, da vprašanje izgine.

## Pred javno objavo

- Izberi eno od poti: App Store brez Francije ali izjava pri francoski agenciji ANSSI, ki jo podpiše lastnik računa, in nalaganje potrdila v App Store Connect.
- Izvorna koda je javna pod GPLv3. Po [15 CFR 742.15(b)](https://www.law.cornell.edu/cfr/text/15/742.15) in [734.7(b)](https://www.law.cornell.edu/cfr/text/15/734.7) javno dostopna koda s standardnim šifriranjem in ustrezna prevedena aplikacija predvidoma nista pod nadzorom EAR. Koda objavljene različice mora zato ostati javno dostopna. Za izjavo odgovarja lastnik računa.
