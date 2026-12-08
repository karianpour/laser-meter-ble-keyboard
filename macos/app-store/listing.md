# Mac App Store listing draft

| Field | English (U.S.) |
| --- | --- |
| Proposed name | Laser Meter Keyboard |
| Subtitle | Type distances from your meter |
| Category | Utilities |
| Keywords | bluetooth,measure,distance,laser,spreadsheet,millimetres,keyboard |
| Bundle ID | `org.lasermeter.keyboard` |

## Description

Enter measurements from a Bluetooth LE laser meter into a document or spreadsheet on your Mac. Open Laser Meter Keyboard in the menu bar, find your meter, and connect. The menu shows connection status and the last reading.

Choose whole millimetres or metres to three decimal places. With keyboard output enabled, click into a field and measure to enter the distance followed by Return. Switch keyboard output off when you only want to read the value in the menu.

Includes device profiles for the TLM165s, Leica DISTO, and Bosch GLM 50 C. Add a profile for another compatible device by copying its protocol and entering its advertised name or identifier.

Created and maintained by Bruce Goldsmith Design.

## Review notes

A compatible Bluetooth LE laser distance meter is required for live readings. Open the app’s menu bar item and choose Find Meter. Allow Bluetooth, select the meter and connect. Enable Keyboard Output and use Open Accessibility Settings to allow this copy of Laser Meter Keyboard to control the computer. If the permission message persists, quit and reopen that same copy and reconnect to the meter. Open a blank TextEdit document and click in the document. With the meter menu closed, take two measurements. Each should appear followed by Return. Reopen the menu to inspect the last reading. There is no account or sign-in.

The development-signed sandboxed archive was tested with a Bosch GLM 50 C. A live reading of 3018 mm was entered into TextEdit after renewing Accessibility approval and reopening the archive. For a build-specific approval, follow the [Mac permission recovery steps](../../README.md#last-reading-updates-but-the-mac-does-not-type-after-a-build-change). For submission, attach a video filmed with a separate camera showing the Mac and meter connecting and entering a real value. Supply the publisher’s review contact in App Store Connect.

## Privacy and support

Proposed App Privacy response for this build: Data Not Collected. The app processes measurements locally and stores preferences and custom meter profiles on the Mac. With keyboard output enabled, the active destination app receives the reading as typed text and handles it under its own policies.

Publish the text in [privacy.md](privacy.md) at a stable HTTPS address approved by the publisher. Use that address in App Store Connect and make it accessible from the app. A proposed support contact is the [BGD contact page](https://www.flybgd.com/en/paragliders/contact-90-0-0.html). Confirm the publisher, pricing, age rating, and privacy answers before submission.

## Screenshots

The [English screenshots](screenshots/en-US/) are 2560 × 1600 PNGs. The first pairs the connected menu with the real reading in TextEdit. The remaining images show Find Meter, Device Profiles, and a close-up of the menu bar icon and dropdown.

## Build the sandboxed store candidate

From the repository root, use the publishing team’s ID:

```sh
xcodebuild -project macos/LaserMeterKeyboard.xcodeproj -scheme LaserMeterKeyboard \
  -configuration Release -destination 'generic/platform=macOS' \
  -xcconfig macos/app-store/Store.xcconfig DEVELOPMENT_TEAM=YOUR_TEAM_ID \
  -archivePath macos/build/store-review/LaserMeter.xcarchive archive
```

The store configuration enables App Sandbox and Bluetooth access. The existing direct-download build uses its usual signing and entitlement settings. Open the validated archive in Xcode Organizer for App Store Connect distribution after the live keyboard test passes.
