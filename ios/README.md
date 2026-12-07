# Laser Meter for iPhone

Connect an iPhone running iOS 16 or later directly to a Bluetooth LE laser meter. The app receives measurements in the background. The Laser Meter keyboard can insert each new measurement into the active text field while the keyboard is visible.

## Install from Xcode

1. Open `LaserMeter.xcodeproj`. In Xcode settings, sign in with the Apple account for your development team.
2. Select the same team in **Signing & Capabilities** for both **LaserMeter** and **LaserMeterKeyboard**. Both targets use automatic signing and need provisioning profiles for the same App Group. The default group is `group.com.flybgd.LaserMeter`.
3. Connect and unlock your iPhone. On the phone, enable **Settings → Privacy & Security → Developer Mode**, restart, and confirm when prompted.
4. Select the **LaserMeter** scheme and your iPhone in Xcode, then click **Run**.

To keep your signing settings local, you can set `DEVELOPMENT_TEAM = YOUR_TEAM_ID` in `Config/Local.xcconfig`. If your team needs different identifiers, set `METER_APP_ID` there as well. The keyboard identifier and App Group are derived from it.

## Use the keyboard

1. Open **Laser Meter → Find Meter**. Allow Bluetooth access, select the meter, and wait for **Connected**. If the Mac is using the meter, disconnect it there first.
2. In iPhone **Settings → General → Keyboard → Keyboards → Add New Keyboard**, select **Laser Meter**. The keyboard reads measurements locally and works without Full Access.
3. Open a note, tap the text field, then hold the globe key and select **Laser Meter**. With **Auto-insert** on, take three measurements. Each should appear once, including consecutive measurements with the same value.
4. Turn **Auto-insert** off to preview readings and tap **Insert Latest** when you want to enter one. Set the unit and **Return after reading** in the Laser Meter app.

Readings taken while the keyboard is hidden are available through **Insert Latest**. Switching back to the keyboard starts automatic entry with the next measurement. If the app is terminated, reopen it and reconnect. Secure text fields and apps that disallow third-party keyboards use the system keyboard.

## Add a meter

Open **Device Profiles** to inspect the built-in TLM165s, Leica DISTO and Bosch GLM 50 C profiles. For a different unit of a known model, duplicate its profile and enter the advertised name or peripheral identifier. You can also select an unrecognised device under **Find Meter → Other Bluetooth devices** and copy a compatible protocol. A meter with a different packet format requires a corresponding decoder.

## Run the logic tests

From this directory, run `xcrun swift test` with Xcode selected as the developer toolchain. The tests cover decoding, units, custom profile persistence and keyboard reading delivery. The Bluetooth connection and text insertion into another app require a physical iPhone and meter for end-to-end testing.
