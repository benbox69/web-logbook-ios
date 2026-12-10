# Logbook for web-logbook

A native iPhone and iPad client for [web-logbook](https://github.com/vsimakhin/web-logbook), the self-hosted pilot logbook.
Written in SwiftUI, no third-party dependency, iOS 18 or later, English and French.

> Unofficial project, not affiliated with web-logbook. Please report app issues here, not to the web-logbook project.
> The app is a convenience tool: always check your licences and currency against official sources.

![Flights, map, flight detail, statistics, licensing and flight form screens](docs/images/app-screens.png)

## Features

| Screen | What you can do |
|---|---|
| **Flights** | Search and browse by month. See crew, custom fields, attachments and the route map. Create, edit, duplicate or delete a flight, prefill the return flight, log simulator sessions. Night time is computed by the server. |
| **Map** | Routes and airports for a chosen period, on Apple Maps. |
| **Statistics** | Hours by day, month or year, day / night / IFR / PIC split, landings, aircraft and airports. Filters can be combined: aircraft, type, category, airport, tag, pilot in command, dates. |
| **Licensing** | Licences with their document, and currency rules: create, edit, delete. Local reminders before they expire. |
| **Aircraft** | Hours and flights per aircraft, types and categories (editable). |
| **Profile** | Light or dark appearance, Face ID / Touch ID lock, reminders, server version. |

**Offline**: the last loaded flights, licences, currency rules and aircraft stay readable without a network. Editing needs the server.

**Not available in the app** (use the web interface): import and export, GPS tracks, signatures, adding attachments to flights,
editing crew and custom fields.

**Privacy**: your data goes to your server only. No analytics, no tracking; maps come from Apple Maps. See [PRIVACY.md](PRIVACY.md).

## Requirements

A web-logbook server, **version 4.x or 5.x**, reachable over HTTPS. Plain HTTP is only accepted on a local network.
If the app does not know your server version yet, it stays read-only to protect your data.

## Install

**TestFlight beta**: https://testflight.apple.com/join/5wKb9HZZ

**From source** (Xcode 26 or later):

```sh
git clone https://github.com/benbox69/web-logbook-ios.git
cd web-logbook-ios
open WebLogbook-UI.xcodeproj
```

Run on a simulator, or on your device after copying `Config/Signing.local.example.xcconfig` to `Config/Signing.local.xcconfig`
with your Apple team ID, and changing the bundle identifier.

On the first screen, enter the address of your web-logbook server and your account.

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md): you may use, modify and share the code for any **non-commercial** purpose.
Commercial use is not allowed without the author's permission. The source is public, but this is not an OSI-approved
"open source" licence. Ported code keeps its original licence: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
