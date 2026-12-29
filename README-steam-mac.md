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

I giochi installati compaiono nell'app, ciascuno con impostazioni grafiche proprie. Si avviano dall'app anche con Steam già aperto.

Dalla 0.4.0 Steam non ha un'icona nel Dock: ce l'hanno solo STranslator e il gioco. Se la finestra di Steam è nascosta, premi **Mostra Steam**. Per chiudere del tutto Steam usa **Steam > Esci** nella sua finestra.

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
| Ambiente Windows, Steam, giochi | `~/Applications/STranslator/.ambiente/Windows.app` (cartella nascosta: in Finder premi Cmd+Maiusc+punto) |
| Download, log, impostazioni | `~/Applications/STranslator/` (`Downloads`, `Logs`, `settings.json`) |

Nessun `sudo`, nessuna modifica alle impostazioni di sistema.

| Componente | Fonte | Controllo |
|---|---|---|
| Template Sikarugir 1.0.30 | GitHub Sikarugir-App | SHA-256 fisso |
| Motore Wine Sikarugir 10.0_8 | GitHub Sikarugir-App | SHA-256 fisso |
| SteamSetup.exe | CDN di Valve | HTTPS e formato del file |

Il motore non è autenticato da Apple: usarlo significa fidarsi del progetto Sikarugir. Non scaricare nulla da `sikarugir.com`, che il progetto indica come sito estraneo.

## Interfaccia e lingue

- **Libreria**: le copertine aprono la pagina del gioco, non lo avviano. Il gioco parte solo con **Gioca**. Copertine, sfondi e loghi sono quelli già salvati da Steam: STranslator non scarica immagini.
- **Impostazioni** (Cmd+virgola): lingua, grafica predefinita, correzioni, aggiornamenti, log, chiusura forzata e disinstallazione.
- **Lingua**: segue quella del Mac, oppure si sceglie in Impostazioni e cambia subito; i menu di macOS cambiano alla riapertura. Se la lingua del Mac non c'è, si usa l'inglese.
- **Aggiungere o correggere una lingua**: i testi sono in `Resources/<lingua>.lproj/Localizable.strings`; una lingua nuova va aggiunta anche in `Sources/Localization.swift` e `scripts/build.sh`. `scripts/check-strings.py` segnala testi mancanti. Le traduzioni non sono state riviste da madrelingua.

## Collegamenti ai giochi

Nella pagina di ogni gioco attiva **Mostra in Applicazioni**, oppure usa il pulsante **+** in alto nella Libreria per aggiungerli tutti. Compaiono anche in Spotlight, con la copertina che Steam ha già salvato.

- Un collegamento è una piccola app che esegue `STranslator --launch <AppID>`: funziona a Steam chiuso o già aperto. A Steam aperto resta attiva la grafica in uso.
- Se esiste già un'app con lo stesso nome non viene toccata: il collegamento diventa «Nome (Steam Windows)».
- **Nome e icona**: apri la pagina del gioco, scrivi il nome e premi **Rinomina**, oppure usa **Scegli immagine…** (PNG, JPEG, HEIC, WebP, ICO, ICNS). **Usa la copertina** rimette l'icona originale. Le immagini con sfondo trasparente restano intere, le altre vengono ritagliate in un quadrato.
- `SteamWindows` non esiste più come app: dalla 0.4.0 l'ambiente si chiama `Windows.app` e sta in una cartella nascosta. Contiene Steam, i giochi, i salvataggi e l'accesso, quindi non va eliminato. Chi arriva da una versione precedente lo trova spostato alla prima apertura con Steam chiuso, senza reinstallare nulla. Per tornare alla 0.3.0 rinominalo in `SteamWindows.app`.
- Disattivando l'interruttore il collegamento va nel Cestino e il gioco resta installato. «Disinstalla tutto» rimuove anche i collegamenti. Se disinstalli un gioco da Steam, togli il collegamento a mano.

## Aggiornare, salvare, rimuovere

- **STranslator**: dalla 0.2.0 si aggiorna dalla sezione **Aggiornamenti**.
  - *Automatico* (predefinito): controlla GitHub all'apertura e poi una volta al giorno, scarica e installa. Non riavvia mai l'app da solo: la versione nuova parte premendo **Riavvia** o alla riapertura.
  - *Manuale*: spegni l'interruttore e usa **Cerca aggiornamenti**. Da terminale: `/Applications/STranslator.app/Contents/MacOS/STranslator --update`.
  - Prima di sostituire l'app controlla provenienza, SHA-256 pubblicato da GitHub, identificativo, versione e integrità della firma. L'app non ha una firma Apple Developer, quindi la sicurezza dipende dall'account GitHub del progetto.
  - Ogni release deve avere il tag `vX.Y.Z` e un file `STranslator-X.Y.Z.zip`. La versione si imposta in `scripts/build.sh`.
- **Steam e giochi**: si aggiornano da soli dentro Steam.
- **Motore**: versioni e checksum sono in `Sources/Core.swift`. Non passare a 11.0_1 senza provare: è segnalato il login tutto nero. La modifica vale per le nuove installazioni.
- **Backup** (a Steam chiuso): `ditto ~/Applications/STranslator ~/Desktop/STranslator-backup`
- **Rimozione**: Impostazioni > Steam > Disinstalla tutto, oppure `scripts/uninstall.sh`. Finisce nel Cestino, recuperabile finché non lo svuoti. L'app in Applicazioni va spostata nel Cestino a mano.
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

## Correzioni

Le correzioni sono reversibili e controllano di agire solo sui file per cui sono state scritte.

