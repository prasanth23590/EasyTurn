# EasyTurn

A free iPhone app that shows turn-by-turn directions on the 5-inch dash of a Gen-3 KTM 390, over Bluetooth, with the phone in your pocket.

> **Unofficial.** Not affiliated with, endorsed by or supported by KTM AG, Pierer Mobility, Bajaj Auto, Apple or Google. Tested on one motorcycle. Use at your own
> risk, and never handle the phone while riding.

<img src="docs/screens/home.jpg" width="200" alt="Home"> <img src="docs/screens/route.jpg" width="200" alt="Route"> <img src="docs/screens/ride.jpg" width="200" alt="Riding"> <img src="docs/screens/trip.jpg" width="200" alt="Trip">

*iPhone simulator, practice dash, sample data.*

## What it does

- **Directions on the dash:** arrow, distance, road, arrival time. Finds a new way when you miss a turn.
- **Places from anywhere:** search, share from Google Maps or Waze, or tap a spot on the map. Routes come from Apple Maps.
- **Connects by itself** when you switch the ignition on.
- **Handlebar buttons** for nearest fuel, a favourite place, marking a spot and more.
- **Rides** with maps, speeds and statistics by week, month and year, and a **Garage** for fuel, service, parking spot and specifications.
- **Light and dark mode**, and a picture of your bike: 19 KTM and Husqvarna models, our own 3D drawings.
- **Private:** no account, no tracking, no server.

## Install

1. Download `EasyTurn-unsigned.ipa` from the **[latest release](../../releases/latest)**.
2. Install it with [Sideloadly](https://sideloadly.io) from a Windows PC or a Mac, using your own Apple ID. Step by step: **[guide with pictures](docs/HOW-TO.md#install)**.

You need an iPhone with iOS 17 or later. With a free Apple ID, Apple lets the app run for 7 days; then install it again with the same Apple ID and the same Sideloadly settings, and your rides and settings stay.

No bike nearby? Tap **Try Without a Bike** to see on the phone what the dash would show.

**[Full guide with pictures](docs/HOW-TO.md)**

## What has been tried

On a 2026 390 Adventure X, with versions up to 0.7.0. The new look of 0.8.0 has run in the iPhone simulator so far; the part that talks to the dash is unchanged.

| Works | Not tried yet |
|---|---|
| Pairing, reconnecting by itself, all 56 icons | Any other motorcycle |
| Rides with the phone locked, missed turns included | Directions ending by themselves after the bike is switched off |
| Handlebar shortcuts during a ride | Sharing from Waze |
| "No GPS signal" on the dash when going underground | |
| Recording rides, parking spot, sharing from Google Maps, tapping a place Apple does not list | |

Older dashes with KTM MY RIDE (Bluetooth Classic), such as the 2020 390 Adventure, probably do not work.

**Not possible:** a map or picture on the dash, and live engine data. The dash takes only its own icons and short text, and does not share engine data over Bluetooth.

## Something does not work?

Open an issue with your bike's model and year, the iPhone and what the dash showed. **Do not post the app's log:** it contains your pairing data and the roads you rode.

## Build it yourself

`brew install xcodegen && xcodegen`, then open the project in Xcode 26 and set your own team and bundle identifiers. `swift test` runs the portable tests on macOS or
Linux. The workflow in `.github/workflows` makes the unsigned `.ipa`, and a release for every new version in `project.yml`.

## Credits and licence

The dash protocol is a port of [Navigator Gen3 / OpenDash](https://github.com/Pavanayi1/KTM-Nav-GEN3) by Arun Jose and the OpenDash contributors (MIT); see
[PROTOCOL.md](PROTOCOL.md), [CREDITS.md](CREDITS.md) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md). EasyTurn is MIT licensed.
