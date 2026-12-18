# STranslator: Steam per Windows su Mac

App macOS nativa (SwiftUI, Apple Silicon) che prepara un ambiente Wine separato, ci installa Steam per Windows e lo avvia.
Steam e i giochi restano programmi Windows: vengono **tradotti** da Wine, Rosetta 2 e D3DMetal, non diventano nativi.

## Stato delle verifiche (17 dicembre 2026, MacBook Air M4, macOS 27.2.1)

| Cosa | Stato |
|---|---|
| Compilazione e apertura dell'app | Verificato |
| Flusso di installazione con componenti finti, checksum, isolamento cartelle, profili | Verificato con `scripts/test.sh` |
| Installazione reale: download, checksum, ambiente Windows, Steam | Verificato dall'app |
| Annullamento durante l'installazione | Verificato, nessun processo rimasto |
| Avvio di Steam, aggiornamento automatico, connessione ai server | Verificato (client 1797451042) |
| Finestra di accesso | Verificato: si apre e si vede correttamente |
| Accesso a Steam e download dei giochi | Verificato |
| Avvio dei giochi | **Da provare** (primo test: KinitoPET) |

## Uso

1. Apri **STranslator** dalla cartella Applicazioni (o da Spotlight) e premi **Installa Steam per Windows** (circa 263 MB, più 257 MB di aggiornamento di Steam al primo avvio; 3,6 GB su disco senza giochi).
2. Attendi la fine: Steam viene installato senza richiedere clic.
3. Chiudi Steam per Mac, premi **Apri Steam** ed esegui l'accesso nella finestra di Steam.
4. Al primo avvio Steam si aggiorna e può sembrare bloccato: nella prova ha richiesto circa 12 minuti.
5. Consigliato in Steam: disattiva l'accelerazione GPU delle pagine web (Impostazioni > Interfaccia) e l'overlay se un gioco va in crash.

I giochi installati compaiono nell'app, ciascuno con impostazioni grafiche proprie. Si avviano dall'app solo a Steam chiuso; altrimenti usa la libreria di Steam.

Da terminale: `scripts/launch.sh` apre Steam, `scripts/launch.sh <AppID>` avvia un gioco.

## Impostazioni grafiche

| Opzione | Quando |
|---|---|
| D3DMetal | Predefinita; l'unica per DirectX 12 |
| DXMT | Alternativa per DirectX 10 e 11; è quella usata nella segnalazione su macOS 27.2.1 |
| DXVK | Ultimo tentativo per DirectX 10 e 11 |
| MetalFX | Sperimentale. Alcuni giochi non mostrano comunque DLSS (Sikarugir issue 314) |

Su M4 senza ventola parti da 1280x832 o 1440x900, dettagli medi, limite a 60 FPS, poi aumenta.

## Cosa viene installato e dove

| Elemento | Posizione |
|---|---|
| App | `/Applications/STranslator.app` (copia di `dist/STranslator.app`) |
| Ambiente Windows, Steam, giochi | `~/Applications/STranslator/SteamWindows.app` |
| Download, log, impostazioni | `~/Applications/STranslator/` (`Downloads`, `Logs`, `settings.json`) |

Nessun `sudo`, nessuna modifica alle impostazioni di sistema.

| Componente | Fonte | Controllo |
|---|---|---|
| Template Sikarugir 1.0.30 | GitHub Sikarugir-App | SHA-256 fisso |
| Motore Wine Sikarugir 10.0_8 | GitHub Sikarugir-App | SHA-256 fisso |
| SteamSetup.exe | CDN di Valve | HTTPS e formato del file |

Il motore non è autenticato da Apple: usarlo significa fidarsi del progetto Sikarugir. Non scaricare nulla da `sikarugir.com`, che il progetto indica come sito estraneo.

## Aggiornare, salvare, rimuovere

- **Steam e giochi**: si aggiornano da soli dentro Steam.
- **Motore**: versioni e checksum sono in `Sources/Core.swift`. Non passare a 11.0_1 senza provare: è segnalato il login tutto nero. La modifica vale per le nuove installazioni.
- **Backup** (a Steam chiuso): `ditto ~/Applications/STranslator ~/Desktop/STranslator-backup`
- **Rimozione**: menu Altro > Disinstalla tutto, oppure `scripts/uninstall.sh`. Finisce nel Cestino, recuperabile finché non lo svuoti. L'app in Applicazioni va spostata nel Cestino a mano.
- **Ricompilare l'app**: `scripts/build.sh`; con `scripts/build.sh --install` aggiorna anche la copia in Applicazioni

## Problemi noti

| Problema | Soluzione |
|---|---|
| Login di Steam tutto nero con motore 11.0_1 (issue 303) | Usato 10.0_8, che però il progetto non supporta più |
| La creazione dell'ambiente si blocca se un altro Wine è attivo (issue 322) | L'app lo rileva e si ferma prima |
| Il launcher non inoltra `/S` a `WSS-installer` | L'installazione silenziosa di Steam passa da `Program Flags` |
| Le cartelle Windows puntano a Documenti, Scrivania ecc. reali (issue 321) | L'app le sostituisce con cartelle interne |
| "No connection" dopo l'accesso | Chiudi Steam per Mac, poi riapri Steam per Windows |
| Errore 0x3008 | Problema del motore: controlla `Log di Steam` > `transport_client.txt` |

Il disco `Z:` dà ancora ai programmi Windows accesso al resto del Mac, nei limiti dei permessi di macOS: installa solo software fidato.

## Note per gioco

| Gioco | Stato atteso | Note |
|---|---|---|
| KinitoPET (2075070) | Funziona con problemi (ProtonDB Bronze, 25 rapporti Linux; nessun rapporto Mac) | Unity, nessun anti-cheat. Noti sotto Wine: sfondo nero al posto del wallpaper, app finte (fotocamera, Paint) che non si aprono, volume non modificato dal gioco, crash premendo "Print" dopo il minigioco di Sam, possibili blocchi di un messaggio. Se il gioco chiede la fotocamera, macOS lo chiede a SteamWindows: puoi rifiutare. |
| Drunken Goddess Reflux (4150720) | Funziona con problemi gravi su Mac (ProtonDB Platinum su Linux, 188 rapporti) | Unreal Engine 5, nessun anti-cheat, circa 2 GB. Su Mac i video non si vedono, e Femme è un video: con un motore Sikarugir 10.0_6 e DXMT risulta invisibile (highball-db issue 1817); con DXVK immagine verde e crash. D3DMetal non ancora provato. Il nostro winegstreamer.dll (SHA-256 49a9b6b3…) non ha il blocco NV12 di CrossOver: la causa probabile è l'uscita video come texture D3D (MF_SA_D3D11_AWARE). Correzione nota per CrossOver: MacGameFix "Unreal Engine videos"; per WineCX 11.17: Bridgeplay issue 6288. Segnalato anche un caso di tastiera che non risponde su M4. |

## Limiti

- I giochi con anti-cheat a livello kernel non funzionano. Evita anche i competitivi con VAC: è segnalata una sospensione in Counter-Strike 2 (issue 301).
- macOS 28 ridurrà Rosetta 2: questo motore potrebbe smettere di funzionare.
- La compatibilità va verificata gioco per gioco.

Le issue citate sono su https://github.com/Sikarugir-App/Sikarugir/issues
