# Installing Habiti on your iPhone or iPad from Windows (sideloading)

Until the Apple Developer Program membership is active, builds reach your iPhone by
"sideloading": GitHub builds the app without a signature, and Sideloadly on your PC signs it with
your free (backup) Apple ID and installs it over USB. This is functional spec section 12.6.

## 1. Get the .ipa from GitHub

1. Open the repository on GitHub and go to the **Actions** tab.
2. Choose **Sideload** in the list on the left.
3. Press **Run workflow** (on the right), keep the branch as `main`, and press the green
   **Run workflow** button. Instead, you can push a tag such as `m0-side1`.
4. Wait for the run to finish with a green tick. It takes about 10 minutes.
5. Open the run and scroll to **Artifacts** at the bottom. Download
   `Habiti-unsigned-buildN`.
6. GitHub always downloads artifacts as a `.zip`. Right-click it in File Explorer, choose
   **Extract All**, and you'll find `Habiti-unsigned.ipa` inside.

An `.ipa` is the file format for an iPhone app. It's a zip file with the app inside.

## 2. Once only: prepare the PC and the iPhone

- On the PC: install Sideloadly from sideloadly.io, and Apple's **iTunes** and **iCloud for
  Windows** from Apple's website (not the Microsoft Store versions). Sideloadly needs their
  drivers to talk to the iPhone.
- On the iPhone: the first install will ask for **Developer Mode**. Turn it on in
  **Settings › Privacy & Security › Developer Mode**. The iPhone restarts and asks you to confirm.

## 3. Install

1. Connect the iPhone by USB, unlock it, and tap **Trust** if it asks about this computer.
2. Open Sideloadly. Your iPhone should appear under **iDevice**.
3. Drag `Habiti-unsigned.ipa` onto Sideloadly.
4. Enter your **backup** Apple ID in **Apple account**. Never your main one.
5. Press **Start**. Enter the Apple ID password, and the two-factor code if asked.
6. When it says **Done**, the Habiti icon (a teal "H" made of heat-map tiles) is on the Home
   Screen.
7. The first time only: on the iPhone, open **Settings › General › VPN & Device Management**, tap
   your Apple ID under **Developer App**, and tap **Trust**.
8. Open Habiti. You should see the Habits screen with today's date and the glass tab bar
   (Statistics, Habits, Settings).

## On an iPad

The same `.ipa` works on an iPad with iPadOS 27. Connect the iPad by USB instead of the iPhone and
follow the same steps, with the same backup Apple ID. Developer Mode and **Trust** have to be set once
on the iPad too. The iPad has its own data until iCloud sync arrives.

To take your habits over to the iPad now, back up on the iPhone (**Settings › Data**), save the
file to iCloud Drive in Files, and restore it on the iPad. Later changes don't travel between the two.

## Things to know

- **The app expires after 7 days.** It then won't open until you install it again with
  Sideloadly (same steps). Your data is kept as long as you install over it and don't delete it.
- **Updates:** install a newer .ipa the same way. It replaces the old app and keeps your data.
- **Before a bigger update**, make a backup first: **Settings › Data › Back up** in Habiti
  (from M4a), and save the file to Files. **Restore from backup** on the same page brings everything
  back. Older builds have **Export to CSV** instead, which can't be restored.
- **No widgets** in sideload builds, because a free Apple ID can't sign them. They arrive with
  TestFlight builds.
- **No iCloud sync** in sideload builds. Data stays on the phone. Sync arrives with TestFlight
  builds, after enrolment.
- **Free Apple ID limits:** at most 3 sideloaded apps at once and 10 new app IDs a week.
- **If Sideloadly fails** with iOS 27, try AltStore with AltServer for Windows, which does the
  same job.
- If Sideloadly reports an error, copy its log (the text at the bottom) into the project thread.