| Correzione | Cosa risolve | Cosa cambia | Come annullarla |
| --- | --- | --- | --- |
| Video dei giochi Unreal Engine | Video neri o invisibili nei giochi che usano Electra/Media Foundation, come Femme in Drunken Goddess Reflux | 4 byte di `SharedSupport/wine/lib/wine/x86_64-windows/winegstreamer.dll`: il decodificatore H.264 dichiara `MF_SA_D3D_AWARE` e `MF_SA_D3D11_AWARE` = 0 e consegna i fotogrammi in memoria normale invece che come texture D3D11 NV12, che Metal non crea. Solo se il file ha SHA-256 `49a9b6b3…` (motore 10.0_8); il risultato deve avere `56db490c…`. | Interruttore in **Correzioni**, a Steam chiuso: rimette i 4 byte e il file torna identico all'originale. |
| DLSS → MetalFX | Con D3DMetal e MetalFX attivo, l'opzione DLSS non compare nei giochi (Sikarugir issue 314) | Aggiunge a `prefix/system.reg` la chiave `HKLM\System\ControlSet001\Services\nvlddmkm\NGXCore`, valore `NGXPath` = `C:\Windows\System32`. Si attiva da sola all'avvio quando il profilo usa D3DMetal con MetalFX. | A Steam chiuso, togli da `system.reg` la sezione `NGXCore` (3 righe in fondo al file). La chiave è innocua anche se resta. |
| Visual C++ reinstallato a ogni avvio | I giochi Unreal Engine leggono la versione di `msvcp140_2.dll`, che la copia di Wine non ha, e rilanciano ogni volta `vc_redist` | Aggiunge a `prefix/user.reg`, sezione `Software\Wine\DllOverrides`, `native,builtin` per otto librerie Visual C++: Wine usa quelle Microsoft già installate. | A Steam chiuso, togli da `user.reg` le righe con `"native,builtin"`. STranslator le rimette al prossimo avvio. |
| DirectX 9 reinstallato a ogni avvio | `DXSETUP` fallisce sotto Wine e Steam lo ripete | In `prefix/system.reg`, sezione `Valve\Steam\Apps\CommonRedist\DirectX\Jun2010`, imposta `dxsetup` = 1: Steam lo considera già eseguito. **Effetto non ancora provato avviando un gioco.** | A Steam chiuso, togli la riga `"dxsetup"`. |
| Icone doppie nel Dock | `Steam.exe` e `steamwebhelper.exe` avevano ciascuno la propria icona | Carica `SharedSupport/stranslator-dock.dylib` (sorgente `Native/dock.m`) nei processi Wine con `DYLD_INSERT_LIBRARIES`. Agisce solo sui programmi di Steam e sugli installatori, non sui giochi. | Avviare con la 0.3.0. |

## Anti-cheat

Easy Anti-Cheat, BattlEye, EA Javelin e simili non funzionano con Wine su Mac. STranslator li riconosce dai file del gioco e lo segnala nella sua pagina; non li modifica e non li aggira, perché porterebbe al ban.

**Gioca senza anti-cheat, solo offline** compare soltanto dove l'editore prevede un avvio senza anti-cheat. Non è ancora stato provato su un gioco vero.

| Gioco | Cosa fa l'interruttore | Resta escluso |
| --- | --- | --- |
| Grand Theft Auto V Legacy ed Enhanced | Aggiunge `-nobattleye` | GTA Online |
| ARK: Survival Ascended | Apre la scelta di avvio di Steam: scegli la voce senza BattlEye | Server ufficiali |
| Halo: The Master Chief Collection | Apre la scelta di avvio di Steam: scegli la voce senza anti-cheat | Multigiocatore ufficiale |

Problemi senza correzione:

- **Anti-cheat a livello kernel** (Easy Anti-Cheat, BattlEye, Ricochet, EA Javelin, ACE): aggirarli non è consentito e porta al ban dell'account.
- **Counter-Strike 2 e Deadlock:** rischio di blocco VAC segnalato con Sikarugir (issue 301); non c'è una correzione sicura.
- **KinitoPET:** sfondo nero, finte app della fotocamera e di Paint, volume: dipendono da funzioni di Windows che Wine non imita.

## Note per gioco

| Gioco | Stato atteso | Note |
|---|---|---|
| KinitoPET (2075070) | Funziona con problemi (ProtonDB Bronze, 25 rapporti Linux; nessun rapporto Mac) | Unity, nessun anti-cheat. Noti sotto Wine: sfondo nero al posto del wallpaper, app finte (fotocamera, Paint) che non si aprono, volume non modificato dal gioco, crash premendo "Print" dopo il minigioco di Sam, possibili blocchi di un messaggio. Se il gioco chiede la fotocamera, macOS lo chiede a nome di STranslator: puoi rifiutare. |
| Drunken Goddess Reflux (4150720) | Funziona con problemi su Mac; correzione disponibile, **non ancora provata nel gioco** (ProtonDB Platinum su Linux, 188 rapporti) | Unreal Engine 5, nessun anti-cheat, circa 2 GB. Senza correzione i video non si vedono, e Femme è un video (highball-db issue 1817). STranslator attiva da sola la correzione «Video dei giochi Unreal Engine» quando lo avvii con **Gioca**; se lo avvii dalla libreria di Steam, attivala prima a mano. Segnalato anche un caso di tastiera che non risponde su M4. |

## Limiti

- I giochi con anti-cheat a livello kernel non funzionano. Evita anche i competitivi con VAC: è segnalata una sospensione in Counter-Strike 2 (issue 301).
- macOS 28 ridurrà Rosetta 2: questo motore potrebbe smettere di funzionare.
- La compatibilità va verificata gioco per gioco.

Le issue citate sono su https://github.com/Sikarugir-App/Sikarugir/issues
