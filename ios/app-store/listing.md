# iPhone App Store listing

| Field | English (U.S.) |
| --- | --- |
| Proposed name | Laser Meter |
| Subtitle | Type laser measurements |
| Category | Utilities |
| Keywords | distance,measure,bluetooth,keyboard,laser,metres,millimetres,worksheet |
| Bundle ID | `com.flybgd.LaserMeter` |

## Description

Enter laser measurements into a note, form, or spreadsheet on your iPhone. Connect a compatible Bluetooth LE meter, select the Laser Meter keyboard in a text field, and take a reading.

Turn on Auto-insert to enter each new reading while the keyboard is visible. Turn it off to preview the latest value and insert it when you choose. Use whole millimetres or metres to three decimal places, and choose whether to add a Return after each measurement.

Includes profiles for the TLM165s, Leica DISTO, and Bosch GLM 50 C. Duplicate a profile to match another compatible meter. Automatic measurement entry requires a compatible meter and a text field that accepts third-party keyboards. The keyboard works without Full Access.

Created and maintained by Bruce Goldsmith Design.

## Review notes

A compatible Bluetooth LE laser distance meter is required for live readings. We used a Bosch GLM 50 C. Open Laser Meter, tap Find Meter, allow Bluetooth, and select the meter. Wait for Connected. Enable Laser Meter in Settings → General → Keyboard → Keyboards → Add New Keyboard. Open Notes, tap a text field, and choose Laser Meter with the globe key. With Auto-insert on, take two readings. The keyboard inserts each value. The app uses Bluetooth central background mode to receive measurements while Notes is open. Manual number keys and Device Profiles can be explored without a meter. There is no account or sign-in.

Attach a video filmed with a separate camera showing the physical phone and meter connecting and a measurement appearing in Notes. Supply the publisher’s review contact in App Store Connect.

## Privacy and support

Proposed App Privacy response for this build: Data Not Collected. The app and extension process readings on the phone and share a bounded local reading history through their App Group. The keyboard stores its Auto-insert preference locally. When a user inserts a reading, the destination app receives the entered value and handles it under its own policies.

Publish the text in [privacy.md](privacy.md) at a stable HTTPS address approved by the publisher. Use that address in App Store Connect and make it accessible from the app. A proposed support contact is the [BGD contact page](https://www.flybgd.com/en/paragliders/contact-90-0-0.html). Confirm the publisher, pricing, availability, age rating, and final privacy answers before submission.

## Screenshots

Upload original portrait PNGs from `screenshots/en-US/`. Lead with the keyboard entering real measurements in Notes, followed by the connected home screen and Device Profiles. Find Meter and Keyboard Setup are optional additional views.

## Local archive

From the repository root:

```sh
xcodebuild -project ios/LaserMeter.xcodeproj -scheme LaserMeter -configuration Release \
  -destination 'generic/platform=iOS' -archivePath ios/build/store-review/LaserMeter.xcarchive archive
```

Open the archive in Xcode Organizer, select the intended publisher team, validate for App Store Connect, then upload when the publisher approves.
