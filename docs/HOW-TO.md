# How to use EasyTurn

Pictures are from the iPhone simulator with sample data. Some show the practice dash (**Try Without a Bike**), a copy on the phone of what the real dash shows. **Never handle the phone while riding.** Set everything up before you go.

**Contents:** [Install](#install) · [Pair](#1-pair-your-bike) · [Go somewhere](#2-go-somewhere) · [Share from Google Maps](#3-share-a-place-from-google-maps-or-waze) ·
[While riding](#4-while-riding) · [Handlebar buttons](#5-use-the-handlebar-buttons) · [Rides](#6-rides) · [Garage](#7-garage) · [Privacy and logs](#8-privacy-and-logs) ·
[Fix a problem](#fix-a-problem)

## Install

From a Windows PC, no Mac needed:

1. Download `EasyTurn-unsigned.ipa` from the [latest release](../../../releases/latest).
2. Install **iTunes** and **iCloud** from Apple's website, not from the Microsoft Store, and **Sideloadly** from sideloadly.io.
3. Connect the iPhone with a cable, unlock it and tap **Trust This Computer**.
4. Drag the `.ipa` into Sideloadly, enter your Apple ID and click **Start**.
5. First time only, on the iPhone: Settings > Privacy & Security > **Developer Mode** > on. Then Settings > General > **VPN & Device Management** > your Apple ID > **Trust**.

With a free Apple ID the app stops opening after **7 days**. Install it again the same way.

**Updating or installing again:** use the **same Apple ID** and leave Sideloadly's **Use automatic bundle ID** as it was the first time. Then the new version replaces the old one, and your
rides and settings stay. If either is different, iOS adds a second, empty app. In that case:

- Your rides are still in the old app. Don't delete it before you have shared the ones you want to keep (**Share as GPX** in a ride's menu).
- The bike talks to one app at a time, and the old app keeps reconnecting in the background. The new one finds the bike only after you tap **Settings > Forget This Bike** in the old app
  and delete it.
Building it yourself on a Mac: [README](../README.md#build-it-yourself).

## 1. Pair your bike

<img src="screens/terms.jpg" width="200" alt="Safety notice and terms"> <img src="screens/welcome.jpg" width="200" alt="Welcome screen"> <img src="screens/choose.jpg" width="200" alt="Choosing the bike"> <img src="screens/confirm.jpg" width="200" alt="Confirm on the dash"> <img src="screens/done.jpg" width="200" alt="Bike is ready">

1. Read the safety notice and tap **Agree and Continue**.
2. Close KTM's own KTMconnect app. The dash talks to one phone app at a time.
3. Switch the ignition on and tap **Set Up Your Dash**. Allow Bluetooth.
4. Tap your bike, the name shown on your dash.
5. When the dash asks to add the device, accept with the handlebar buttons. Then choose your model.

You do this once. After that the app connects by itself when you switch the ignition on, also with the phone locked in your pocket.

No bike nearby? **Try Without a Bike** shows on the phone what the dash would show.

## 2. Go somewhere

<img src="screens/home.jpg" width="200" alt="Home screen"> <img src="screens/planner.jpg" width="200" alt="Where to"> <img src="screens/route.jpg" width="200" alt="Route on the map"> <img src="screens/pin.jpg" width="200" alt="Choosing a place on the map">

1. Tap **Where to?** and type a place or an address. You can also paste coordinates.
2. Check on the map that it is the right place, and pick a route.
3. Tap **Start**, lock the phone and put it in your pocket.

**Not listed?** Apple Maps does not know every place. Tap **Choose on the Map**, zoom in and tap the spot. The globe button shows satellite pictures.
If there is no road to the exact spot, the app takes you as close as it can and says how far away the route ends.

Places you went to are listed under **Go Again** on the first screen for 30 days.

## 3. Share a place from Google Maps or Waze

1. In Google Maps or Waze, open the place and tap **Share**.
2. Choose **EasyTurn**. If it is not there, scroll to the end of the row of apps and tap **More**.
3. Check the place and tap **Start**.

Or copy the link and use the paste button under **Where to?**.

Only the place comes from Google. The route is Apple's. If Apple does not list the place, a map opens near its address: tap where it is.
If you share a place during a ride, the app asks whether to go there instead.

## 4. While riding

<img src="screens/ride.jpg" width="200" alt="Riding screen">

| The dash shows | It means |
|---|---|
| Arrow, distance, road | The next turn. Turns that follow at once are announced together: "Slight left, then right" |
| **Rerouting** | You left the route. A new one follows in a few seconds, if the phone has mobile data |
| **Turn around when safe** | The way there is behind you |
| **No GPS signal** | The phone does not know where it is, for example underground. Follow the signs until the arrow returns |
| Finish flag | You have arrived |

Directions end by themselves a while after you switch the bike off: about 2 minutes near the destination, 10 minutes elsewhere.

## 5. Use the handlebar buttons

<img src="screens/handlebar.jpg" width="200" alt="Handlebar shortcuts"> <img src="screens/bikecheck.jpg" width="200" alt="Handlebar check">

1. Before you ride: **Settings > Handlebar Shortcuts**. Choose what Up, Down, Set and Back do: nearest fuel, favourite place, mark this spot, show the trip on the dash,
   end directions.
2. On the bike, with no menu open on the dash, hold **Back** for about 3 seconds until the dash shows **RCM ACTIVE**.
3. Press a button briefly.
4. Hold **Back** again to leave. Until then the buttons work in the app and not on the dash.

The turn arrow stays on the dash while **RCM ACTIVE** is showing, so you can leave the mode on for the whole ride.

Starting directions from the handlebar works only while a trip is being recorded or a route is running. **Settings > Handlebar Check** shows which presses arrive.

## 6. Rides

<img src="screens/trips.jpg" width="200" alt="Statistics and rides"> <img src="screens/trip.jpg" width="200" alt="One ride">

- Turn on **Record Rides with Directions** (Settings > Privacy, or **Record My Rides** in the empty Rides tab), and every ride with directions is saved. Without directions, tap **Record a Ride** on the Go tab.
- **Week, Month, Year, All** show what you rode: distance, time, average speed and about what the fuel cost, once you log fill-ups. After enough kilometres you also see whether
  you brake more smoothly than usual. All of it is worked out on the iPhone.
- Tap a ride for the map, distance, times and speeds. The menu at the top right renames, exports or deletes it.
- Speeds and distances are measured by the iPhone, not by the bike.

## 7. Garage

<img src="screens/garage.jpg" width="200" alt="Garage">

- **Model:** choose your bike. The app asks after pairing, because the bike does not say which model it is, and shows a picture of it. You can also change it in Settings.
- **Odometer:** enter what the dash shows. Recorded rides are added to it.
- **Parking:** turn on **Remember Where I Parked**. After a ride, **Walk to the Bike** opens the way there. Where GPS is weak, such as underground, it keeps the last good
  position, usually the entrance.
- **Coming Up:** the bars show how much of each service interval is used. **Add Reminder** takes any interval. On a 390 Adventure X, **Choose from the Manual** offers the schedule from its 2025 manual. Check the intervals against your own
  booklet.
- **Fuel:** log fill-ups to the top. After two of them you see the average, the cost per kilometre and, on a 390 Adventure X, the range to reserve.
- **Specifications:** tyre pressures, oil, chain and more for the 390 Adventure X. For other models, add your own from your manual.

## 8. Privacy and logs

<img src="screens/settings.jpg" width="200" alt="Settings"> <img src="screens/privacy.jpg" width="200" alt="Privacy settings">

There is no account, no tracking and no server. Searches and your location go to Apple Maps. Everything else stays on the iPhone.
**Settings > Appearance** switches between light, dark and what the iPhone does.

**Settings > Privacy** has a switch for each kind of record and **Delete All Data**.

To look into a problem, turn on **Save Diagnostic Logs** there, repeat what went wrong, then share the log from **Settings > Log**. It contains the pairing exchange and the
roads you rode: send it only to someone you trust.

## Fix a problem

| Problem | Try |
|---|---|
| Bike not found | Ignition on, KTMconnect closed, no second copy of EasyTurn on the phone, Bluetooth off on other phones paired with the bike. iPhone Settings > EasyTurn > Bluetooth on |
| "Dash Isn't Responding" | Turn Bluetooth off and on, then the ignition off and on |
| The dash asks to add the device again | Accept once. If it keeps asking: **Settings > Forget This Bike**, remove the phone on the dash, pair again |
| No directions with the phone locked | iPhone Settings > EasyTurn > Location: **While Using** and **Precise Location** on. Start the ride with the app open |
| A place is not found | Search for something close by, or **Choose on the Map** |
| Handlebar buttons do nothing | The dash must show **RCM ACTIVE**. Close its menu first, then hold Back |
| The app no longer opens | The 7 days are over. Install it again with Sideloadly |
| Icons on the dash look wrong | **Settings > Icon Check** compares them one by one |
