<div align="center">

<img src="docs/logo.svg" width="112" alt="MacSciriat">

# MacSciriat

**Scopri cosa occupa il tuo Mac e libera spazio in sicurezza.**

App nativa per macOS, scritta in SwiftUI: veloce, leggera e senza dipendenze.
Disponibile in 🇮🇹 italiano e 🇬🇧 inglese.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
[![Licenza MIT](https://img.shields.io/badge/licenza-MIT-yellow)](LICENSE)

[Funzioni](#-funzioni) · [Screenshot](#-screenshot) · [Installazione](#-installazione) · [Sicurezza](#%EF%B8%8F-sicurezza-prima-di-tutto) · [Permessi](#-permessi) · [Distribuzione](#-distribuzione) · [Licenza](#-licenza)

<br>

<img src="docs/screenshots/esplora.png" alt="Esplora: treemap e tabella delle cartelle" width="900">

</div>

---

## ✨ Funzioni

<table>
<tr>
<td width="50%" valign="top">

### 🗺️ Esplora
Scansiona la Home, l'intero disco o una cartella a scelta. Treemap e tabella ordinata per dimensione, con navigazione a breadcrumb (doppio clic per entrare).

- **In tempo reale** con FSEvents: l'albero si aggiorna da solo quando i file cambiano fuori dall'app.
- **Hardlink contati una volta sola** (Safari, uv, pnpm…), per dimensioni realistiche.

</td>
<td width="50%" valign="top">

### 📦 File più grandi
Tutti i file da 50 MB in su trovati nella scansione, sempre allineati con il disco: quelli eliminati spariscono subito dall'elenco.

</td>
</tr>
<tr>
<td valign="top">

### 🧹 Pulizia guidata
- Cestino, cache delle app, log, DerivedData, Archives e DeviceSupport di Xcode, Download (da rivedere a mano).
- **Cache dei browser**: Chrome, Brave, Edge, Arc, Vivaldi, Opera, Firefox, Zen, Safari… Solo dati rigenerabili: cookie, cronologia, password ed estensioni restano dove sono.
- **Cache per sviluppatori**: uv, pip, Poetry, conda, npm, pnpm, Yarn, Bun, Deno, Playwright, Cargo, Go, Gradle, Maven, pub, CocoaPods, SwiftPM, NuGet, Composer, Homebrew e tutto `~/.cache`.

</td>
<td valign="top">

### 🐳 Docker
Spazio occupato da immagini, container, volumi e build cache. Elimina le immagini non usate o lancia `docker … prune` mirati.

### 🤖 Modelli LLM
Ollama (spazio reale con i layer condivisi e i blob orfani), Hugging Face, LM Studio, GPT4All, Jan, Docker Model Runner, cache di whisper, llama.cpp, torch e MLX, file `.gguf` e `.safetensors` sparsi.

</td>
</tr>
<tr>
<td valign="top">

### 📱 Simulatori Xcode
Runtime installati (`simctl runtime delete`), dispositivi simulati da inizializzare o eliminare, simulatori non più disponibili.

</td>
<td valign="top">

### ⏳ Time Machine e backup
Snapshot APFS locali (eliminazione o `thinlocalsnapshots`), destinazioni e immagini di backup, backup di iPhone e iPad, spazio che macOS può liberare da solo.

</td>
</tr>
</table>

## 📸 Screenshot

<table>
<tr>
<td align="center"><img src="docs/screenshots/pulizia.png" alt="Pulizia guidata"><br><sub><b>Pulizia guidata</b></sub></td>
<td align="center"><img src="docs/screenshots/docker.png" alt="Docker"><br><sub><b>Docker</b></sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/llm.png" alt="Modelli LLM"><br><sub><b>Modelli LLM</b></sub></td>
<td align="center"><img src="docs/screenshots/simulatori.png" alt="Simulatori Xcode"><br><sub><b>Simulatori Xcode</b></sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/file-grandi.png" alt="File più grandi"><br><sub><b>File più grandi</b></sub></td>
<td align="center"><img src="docs/screenshots/time-machine.png" alt="Time Machine e backup"><br><sub><b>Time Machine e backup</b></sub></td>
</tr>
</table>

## 🚀 Installazione

### Scarica l'app

1. Scarica `MacSciriat-…-universal.zip` dall'[ultima release](https://github.com/cascarpato/MacSciriat/releases/latest) (Apple Silicon e Intel, macOS 14+).
2. Apri lo zip e trascina **MacSciriat** in *Applicazioni*.
3. Al primo avvio fai **clic destro → Apri** e conferma. L'app non è firmata con un certificato Apple Developer, quindi macOS la blocca con un doppio clic normale. In alternativa:
   ```sh
   xattr -dr com.apple.quarantine /Applications/MacSciriat.app
   ```

### Compila dai sorgenti

Servono macOS 14 o successivo e Xcode (o gli strumenti Swift 5.9+).

```sh
git clone https://github.com/cascarpato/MacSciriat.git
cd MacSciriat
./build-app.sh                 # crea build/MacSciriat.app
open build/MacSciriat.app
```

Per lo sviluppo:

```sh
swift build && swift run       # avvia l'app
swift test                     # esegue i test
./scripts/check-localization.sh  # verifica che ogni testo abbia la traduzione inglese
```

<details>
<summary><b>Opzioni di avvio</b> (utili per demo e screenshot)</summary>

<br>

```sh
open build/MacSciriat.app --args -section docker -windowSize 1400x960
open build/MacSciriat.app --args -scanPath ~/Progetti
```

| Opzione | Effetto |
|---|---|
| `-section <nome>` | Apre direttamente una sezione: `browser`, `largeFiles`, `cleanup`, `docker`, `llm`, `simulators`, `timeMachine` |
| `-scanPath <cartella>` | Avvia subito la scansione della cartella indicata |
| `-windowSize <L>x<A>` | Imposta la dimensione della finestra |

</details>

## 🌍 Lingue

L'app usa la lingua del sistema: italiano oppure inglese. Per sceglierne una solo per MacSciriat apri
*Impostazioni di Sistema → Generali → Lingua e Zona → Applicazioni*.

I testi sono scritti in italiano nel codice; la traduzione inglese è in `Resources/en.lproj/Localizable.strings`.
Le traduzioni vengono incluse da `./build-app.sh`: con `swift run` l'app è sempre in italiano.

## 🛡️ Sicurezza prima di tutto

- **Ogni eliminazione chiede conferma** e spiega cosa verrà toccato.
- Dove possibile i file vanno **nel Cestino**, quindi puoi recuperarli.
- I comandi definitivi (`docker rmi`, `ollama rm`, `brew cleanup`, eliminazione degli snapshot…) **lo dichiarano nella conferma**.
- Le cache dei browser si puliscono **solo a browser chiuso**; l'app può chiuderlo per te in modo normale, salvando schede e sessione.
- Le operazioni che richiedono privilegi usano il **dialogo standard di macOS** per la password.

## 🔐 Permessi

Per misurare tutte le cartelle, concedi l'**Accesso completo al disco** a MacSciriat in
*Impostazioni di Sistema → Privacy e sicurezza → Accesso completo al disco*.
Senza questo permesso alcune cartelle (per esempio quella di Safari) restano illeggibili e sono segnate con un lucchetto 🔒.

## 📦 Distribuzione

Oggi MacSciriat viene distribuita come zip nelle [release di GitHub](https://github.com/cascarpato/MacSciriat/releases), con una firma *ad-hoc*: funziona, ma al primo avvio macOS chiede di aprirla con **clic destro → Apri**.

Ci sono due strade per una distribuzione «ufficiale». Entrambe richiedono l'iscrizione all'[Apple Developer Program](https://developer.apple.com/programs/) (99 € l'anno).

### ✅ Consigliata: Developer ID e notarizzazione

L'app resta distribuita fuori dall'App Store, ma è firmata con un certificato Apple e verificata da Apple (notarizzata).

**Vantaggi**
- **Nessun avviso di macOS**: si apre con un doppio clic, senza «clic destro → Apri» né comandi da Terminale.
- **Tutte le funzioni restano**: Docker, Simulatori Xcode, Ollama, snapshot di Time Machine, `brew cleanup`, svuotamento del Cestino, analisi dell'intero disco.
- **Più fiducia**: Apple controlla l'app per software dannoso e la può revocare se compromessa, quindi chi la scarica sa che non è stata manomessa.
- **Nessuna revisione da superare**: ogni aggiornamento si pubblica subito, senza attendere Apple.
- **Distribuzione libera**: release di GitHub, il proprio sito e anche Homebrew (`brew install --cask macsciriat`).
- **Poche modifiche**: basta firmare con il certificato, attivare l'*hardened runtime* e inviare lo zip al servizio di notarizzazione; si può fare tutto con un solo script.
- **È la scelta di molte app simili**: CleanMyMac, per esempio, vende la versione completa dal proprio sito e ne tiene una ridotta sull'App Store.

### 🏪 Mac App Store

L'App Store obbliga ogni app Mac a girare nell'**App Sandbox**, isolata dal resto del sistema. Per MacSciriat significherebbe una versione ridotta.

**Vantaggi**
- **Visibilità**: l'app si trova cercando nell'App Store.
- **Installazione e aggiornamenti automatici**, gestiti da macOS.
- **Pagamenti gestiti da Apple**, se un giorno l'app diventasse a pagamento.
- **Massima fiducia** per chi installa solo dall'App Store.

**Limiti imposti dalla sandbox**

| Funzione | Nell'App Store |
|---|---|
| Esplora e File più grandi | ✅ Sì, scegliendo la cartella o il disco dalla finestra di selezione (come fa DaisyDisk) |
| Spostare file nel Cestino | ✅ Sì, nelle cartelle scelte dall'utente |
| Cache di app, browser e strumenti di sviluppo | ⚠️ Solo cartella per cartella, scelta dall'utente; le app di «pulizia» vengono esaminate con attenzione da Apple |
| Svuotare il Cestino | ❌ No, serve il controllo del Finder |
| Docker, Simulatori Xcode, Ollama, `brew`, `go clean` | ❌ No, non si possono avviare programmi esterni |
| Snapshot di Time Machine | ❌ No, servono `tmutil` e la password di amministratore |

Servirebbero inoltre un progetto Xcode con l'icona in un catalogo di risorse, la scheda su App Store Connect (descrizione, screenshot, informativa sulla privacy pubblicata online, scheda «Privacy») e il superamento della revisione di Apple.

### 🗺️ Piano

1. **Developer ID e notarizzazione** per la versione completa, pubblicata nelle release di GitHub.
2. **Cask Homebrew** per installarla con `brew install --cask macsciriat`.
3. **Eventuale versione «lite» per l'App Store**, solo con Esplora e File più grandi, compilata dallo stesso codice.

## 📄 Licenza

Distribuito con licenza [MIT](LICENSE).
