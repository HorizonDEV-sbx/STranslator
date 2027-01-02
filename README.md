# STranslator

App macOS nativa (SwiftUI, Apple Silicon) che prepara un ambiente Wine separato, ci installa **Steam per Windows** e avvia i giochi Windows che possiedi, con D3DMetal, DXMT o DXVK.

Steam e i giochi restano programmi Windows: vengono tradotti da Wine, Rosetta 2 e D3DMetal, non diventano nativi.

- Scarica il motore [Sikarugir](https://github.com/Sikarugir-App/Sikarugir) e controlla i checksum SHA-256
- Installa Steam in modalità silenziosa, senza clic
- Tiene le cartelle personali del Mac fuori dall'ambiente Windows
- Impostazioni grafiche per ogni gioco (traduzione DirectX, Metal HUD, MetalFX)
- Collegamenti ai giochi nella cartella Applicazioni, con nome e icona modificabili
- Aggiornamento automatico o manuale dalle release di GitHub
- Interfaccia in 9 lingue: italiano, inglese, spagnolo, francese, tedesco, portoghese (Brasile), russo, giapponese, cinese semplificato
- Rimozione completa nel Cestino

## Requisiti

Mac Apple Silicon, macOS 14.6 o successivo, Rosetta 2. Xcode o Command Line Tools solo per compilare.

## Scaricare

Scarica lo zip dalla [pagina delle release](https://github.com/HorizonDEV-sbx/STranslator/releases/latest), aprilo e sposta STranslator in Applicazioni. L'app non è autenticata da Apple: se macOS la blocca al primo avvio, vai in Impostazioni di Sistema > Privacy e sicurezza e scegli **Apri comunque**.

## Compilare e installare

```bash
scripts/build.sh --install
```

Test: `scripts/test.sh`. Avvio da terminale: `scripts/launch.sh [AppID]`.

Documentazione completa, stato delle verifiche, problemi noti e note per gioco: [README-steam-mac.md](README-steam-mac.md).

## Avvertenze

- Usa solo giochi che possiedi su Steam. Non aggira DRM né anti-cheat: l'online dei giochi con Easy Anti-Cheat, BattlEye e simili non funziona su Mac.
- Non è supportato da Valve, dal progetto Wine né da Sikarugir. Aggiornamenti di Steam, dei giochi o di macOS possono romperlo.
- Il motore Sikarugir non è autenticato da Apple: usarlo significa fidarsi di quel progetto. Questo repository non lo ridistribuisce, lo scarica dalle release ufficiali.

## Licenza

[Made by Horizon (MBHD)](LICENSE) per il codice di questo repository. Non copre Sikarugir, Wine, Steam né i giochi, che hanno le proprie condizioni.
