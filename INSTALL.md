# IPTV Lite — Installation Guide (Windows + Sideloadly)

This guide installs the unsigned IPA on a **1st-generation iPad Air (iPad4,1 / iPad4,2)** running **iOS 12.0 – 12.5.7**.

The app interface is in Turkish. Tab names used below:

- **Hesaplar** = Accounts
- **Kitaplık** = Library
- **YouTube** = YouTube

## Requirements

- iPad Air 1st generation, iOS 12.0 or later
- Windows 10 or Windows 11 PC
- USB cable (data cable, not charge-only)
- Apple ID (a free Apple ID is enough)
- The IPA file: `D:\Iptv\dist\IPTVLite-unsigned.ipa`

## Step 1 — Prepare Windows

1. Install **iTunes for Windows** from Apple's website:
   https://www.apple.com/itunes/download/standalone
   Use the classic iTunes installer, not the Microsoft Store version. This installs the Apple mobile-device drivers Sideloadly needs.
2. Download **Sideloadly** from the official site:
   https://sideloadly.io/
3. Run the Sideloadly installer and finish the setup.
4. Restart Windows if the installer asks you to.

## Step 2 — Connect the iPad

1. Connect the iPad to the PC with the USB cable.
2. Unlock the iPad.
3. When **"Trust This Computer?"** appears, tap **Trust**.
4. Enter the iPad passcode if requested.
5. Open **Sideloadly**.
6. Confirm that the iPad name and iOS version appear in the top device area.
   If no device appears, see Troubleshooting below.

## Step 3 — Select the IPA

1. Drag `D:\Iptv\dist\IPTVLite-unsigned.ipa` into the Sideloadly window.
   Alternatively, click the **IPA** icon and select the file.
2. In the **Apple ID** field, enter your Apple ID.
3. Leave the other options at their defaults.
4. Click **Start**.

## Step 4 — Sign in to Apple

1. Enter your Apple ID password when Sideloadly asks for it.
2. If your account uses two-factor authentication:
   - Create an **app-specific password** at https://appleid.apple.com/
     (Sign-In and Security → App-Specific Passwords), then paste it into Sideloadly.
   - Or follow the verification code prompt shown by Sideloadly.
3. Wait until Sideloadly reports **Done**.
   The first installation can take a few minutes.

## Step 5 — Trust the developer on the iPad

1. On the iPad, open **Settings**.
2. Go to **General → Profiles & Device Management**.
   On iOS 12 the menu is called **Profiles & Device Management**.
3. Tap your Apple ID under **Developer App**.
4. Tap **Trust "[your Apple ID]"**.
5. Tap **Trust** again to confirm.

If the profile is not listed, open IPTV Lite once, close it, and check the menu again.

## Step 6 — Launch and add your account

1. Open **IPTV Lite** on the iPad.
2. Open the **Hesaplar** (Accounts) tab.
3. Tap **+** and choose:
   - **M3U** for an M3U playlist URL, or
   - **Xtream** for an Xtream Codes account.
4. Enter the account details and save.
5. Open the account to browse live TV, movies and series.
6. Use **Kitaplık** for favorites and continue watching.
7. Use the **YouTube** tab for the in-app YouTube page.

Account credentials are **not** built into the app. Only the accounts you add are stored locally on the iPad.

## Step 7 — Re-signing after 7 days

A free Apple ID signs apps for **7 days**. When IPTV Lite stops opening:

1. Connect the iPad to the PC again.
2. Open Sideloadly.
3. Select the same IPA.
4. Enter the same Apple ID.
5. Click **Start** again.

Re-signing with the same bundle ID normally keeps your app data.

## Troubleshooting

### Sideloadly does not detect the iPad

- Use a different USB cable and port.
- Make sure iTunes is installed and the Apple Mobile Device Service is running.
- Unlock the iPad and tap **Trust** again.
- Restart the PC and the iPad, then reopen Sideloadly.

### "Unable to install" or "integrity could not be verified"

- Complete Step 5 (trust the developer profile).
- Delete the old IPTV Lite app, then install again.
- If the bundle ID already exists on the Apple ID, change the bundle ID in Sideloadly
  (for example `com.hamzaozcan.iptvlite2`). Changing it creates a separate app with separate data.

### App closes immediately on launch

This build was made with **Xcode 16.2** specifically to avoid the known iOS 12
`BKSProcessErrorDomain bootstrap-failed` issue. If it still closes immediately,
report the exact error and the Xcode build will be changed.

### YouTube does not load correctly

iOS 12 uses an older WebKit engine. YouTube may show a mobile or unsupported-browser
page. Use the Safari button in the YouTube page as a fallback.

### A channel or movie does not play

- Xtream live `.ts` URLs are converted to `.m3u8` with a `.ts` fallback.
- Progressive MPEG-TS and some MKV/AVI files are not supported by AVPlayer.
- The current libVLC/FFmpeg decoders are bundled inside the app, so a separate VLC app is
  not required. Use the **"Dahili oynatıcıyla dene"** (Try built-in player) option if needed.
