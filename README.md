# Julegave-lås

Kodeside med "straf-billeder" på `jul.rsvn.dk`. Den kører som en Cloudflare Worker uden frameworks og uden build-step.

```
src/worker.js        cookie-lås (hemmeligt link -> cookie), billeder fra R2, fælles headers
src/index.html       hele siden (kodefelt, lockout, gevinst, #setup), bygget ind i workeren
scripts/billeder.sh  klargør billeder (fjerner metadata, skalerer) og uploader til R2
wrangler.toml
```

**Adgang.** Låsen er den samme som på todo.rsvn.dk. `https://jul.rsvn.dk/?k=<ACCESS_KEY>` sætter en cookie, der holder i et år, og sender videre til `/`, så nøglen ikke bliver stående i adresselinjen. Uden gyldig cookie svarer **alt** med 404: siden, billederne, en forkert nøgle og andre metoder end GET/HEAD. Alle svar har `X-Robots-Tag: noindex, nofollow` og `Cache-Control: private, no-store`.

**Billeder** ligger i den private R2-bucket `julegave` som `1.jpg`, `2.jpg` … Workeren serverer dem på `/billeder/<n>.jpg`, først når cookien er tjekket. Bucketen har hverken r2.dev-adgang eller et custom domain. Billederne må aldrig i git: `foto/` og alle billedfiler står i `.gitignore`.

## Opsætning (én gang)

1. **R2.** Slå R2 til i Cloudflare-dashboardet (R2 Object Storage). Opret derefter bucketen:
   ```bash
   npx wrangler r2 bucket create julegave
   ```
   Nye buckets er private som standard. Tilføj ikke r2.dev-adgang eller et custom domain.
2. **Secrets.** De sættes aldrig i repoet:
   ```bash
   openssl rand -base64 18 | tr '+/' '-_'   # brug outputtet som ACCESS_KEY
   npx wrangler secret put ACCESS_KEY
   openssl rand -hex 32                      # brug outputtet som SESSION_SECRET
   npx wrangler secret put SESSION_SECRET
   ```
3. **Deploy.** `npx wrangler deploy`. `jul.rsvn.dk` oprettes automatisk som custom domain.
4. **QR-koden** skal pege på `https://jul.rsvn.dk/?k=<ACCESS_KEY>`.

## Billeder: tilføj eller udskift

Der er to sæt billeder:

- **Straf-billeder** (de pinlige) ligger som `julegave/1.jpg … n.jpg` og vises ved forkert kode.
- **Gave-billeder** (de pæne) ligger under en hemmelig sti `julegave/vinder/<token>/1.jpg … n.jpg` og toner ind og ud bag gevinst-skærmen. Stien står kun i den krypterede besked, så man kan ikke finde dem uden den rigtige kode, heller ikke med cookien.

Læg de rå billeder et vilkårligt sted (f.eks. `foto/raa/`) og kør scriptet:

```bash
scripts/billeder.sh foto/raa/*                  # straf-billeder
scripts/billeder.sh --vinder foto/vinder-raa/*  # gave-billeder
```

Scriptet roterer efter EXIF, fjerner alle metadata (EXIF, GPS, XMP, farveprofil), skalerer til max 1200 px og gemmer som JPG i kvalitet 82 i `foto/klar/` eller `foto/klar-vinder/`. Det stopper, hvis der stadig er metadata tilbage, og uploader derefter til R2. Originalerne røres ikke. Rækkefølgen er ligegyldig, for begge sæt vises i tilfældig rækkefølge.

- **Straf-billeder, ændret antal:** ret `CONFIG.photos` i `src/index.html`, så den har én linje pr. billede, og kør `npx wrangler deploy`. Er der færre end før, bliver de gamle `n.jpg` liggende i R2, men siden viser dem ikke. Du kan slette dem med `npx wrangler r2 object delete julegave/<n>.jpg --remote`.
- **Gave-billeder, ændret antal:** antallet står i den krypterede besked. Kør `#setup` (se nedenfor), og ret antallet.
- **Tokenet til gave-billederne** gemmes i `foto/vinder-token` og genbruges, når scriptet køres igen. Mangler filen (f.eks. på en anden maskine), laver scriptet et nyt token. Så skal stien også rettes i `#setup`.
- Brug `--kun-klar` for kun at klargøre billederne uden at uploade dem, og `--lokal` for at uploade til den lokale R2 (`wrangler dev`).

