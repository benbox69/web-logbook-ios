<div align="center">

<img src="docs/images/app-icon.png" alt="App icon" width="110">

# Logbook for web-logbook

**Your self-hosted pilot logbook, on iPhone, iPad and Mac.**<br>
A native app for [web-logbook](https://github.com/vsimakhin/web-logbook). Free, in English and French.

<a href="https://apps.apple.com/app/id6830904745"><img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-app-store/black/en-us" alt="Download on the App Store" height="60"></a>

iOS 18, iPadOS 18 or macOS 15 and later · needs your own web-logbook server

![Flights, map, flight detail, statistics, dark mode and licensing screens](docs/images/app-screens.png)

<img src="docs/images/mac-app.png" alt="The Mac app: flight list and flight detail side by side" width="800">

</div>

> Unofficial project, not affiliated with web-logbook. Please report app issues here, not to the web-logbook project.
> The app is a convenience tool: always check your licences and currency against official sources.

## Features

| Screen | What you can do |
|---|---|
| **Flights** | Search and browse by month. See crew, custom fields, attachments and the route map. Create, edit, duplicate or delete a flight, prefill the return flight, log simulator sessions. Night time is computed by the server. |
| **Map** | Routes and airports for a chosen period, on Apple Maps. |
| **Statistics** | Any month, year or date range, compared with the previous one. Hours, flights, landings and distance; tap the chart to open a month. Rankings by aircraft, type, airport, pilot in command or tag, and combined filters. |
| **Licensing** | Licences with their document, and currency rules: create, edit, delete. Local reminders before they expire. |
| **Aircraft** | Hours and flights per aircraft, types and categories (editable). |
| **Profile** | Light or dark appearance, Face ID / Touch ID lock, reminders, server version. |

**On the Mac**: a native app with a sidebar, the flight list next to the flight detail, and shortcuts: ⌘N new flight, ⌘F search, ⌘R refresh.

**Offline**: the last loaded flights, licences, currency rules and aircraft stay readable without a network. Editing needs the server.

**Privacy**: your data goes to your server only. No analytics, no tracking; maps come from Apple Maps. See [PRIVACY.md](PRIVACY.md).

## Roadmap

What the web interface does and the app does not do yet. No dates, and the order may change.
Ideas are welcome in the [issues](https://github.com/benbox69/web-logbook-ios/issues).

**Next**

- Crew: add, edit and remove the people on a flight (read-only today)
- Custom fields: fill them in from the flight form (read-only today)
- Attachments: add a photo or a PDF to a flight, or delete it
- GPS tracks: import a track and show it on the map
- Signatures: show a flight's signature, have an instructor sign on screen
- Time and date formats: follow the server settings, including FAA decimal time

**Later**

- Export: PDF (A4 and A5) and CSV
- People: list, details and flights made together
- Airports: search the database, manage custom airports
- Previous experience included in the totals
- Statistics: totals for custom fields

**Mac app**

- A sortable flight table, menus and more keyboard shortcuts
- Edit several flights at once in the table
- CSV import with column mapping

**Low priority** (use the web interface)

- Create custom fields, choose the column layout, set up the PDF pages
- Back up and restore the database, update the airport database, account settings and user profiles

## Requirements

A web-logbook server, **version 4.x or 5.x**, reachable over HTTPS. Plain HTTP is only accepted on a local network.
If the app does not know your server version yet, it stays read-only to protect your data.

## Install

**App Store** (free, iPhone, iPad and Mac): https://apps.apple.com/app/id6830904745

**TestFlight beta**: https://testflight.apple.com/join/5wKb9HZZ

**From source** (SwiftUI, no third-party dependency, Xcode 26 or later):

```sh
git clone https://github.com/benbox69/web-logbook-ios.git
cd web-logbook-ios
open WebLogbook-UI.xcodeproj
```

Run on a simulator, or on your device or Mac after copying `Config/Signing.local.example.xcconfig` to `Config/Signing.local.xcconfig`
with your Apple team ID, and changing the bundle identifier.

On the first screen, enter the address of your web-logbook server and your account.

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE.md): you may use, modify and share the code for any **non-commercial** purpose.
Commercial use is not allowed without the author's permission. The source is public, but this is not an OSI-approved
"open source" licence. Ported code keeps its original licence: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
