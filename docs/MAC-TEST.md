# Hands-on test on a Mac

What only a person at a Mac can check. It needs Apple Silicon and macOS 15 or later. Note the number of a step that goes wrong, and what you saw.

## Get the app

1. Open [the full macOS run](https://github.com/ajianaz/crastu/actions/runs/53191816857) on GitHub and download the artifact `crastu-mac`. Later short runs by hand have none. It holds `Crastu-mac.zip` and a picture of every screen. GitHub keeps it for 14 days.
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
8. A dictation of about ten seconds: how long until the text appears? Choose the text in History: under the name of the app it says "pasted 0.8 s after you stopped". Note it for five dictations, and which Mac it is. The goal is under 1.0 s with Whisper Small on an M1. The log has the same as `wait_ms`, next to the length of the recording.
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

## Style for each app

1. Dictate into Notes, Slack or another chat, and Terminal. Settings, Dictation lists them at the end of the page, the last one first.
2. Set Notes to Chat and dictate one sentence: no full stop at its end. Set it back to Automatic.
3. With a language model on, switch it off for one app and dictate there. The text comes faster, and the server's own log shows no request.
4. Restart Crastu: the choices are still there.

## Dictionary

1. Dictate a sentence with a name that comes out with the wrong capitals, such as "github". Choose it in History, press Add to dictionary, type the name as it should be, and press Enter.
2. Dictate the sentence again: the name is spelled your way.
3. Settings, Dictation, at the end of the page: change the word, dictate, remove it, dictate.

## Keep the microphone ready

Settings, Dictation. It is off at first; the microphone indicator of macOS must be off between dictations until you turn it on.

1. Turn it on. The indicator stays on. Dictate five times and start to speak at the same moment as you press: the first word is complete. Compare with the switch off.
2. `first_sample_ms` in the log is now close to 0.
3. Do step 1 with AirPods. Is the first word complete, and how much worse does music sound?
4. Connect and remove AirPods while nothing is recorded, then dictate. The first dictation after the change works, or the pill says why not. Press the key within a second after connecting them, too: the start of the sentence may be missing, and the rest is there.
5. Let the Mac sleep for a minute, wake it, and dictate at once.
6. Leave the Mac alone for longer than its time to sleep. Does it go to sleep? `pmset -g assertions` in Terminal shows what holds it awake.
7. Play a clip, and dictate while it plays. The text has no word of the clip, also not at its beginning.
8. Turn the switch off while you hold the key and speak. The dictation ends normally, and the indicator goes off after it.
9. Look at Crastu in Activity Monitor with the switch on and nothing recorded, and note its CPU.

## Check for updates

1. Settings, About: Check for updates. Before the first release it says that there is none; with one, which version is the newest. The button to the release page opens your browser.
2. Turn off Wi-Fi and press it again: it says why it failed, within 15 seconds. Dictation goes on meanwhile.
3. Turn on Offline: the check is refused, and Settings, Privacy lists it.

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
5. Quit from the menu. The window closes at once and the app is gone from Activity Monitor within a second or two. When a text is still being written or the disk is slow, it takes longer, but never more than about half a minute.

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

## Voice

1. Voice, Download: the size and the conditions are on the page before you press it. Afterwards the page offers New project.
2. Type three paragraphs in your language and press Generate all. Note how long it took and how long the speech is. Does it sound natural?
3. Dictate into Notes while it generates. The text comes about as fast as before.
4. Play a take and dictate. The take pauses, the text has none of its words, and it does not go on by itself.
5. Play a clip, go to Voice and play a take: only the take is heard.
6. Change a paragraph, and the voice of another one. Both takes are marked as not up to date.
7. Import script: the file dialog of macOS opens and takes a text file. Dictation stands still while it is open.
8. Export as M4A, without FFmpeg, with SRT. The dialog asks for a folder, and Show in folder opens Finder with the file selected. Play it in QuickTime.
9. Settings, Voice engines: add a server with a key and press Test. macOS may ask about the Keychain once. Quit, start again and test once more: the key is still there.
10. Type a paragraph without pressing Add, press Generate all and quit at once. Crastu is gone within a few seconds, and after the next start the paragraph is there.
11. Leave Crastu alone for three minutes after generating. In Activity Monitor its memory has gone down by some 400 MB.

## Edit

Use two videos, one of them with somebody who talks, and a song.

1. Edit, New project, then Import: the dialog says "Choose videos and sound" and takes several files at once.
2. Put both videos and the song on the tracks. Play: picture and sound run together, also over a cut, and the picture is sharp in the larger player.
3. With the trackpad: drag an item, its edges, and over to another track. Scroll and pinch or ⌘-scroll the timeline. Nothing lags, and the item stays under the pointer.
4. Only with the keyboard: Tab to the timeline, then arrows, S, [, ], Delete, ⌘Z, ⌘ with the arrows. With VoiceOver the timeline says which item is chosen and where it is.
5. Choose an item. Change its speed, volume and fades with the sliders while it plays. Set the crop by hand.
6. Add captions and correct a word.
7. Dictate into Notes while the project plays. It pauses, the text has none of its words, and it does not go on by itself.
8. Go to Clip while it plays, play a clip, and come back: the project's picture is there again, at its place. The same with Voice and a take. Only one thing is heard at any time, and nothing goes on by itself.
9. Move one of the files to another folder in Finder. Within a few seconds it is missing in the list and its items are marked. Find it again: the dialog says what it is for.
10. Export, cancel once, then let it finish and show it in Finder.
11. Change something and press ⌘Q at once. After a new start the change is there.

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
