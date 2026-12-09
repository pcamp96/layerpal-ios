# App Store listing

Everything App Store Connect asks for, for LayerPal 1.0.0. Keep the privacy answers in step with `Shared/PrivacyInfo.xcprivacy` and https://layerpal.campanale.me/privacy.

## App information

- **Name:** LayerPal
- **Subtitle (30):** Your Bambuddy farm, anywhere
- **Category:** Utilities (secondary: Productivity)
- **Age rating:** 4+ (no objectionable content; the app shows only the user's own server data)
- **Privacy policy URL:** https://layerpal.campanale.me/privacy
- **Support URL:** https://layerpal.campanale.me/support
- **Marketing URL:** https://layerpal.campanale.me
- **Copyright:** 2026 Patrick Campanale
- **Price:** Free
- **Content rights:** No third-party content (everything shown comes from the user's own server)

## Promotional text (170)

Every print in your farm on the Lock Screen. LayerPal connects to your own Bambuddy server for live status, alerts and printer controls.

## Description

LayerPal is an iPhone and iPad app for Bambuddy, the self-hosted print farm manager for Bambu Lab printers. It connects to your own Bambuddy server, at home or through your own domain or VPN, and puts the whole farm in your pocket or on your desk.

On iPad, a sidebar puts every section one tap away, the farm becomes a multi-column grid, and each printer shows its live camera, job and controls beside its AMS and tools.

FARM AT A GLANCE
- Live status, progress, layers, time left and errors for every printer
- One Live Activity on the Lock Screen and Dynamic Island for all active prints
- Push notifications for finished, failed and paused prints and printer errors
- Camera feeds and a camera wall

CONTROL
- Pause, resume and stop prints
- Lights, speed, temperatures, filament load and unload, clear the plate
- Print queue with filament mapping

MANAGE
- Archives, library and projects
- Spool inventory, built in or with Spoolman, with QR label scanning to assign spools to AMS slots
- Maintenance, statistics, and user and server admin

LayerPal needs a Bambuddy server you run yourself. Printers in Bambu cloud mode are watch-only; Bambu only allows control of printers in LAN-only mode with Developer Mode on.

No accounts, ads, analytics or tracking. LayerPal is open source under the MIT license.

LayerPal is an independent project and isn't affiliated with Bambuddy or Bambu Lab.

## Keywords (100)

3d printing,print farm,bambu,3d printer,spoolman,filament,ams,live activity,monitor,self-hosted

(95 characters. No other apps' names: Apple rejects those under 2.3.7. "Bambuddy" is left out on purpose: it's in the subtitle, and Apple indexes that.)

## What's new (1.0.0)

First App Store release.

## App Review

**Sign-in required:** yes. Enter the demo account in the Sign-In Information fields (username and password), not here.

**Notes:**

> LayerPal is a client for Bambuddy, an open source print farm server people run on their own hardware (https://github.com/maziggy/bambuddy). It has no backend accounts of its own.
>
> To test:
> 1. Open LayerPal and enter the server address https://bambuddy.campanale.me
> 2. Sign in with the demo username and password provided in the sign-in fields.
> 3. The Farm tab shows the developer's real printers, live. The demo account is a read-only Viewer, so the server refuses printer controls, queue changes and admin actions; viewing works everywhere.
>
> Push notifications: a Bambuddy server sends events to the app through our relay (https://github.com/pcamp96/layerpal-relay). Installing that webhook needs a Bambuddy account with notification permissions, so with the read-only demo account the Settings screen reports the webhook as not installed. Notifications, the Lock Screen Live Activity and printer controls work with a full Bambuddy account.
>
> The camera is used only to scan spool label QR codes (Inventory). Local network access is used to reach Bambuddy servers and cameras on the user's LAN.

**Contact:** Patrick Campanale (phone and email from the App Store Connect account)

## App Privacy answers

- **Tracking:** No.
- **Data collected:** Other Data, Not linked to you, used for App Functionality.
  - What it is: the push relay stores push and Live Activity tokens, the Bambuddy address, a read-only Bambuddy API key (encrypted) and the status of active prints.
- Everything else (contact info, identifiers, usage data, diagnostics, location, etc.): Not collected.

## Screenshots

Required: 6.9" iPhone (1320 x 2868) and 13" iPad (2064 x 2752), 3 to 10 each. The iPad set can come from the iPad Pro 13-inch simulator on the Mac (debug launch arguments `-serverURL`, `-apiKey`, `-startTab <screen>`, `-openPrinter <name>`, `-sidebar hidden`). Suggested iPhone set, taken against the real farm in the simulator or on the iPhone 17 Pro:

1. Farm overview with two or three printers mid-print
2. Lock Screen with the LayerPal Live Activity
3. Printer detail with controls and AMS slots
4. Camera wall
5. Inventory with a spool assigned by QR
6. Queue with filament mapping

Suggested iPad set: farm grid with the sidebar, printer detail (two columns, live camera), camera wall, inventory, stats.

## Release checklist

- [ ] Deploy layerpal-site so /privacy and /support are live (the app links to them)
- [ ] Create the read-only demo user (Viewers group) on bambuddy.campanale.me and sign in with it on a phone once
- [ ] `xcodegen`, archive Release 1.0.0 (9), upload (see the Mac build notes)
- [ ] Confirm the upload has no ITMS-91053 privacy-manifest warnings
- [ ] Fill in this listing, privacy answers and screenshots in App Store Connect
- [ ] Submit for review with manual release
- [ ] After approval: swap the site's TestFlight card for the App Store link, then open the Bambuddy wiki PR
