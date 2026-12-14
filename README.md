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

Læg de rå billeder et vilkårligt sted (f.eks. `foto/raa/`) og kør scriptet med filerne **i den rækkefølge, de skal vises i**:

```bash
scripts/billeder.sh foto/raa/badekar.heic foto/raa/klipning.jpg foto/raa/skolefoto.jpg
```

Scriptet roterer efter EXIF, fjerner alle metadata (EXIF, GPS, XMP, farveprofil), skalerer til max 1200 px og gemmer som JPG i kvalitet 82 i `foto/klar/`. Det stopper, hvis der stadig er metadata tilbage, og uploader derefter `1.jpg … n.jpg` til R2. Originalerne røres ikke.

- **Udskift ét billede:** kør scriptet igen med alle billederne i den nye rækkefølge. Eller upload kun det ene:
  `npx wrangler r2 object put julegave/2.jpg --file foto/klar/2.jpg --content-type image/jpeg --remote`
- **Ændret antal billeder:** ret `CONFIG.photos` i `src/index.html`, så den har én linje pr. billede, og kør `npx wrangler deploy`. Hvis der nu er færre billeder end før, bliver de gamle `n.jpg` liggende i R2, men siden viser dem ikke. Du kan slette dem med `npx wrangler r2 object delete julegave/<n>.jpg --remote`.
- Brug `--kun-klar` for kun at klargøre billederne uden at uploade dem, og `--lokal` for at uploade til den lokale R2 (`wrangler dev`).

## Kode og besked (#setup)

1. Åbn `https://jul.rsvn.dk/#setup` (du skal have cookien).
2. Skriv koden (kun tal) og beskeden med koden til boksen, og tryk **Generér**.
3. Kopiér `secret: {...}` ind i `CONFIG.secret` i `src/index.html`. Sæt `CONFIG.codeLength` til det tal, der står i `// codeLength: N`.
4. `npx wrangler deploy`.
5. Tryk **Nulstil forsøg/lockout i denne browser**, hvis du selv har testet.

Siden bruger demo-koden `12345`, indtil du gør det. Koden og beskeden står aldrig i klartekst, kun som AES-GCM-krypteret data med en nøgle afledt af koden (PBKDF2, 250.000 iterationer).

> **Bemærk:** Repoet er offentligt på GitHub. En 5-cifret kode har kun 100.000 muligheder, så den krypterede besked kan knækkes offline af en, der har `CONFIG.secret`. Gør repoet privat, før den rigtige `secret` bliver committet.

## Godt at vide

- **Lockouten ligger i browseren** (`localStorage`, prefix `julegave_`). Den overlever en genindlæsning, men ikke et privat vindue eller en ryddet browser. Det er en drillegave og ikke en bankboks.
- **Lyd og rystelse** ved lockout kan slås fra med knappen under kodefeltet, og valget huskes. Rystelsen er slået fra, hvis telefonen beder om reduceret bevægelse. Lyden følger telefonens lydløs-knap på iPhone.
- **Billeder under en lockout:** Der kommer et nyt billede hvert `CONFIG.photoSeconds` (5) sekund, så en lockout på 15 sek. viser 3 billeder. Billederne trækkes tilfældigt, og intet billede vises igen, før alle har været vist. Så starter en ny runde, og den begynder aldrig med det billede, der lige blev vist. En genindlæsning viser det samme billede og bruger ikke nye.
- **Beskeder:** Der er én besked pr. forkert kode. Er der flere beskeder end billeder, blandes rækkefølgen, og den samme besked kommer aldrig to gange i træk.
- **Statistikken** på gevinst-siden tæller de billeder, der faktisk er blevet vist, og antallet af forkerte koder.
- **Skift nøglen:** `npx wrangler secret put ACCESS_KEY` med en ny værdi. Så holder gamle links og cookies op med at virke.

## Lokal udvikling

```bash
npm install
cp .dev.vars.example .dev.vars
scripts/billeder.sh --lokal <et par testbilleder>
npm run dev
```

Åbn derefter http://localhost:8787/?k=lokal-test-noegle.