## Kode, besked og gave-billeder (#setup)

1. Åbn `https://jul.rsvn.dk/#setup` (du skal have cookien).
2. Skriv koden (kun tal), og tryk **Hent besked og billeder fra den nuværende kode**. Så udfyldes beskeden, stien og antallet af gave-billeder fra den nuværende `secret`.
3. Ret det, du vil ændre (beskeden, eller sti og antal efter en ny upload af gave-billeder), og tryk **Generér**. Skifter du kode, skal du hente med den gamle kode først og så skrive den nye kode, før du trykker Generér.
4. Kopiér `secret: {...}` ind i `CONFIG.secret` i `src/index.html`. Sæt `CONFIG.codeLength` til det tal, der står i `// codeLength: N`.
5. `npx wrangler deploy`.
6. Tryk **Nulstil forsøg/lockout i denne browser**, hvis du selv har testet.

Koden, beskeden og stien til gave-billederne står aldrig i klartekst, kun som AES-GCM-krypteret data med en nøgle afledt af koden (PBKDF2, 250.000 iterationer).

> **Bemærk:** Repoet er offentligt på GitHub. Med 8 cifre (100 mio. muligheder) tager det i størrelsesordenen en time på et kraftigt grafikkort at knække `CONFIG.secret` offline. Det er fint til en julegave, men gør repoet privat, hvis du vil være helt sikker.

## Godt at vide

- **Lockouten ligger i browseren** (`localStorage`, prefix `julegave_`). Den overlever en genindlæsning, men ikke et privat vindue eller en ryddet browser. Det er en drillegave og ikke en bankboks.
- **Lyd og rystelse** ved lockout kan slås fra med knappen under kodefeltet, og valget huskes. Rystelsen er slået fra, hvis telefonen beder om reduceret bevægelse. Lyden følger telefonens lydløs-knap på iPhone.
- **Billeder under en lockout:** Der kommer et nyt billede hvert `CONFIG.photoSeconds` (5) sekund, så lockouts på 5, 10, 15 … sek. viser 1, 2, 3 … billeder (op til loftet på 60 sek.). Billederne trækkes tilfældigt, og intet billede vises igen, før alle har været vist. Så starter en ny runde, og den begynder aldrig med det billede, der lige blev vist. En genindlæsning viser det samme billede og bruger ikke nye.
- **Beskeder:** Der er én besked pr. forkert kode. Er der flere beskeder end billeder, blandes rækkefølgen, og den samme besked kommer aldrig to gange i træk.
- **Statistikken** på gevinst-siden tæller de billeder, der faktisk er blevet vist, og antallet af forkerte koder.
- **Gevinst-skærmen:** konfetti-eksplosion fra midten og to kanoner fra hjørnerne, en lille fanfare (hvis lyd er slået til) og gave-billederne, der toner ind og ud bag et halvgennemsigtigt kort. Et nyt billede kommer hvert 4,5 sek. med et langsomt zoom.
- **Gevinsten huskes:** Når hun har knækket koden, viser siden gevinsten igen ved genindlæsning (koden gemmes i hendes browser). Nulstil-knappen i `#setup` fjerner den.
- **Skift nøglen:** `npx wrangler secret put ACCESS_KEY` med en ny værdi. Så holder gamle links og cookies op med at virke.

## Lokal udvikling

```bash
npm install
cp .dev.vars.example .dev.vars
scripts/billeder.sh --lokal <et par testbilleder>
npm run dev
```

Åbn derefter http://localhost:8787/?k=lokal-test-noegle.
