# App Store listing

Everything App Store Connect asks for, for LayerPal 1.0.0. Keep the privacy answers in step with `Shared/PrivacyInfo.xcprivacy` and https://layerpal.campanale.me/privacy.

## App information

- **Name:** LayerPal
- **Subtitle (30):** Your 3D print farm, anywhere
- **Category:** Utilities (secondary: Productivity)
- **Age rating:** 4+ (no objectionable content; the app shows only the user's own server data)
- **Privacy policy URL:** https://layerpal.campanale.me/privacy
- **Support URL:** https://layerpal.campanale.me/support
- **Marketing URL:** https://layerpal.campanale.me/iphone
- **Copyright:** 2026 Patrick Campanale
- **Price:** Free
- **Content rights:** No third-party content (everything shown comes from the user's own server)

## Promotional text (170)

Every print in your farm on the Lock Screen. LayerPal connects to your own server for live status, alerts and printer controls. Free, with no ads or tracking.

## Description

LayerPal puts your 3D print farm on your iPhone and iPad. It connects to a print server you run yourself, at home or through your own domain or VPN. It works with a LayerPal server or a stock Bambuddy server.

FARM AT A GLANCE
- Live status, progress, layers, time left and errors for every printer
- One Live Activity on the Lock Screen and Dynamic Island for all your active prints
- Push notifications when a print finishes, fails, pauses or needs you
- Camera feeds and a camera wall

CONTROL
- Pause, resume and stop prints
- Lights, speed, temperatures, and filament load and unload
- Print queue with filament mapping
- Clear a plate by scanning its QR code or NFC tag, with a LayerPal server

MANAGE
- Archives, library and projects
- Spool inventory, built in or with Spoolman, with QR label scanning
- Maintenance, statistics, and user and server admin

MADE FOR IPAD TOO
A sidebar keeps every section one tap away, the farm becomes a grid, and each printer shows its camera, job and controls side by side.

WHAT YOU NEED
A LayerPal server, or Bambuddy 1.3.0 or newer. LayerPal servers support Bambu Lab, FlashForge and Klipper printers. Bambu Lab printers in cloud mode can be watched but not controlled, because Bambu Lab only allows control in LAN-only mode with Developer Mode on.

PRIVATE BY DESIGN
No account with us, no ads, no analytics and no tracking. Your login stays on your device. If you turn on notifications, a small relay we run stores only what it needs to deliver them.

LayerPal is free and open source. It's an independent project, not affiliated with Bambuddy, Bambu Lab, FlashForge or Klipper.

## Keywords (100)

bambu,filament,ams,spoolman,flashforge,monitor,camera,queue,nfc,selfhosted,live activity,remote

(95 characters. Apple can object to brand names in keywords. If it objects to "bambu" or "flashforge", remove them and resubmit.)

## What's new (1.0.0)

First App Store release.

## App Review

**Sign-in required:** yes. Enter the demo account in the Sign-In Information fields (username and password). Never write the password here or anywhere else in this repo.

**Notes** (replace `DEMO_SERVER_ADDRESS` with the demo server's public https address before pasting):

> LayerPal is a client for a print farm server that people run on their own hardware. It works with LayerPal servers (https://github.com/pcamp96/layerpal) and stock Bambuddy servers (https://github.com/maziggy/bambuddy). There are no accounts with us.
>
> For this review we run a separate LayerPal server with three simulated Klipper printers and sample data. No real printers are connected, so please control them freely. Camera pictures are rendered and marked "Simulated camera".
>
> To test:
> 1. Open LayerPal and enter the server address DEMO_SERVER_ADDRESS
> 2. Sign in with the username and password in the sign-in fields.
> 3. The Farm tab shows the three printers. Open one to pause, resume or stop its print, change temperatures, or turn its light on and off.
> 4. The Queue tab shows what prints next. More > Library has sample files to add to the queue.
> 5. After a print ends, the printer waits until its plate is marked clear. Tap Cleared on the Farm tab, or scan its plate tag, and the next queued print starts.
>
> The demo account can control the printers and the queue. It can't manage users, add printers or change server settings, so those screens show a permission message. The server resets itself regularly and restores the sample prints. If a reset signs you out, sign in again.
>
> Plate tags: a plate tag is a sticker on a printer that marks its plate as clear. It holds a link as a QR code, and the same link can be written to an NFC sticker. To try it without a printer, open the attached image with the three printers' QR codes on another screen. In LayerPal, tap the scan button at the top right of the Farm tab, point the camera at a code and confirm. The printer's print must have ended; otherwise the app says its plate isn't waiting to be cleared. "Tap an NFC sticker" on the same screen reads the same link from an NFC tag (NDEF, NTAG213 or larger). You can write one of the links to a blank tag to try it; the QR code does the same thing, so NFC isn't needed to review the feature. The app reads a tag only after that button is tapped.
>
> Camera: used only to scan plate tags and spool label QR codes. NFC: used only to read and write plate tags. Local network: used to reach servers and cameras on the user's own network.
>
> Push notifications: the server sends print events to the app through our relay (https://github.com/pcamp96/layerpal-relay). Turn them on in Settings.
>
> Age range: where a law requires it, the app asks Apple for the person's age range (Declared Age Range). Nothing in the app changes with the answer, and the app doesn't store or send it.

**Attachment:** one image with the plate tag QR codes of the demo printers. An administrator of the demo server makes it, because the review account can't open the Plate tag screen. Make it after the demo server has its public address, since the codes contain that address.

**Contact:** Patrick Campanale (phone and email from the App Store Connect account)

## App Privacy answers

- **Tracking:** No.
- **Data collected:** Other Data, Not linked to you, used for App Functionality.
  - What it is: the push relay stores push and Live Activity tokens, the Bambuddy address, a read-only Bambuddy API key (encrypted) and the status of active prints.
- Everything else (contact info, identifiers, usage data, diagnostics, location, etc.): Not collected.

## Screenshots

Required: 6.9" iPhone (1320 x 2868) and 13" iPad (2064 x 2752), 3 to 10 each. Take every one from the demo server in the simulator, never from a real farm (debug launch arguments `-startTab <screen>`, `-openPrinter <name>`, `-openScreen camwall|inventory|stats`, `-sidebar hidden`).

| # | iPhone screen | Caption |
|---|---|---|
| 1 | Lock Screen with the Live Activity | Your whole farm on the Lock Screen |
| 2 | Farm overview, prints running | See every printer at once |
| 3 | Printer detail | Pause, stop and adjust from anywhere |
| 4 | Camera wall | Watch every print |
| 5 | Queue | Line up what prints next |
| 6 | Spool inventory | Know what's loaded and what's left |

iPad: farm grid with the sidebar, printer detail, camera wall, inventory, stats.

## Release checklist

- [ ] Deploy layerpal-site so /privacy and /support are live (the app links to them)
- [ ] Put the demo server online at its own https address, and sign in with the review account on a phone once
- [ ] Put that address in the review notes and attach the plate tag QR image
- [ ] Turn on Declared Age Range for the App ID, if signing asks for it
- [ ] `xcodegen`, archive Release 1.0.0 (10), upload (see the Mac build notes)
- [ ] Confirm the upload has no ITMS-91053 privacy-manifest warnings
- [ ] Fill in this listing, privacy answers and screenshots in App Store Connect
- [ ] Submit for review with manual release
- [ ] After approval: swap the site's TestFlight card for the App Store link, then open the Bambuddy wiki PR
