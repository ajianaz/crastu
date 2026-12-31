# Hands-on test on a Mac

What only a person at a Mac can check. It needs Apple Silicon and macOS 15 or later. Note the number of a step that goes wrong, and what you saw.

## Get the app

1. Open the last manual run of the CI workflow on GitHub and download the artifact `crastu-mac`. It holds `Crastu-mac.zip` and a picture of every screen. GitHub keeps it for 14 days.
2. Unpack `Crastu-mac.zip` and move `Crastu.app` to Applications.
3. The app is not signed with an Apple certificate, so macOS blocks the first start. Open it once, then choose Open Anyway in System Settings, Privacy & Security.

With every new build macOS may ask for the permissions and the Keychain again, for the same reason. When a permission is on and still does not work, remove Crastu from that list and add it again.

## Dictation

1. The setup page explains each permission, and opens the right page of System Settings.
2. Download the speech model from the setup page. Progress is shown, and it works after that without a restart.
3. Hold Right Option in Notes, speak, let go. The pill shows that it listens, and the text appears at the cursor.
4. What was on the clipboard before is still there.
5. Do the same in Safari, VS Code and Terminal.
6. The microphone indicator of macOS goes away after each dictation.
7. In a password field nothing is typed, and Crastu says why.
8. A dictation of about ten seconds: how long until the text appears?
9. The pill never takes the focus from the app you type in.
10. Change the key and the mode (hold or tap) in Settings, and dictate again.
11. Connect or remove AirPods, also in the middle of a dictation.
12. Let the Mac sleep, wake it, and dictate.

## Window and menu bar

1. The menu bar item is there. Dictating works while its menu is open.
2. Close the window and click the app again: the window comes back. Also from minimised.
3. History shows the texts. Delete one, then all.
4. The three font choices and the light and dark themes look right.
5. Quit from the menu. The app is gone from Activity Monitor within about ten seconds.

## Preview of a clip

Use two videos of 60 frames a second, one 1920x1080 and one 3840x2160. Play each clip for at least ten seconds, first before its smaller copy is made and then with it.

1. Picture and sound run together, and the sound has no gaps, also while you resize the window.
2. Pause, jump and change the clip: the picture follows at once.
3. Change the captions and the layout while it plays. It plays on from the same place.
4. Pause, and note the lines with `film: played` in the log: frames shown and dropped, and the time for one. [PREVIEW.md](PREVIEW.md) says what they mean.
5. Export the clip, and open the file next to the preview, paused at the same moment. The colours look the same.

## Optional

1. A server for cleaning up text: save a key, restart, and the key is still used.
2. Agents: turn them on in Settings and connect one with the command shown there. A risky request opens the approval window; Deny really stops it.

## When something goes wrong

Logs are in `~/Library/Logs/Crastu`. They hold no dictated text.

Settings and the dictated texts are in `~/Library/Application Support/Crastu`, so look before you share a file from there.
