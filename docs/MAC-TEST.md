# Hands-on test on a Mac

What only a person at a Mac can check. It needs Apple Silicon and macOS 15 or later. Note the number of a step that goes wrong, and what you saw.

## Get the app

1. Open [the full macOS run](https://github.com/ajianaz/crastu/actions/runs/53103297083) on GitHub and download the artifact `crastu-mac`. Later short runs by hand have none. It holds `Crastu-mac.zip` and a picture of every screen. GitHub keeps it for 14 days.
2. Unpack `Crastu-mac.zip` and move `Crastu.app` to Applications.
3. The app is not signed with an Apple certificate, so macOS blocks the first start. Open it once, then choose Open Anyway in System Settings, Privacy & Security.

With every new build macOS may ask for the permissions and the Keychain again, for the same reason. When a permission is on and still does not work, remove Crastu from that list and add it again.

## Dictation

1. The setup page explains each permission, and opens the right page of System Settings.
2. Download the speech model (376 MB) from the setup page. Progress is shown, and it works after that without a restart.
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
13. Hold the key, talk for five seconds, and press another key or Escape while you still hold it. The pill offers ⌃⌥Z for about eight seconds, and pressing it inserts the text where you were. On a QWERTZ or AZERTY keyboard, press the key that types z. After the offer, ⌃⌥Z works in other apps again.
14. Do the same, and let the offer pass. History shows the recording without a text; Transcribe again puts its text in the list.
15. Press a real shortcut with the dictation key, such as Right Option and a letter. Nothing stays behind, not even on the History page.
16. Unplug or switch off the only microphone while you talk. After about three seconds the pill says so, and what was heard becomes text.
17. Hold the key in a quiet room and say nothing: the pill says "Nothing heard", and History offers Transcribe again. Then whisper a sentence from half a metre: it must become text.
18. Settings, Dictation: choose Indonesian and say three short sentences, then the same with Detect.
19. Choose the keyboard layouts Dvorak and "Dvorak - QWERTY ⌘" in turn, and dictate into Notes with each. The text is pasted, and no other command of Notes runs.
20. The log has a line "a recording ended" for each dictation. Note `first_sample_ms` of the first one after the start and of three later ones, with the built-in microphone and with AirPods.

## macOS 27.3 and later

Apple split the old Accessibility permission in two and did not document which one covers pasting. Please note what you see.

1. The setup asks for "System & App Protection Override". Allow opens a prompt or System Settings. If only the front page of Privacy & Security opens, that is expected.
2. In which of the two lists does Crastu appear? Does the setup turn to Allowed after you switch it on, without a restart?
3. Switch on only that one, then only Accessibility. With which does a dictation reach Notes?
4. Allow Crastu for one app and not for another, and dictate into the second. After one more try the pill offers ⌃⌥C and names that app, the text is kept, and the clipboard is as before.
5. The buttons for Microphone and Input Monitoring still open their own pages.
6. Open the log folder from the About page and find the line "the version of macOS". `version` must be the real one (2703 for macOS 27.3); `told` is what macOS tells the app and may be lower. Note both, and what `uname -r` prints in Terminal. Do this on any macOS.

## Window and menu bar

1. The menu bar item is there. Dictating works while its menu is open.
2. Close the window and click the app again: the window comes back. Also from minimised.
3. History shows the texts. Delete one, then all.
4. The three font choices and the light and dark themes look right.
5. Quit from the menu. The app is gone from Activity Monitor within about ten seconds.

## Clips

Use a talk or a podcast of ten minutes or more, with one or two people in the picture.

1. Clip, Add a video: the file dialog of macOS opens. Cancel it once, then choose two files at once. Dictation stands still while the dialog is open; that is known.
2. The stages Shots, Words, Sounds, Faces and Text in the picture all end without "Failed". Note how long it took and how long the video is.
3. Dictate into Notes while the video is read. The text comes about as fast as before.
4. Find clips. Do the first three make sense on their own? Every card has a picture, and the face is in it.
5. Choose a clip. Cut it by its words, change the layout to Two faces and Whole, and play it.
6. Dictate while the clip plays. The clip pauses, and the text has none of its words, also not at the beginning. The clip does not go on by itself.
7. Accept two clips and export them. Show the file opens Finder with the file selected.
8. Send one file to your phone and look at it there: sound, captions, and the face in the picture.
9. Quit while a clip is exported. Crastu is gone within a few seconds, and there is no half file in Movies, Crastu.

## A crop that follows

Use a video in which one person walks about while the camera stands still, and one with two people of whom one gets up or moves. Import them anew: a video that was read by an earlier version keeps its coarse places.

1. Note how long the stage Faces takes, and how long the video is. Compare with a video of somebody who sits.
2. Choose a clip in which the person sits: the picture stands perfectly still, also when the head moves.
3. Choose one in which the person walks, with One face. The crop goes along, starts and stops softly, and does not tremble, hunt or overshoot. The face is never cut off for more than a moment.
4. Choose a clip with a cut in it: the crop jumps exactly with the cut and never glides over it.
5. Two faces: each half stays with its own person, also when they pass each other. Whole never moves.
6. Look at fine patterns (a shirt, a bookshelf) while the crop moves slowly: nothing flickers.
7. Export the walking clip. It takes about as long as one that stands still, and the file moves like the preview. The report says that nobody is in the picture only where that is true.

## Preview of a clip

Use two videos of 60 frames a second, one 1920x1080 and one 3840x2160 in HDR, as an iPhone records them. Play each clip for at least ten seconds, first before its smaller copy is made and then with it.

1. Picture and sound run together, and the sound has no gaps, also while you resize the window.
2. Pause, jump and change the clip: the picture follows at once.
3. Change the captions and the layout while it plays. It plays on from the same place.
4. Pause, and note the lines with `film: played` in the log: frames shown and dropped, and the time for one. [PREVIEW.md](PREVIEW.md) says what they mean.
5. Let the Mac sleep while a clip plays, and wake it. It plays on or is paused, and does not say that the sound output does not respond.
6. Export the clip, and open the file next to the preview, paused at the same moment. The colours look the same.

## Optional

1. A server for cleaning up text: save a key, restart, and the key is still used.
2. Agents: turn them on in Settings and connect one with the command shown there. A risky request opens the approval window; Deny really stops it.

## When something goes wrong

Logs are in `~/Library/Logs/Crastu`. They hold no dictated text.

Settings and the dictated texts are in `~/Library/Application Support/Crastu`, so look before you share a file from there.
