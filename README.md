# MacSciriat

App nativa macOS (SwiftUI) per analizzare lo spazio su disco e liberarlo.

![Esplora: treemap e tabella delle cartelle](docs/screenshots/esplora.png)

## Funzioni

### Analisi
- **Esplora**: scansione di Home, intero disco o cartella a scelta; treemap + tabella ordinata per dimensione, navigazione a breadcrumb (doppio clic per entrare in una cartella).
  - Aggiornamento **in tempo reale** con FSEvents: file creati, modificati o eliminati fuori dall'app aggiornano l'albero senza riscansionare.
  - I file con più collegamenti fisici (hardlink, usati per esempio da Safari, uv, pnpm) sono contati una volta sola.
- **File più grandi**: tutti i file ≥ 50 MB trovati nella scansione, sempre allineati al disco.

### Libera spazio
- **Pulizia guidata**
  - Cestino, cache delle app, log, DerivedData / Archives / DeviceSupport di Xcode, Download (da rivedere a mano).
  - **Cache dei browser**: Chrome, Chromium, Brave, Edge, Arc, Vivaldi, Opera, Firefox, Zen, Safari. Solo cache rigenerabili: cookie, cronologia, password, estensioni e dati dei siti non vengono toccati. Il browser deve essere chiuso.
  - **Cache per sviluppatori**: uv, pip, Poetry, conda, npm/npx, pnpm, Yarn, Bun, Deno, Playwright, Cargo, Go, Gradle, Maven, pub, CocoaPods, SwiftPM, NuGet, Composer, Homebrew e tutte le cartelle in `~/.cache`.
- **Docker**: spazio usato da immagini, container, volumi e build cache; eliminazione delle immagini non usate e `docker … prune` mirati.
- **Modelli LLM**: Ollama (spazio reale con i layer condivisi, blob orfani), Hugging Face, LM Studio, GPT4All, Jan, Docker Model Runner, cache di whisper/llama.cpp/torch/MLX e file `.gguf` / `.safetensors` sparsi.
- **Simulatori Xcode**: runtime installati (`simctl runtime delete`), dispositivi simulati (inizializza / elimina), simulatori non più disponibili.
- **Time Machine e backup**: snapshot APFS locali (eliminazione o `thinlocalsnapshots`), destinazioni e immagini di backup, backup di iPhone/iPad, spazio che macOS può liberare da solo.

Ogni eliminazione chiede conferma. Dove possibile si usa **Sposta nel Cestino** (reversibile); i comandi definitivi (`docker rmi`, `ollama rm`, `brew cleanup`, snapshot…) lo dichiarano nella conferma. Le operazioni che richiedono privilegi mostrano il dialogo standard di macOS per la password.

## Screenshot

| Pulizia guidata | Docker |
|---|---|
| ![Pulizia guidata](docs/screenshots/pulizia.png) | ![Docker](docs/screenshots/docker.png) |
| **Modelli LLM** | **Simulatori Xcode** |
| ![Modelli LLM](docs/screenshots/llm.png) | ![Simulatori Xcode](docs/screenshots/simulatori.png) |
| **File più grandi** | **Time Machine e backup** |
| ![File più grandi](docs/screenshots/file-grandi.png) | ![Time Machine](docs/screenshots/time-machine.png) |

## Build
```sh
swift build && swift run          # sviluppo
swift test                        # test
./build-app.sh                    # crea build/MacSciriat.app
```
Requisiti: macOS 14+, Xcode / Swift 5.9+.

Opzioni di avvio (utili per demo e screenshot):
```sh
open build/MacSciriat.app --args -section docker -windowSize 1400x960
open build/MacSciriat.app --args -scanPath ~/Progetti
```
Sezioni: `browser`, `largeFiles`, `cleanup`, `docker`, `llm`, `simulators`, `timeMachine`.

## Permessi
Per misurare tutte le cartelle concedi **Accesso completo al disco** a MacSciriat
(Impostazioni di Sistema → Privacy e sicurezza). Le cartelle illeggibili sono segnate con un lucchetto.
