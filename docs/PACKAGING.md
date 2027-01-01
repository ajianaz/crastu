# Packaging (macOS app bundle)

A bare binary gets its permissions attributed to the terminal that started it, so permission and hotkey tests need a real `.app` with an `Info.plist`. `scripts/bundle-mac.sh` builds one. It needs macOS and the pinned compiler on the `PATH`.

## Build the bundle

```sh
sh scripts/fetch-native.sh          # once: sherpa-onnx and ONNX Runtime, pinned by SHA-256
sh scripts/bundle-mac.sh            # a release build in build/Crastu.app
sh scripts/bundle-mac.sh --smoke    # also runs the bundled program once with --smoke
```

| Variable | Meaning |
|---|---|
| `CRASTU_SIGN_ID` | The `codesign` identity. Without it the signature is ad hoc |
| `CRASTU_VERSION` | The version in `Info.plist`. Default: `VERSION` in `apps/crastu/start.blood` |
| `BLOOD` | The compiler. Default: `blood` |

What is in `Contents`:

- `MacOS/crastu`: the program.
- `Info.plist`: identifier `dev.crastu.desktop`, macOS 15.0 or later, and the text of the microphone question. Accessibility and Input Monitoring have no keys there.
- `Frameworks`: the two libraries of the speech part.
- `Resources/Fonts` and `Resources/Licences`.

The script signs the libraries, then the app, and checks the signature. It does not notarise; `scripts/release-mac.sh` does, for a release ([RELEASING.md](RELEASING.md)).

The macOS job in CI (started by hand, or by a `mac-*` tag) builds the same bundle and keeps it for 14 days as `crastu-mac`, with a picture of every screen.

## Ad-hoc signing

The default signature is ad hoc: no Apple identity is involved. It belongs to the exact binary, so it changes with every build, and macOS may ask for the permissions and for the key in the Keychain again. A stable identity fixes that; choosing one is the owner's decision.

## Hands-on test

[MAC-TEST.md](MAC-TEST.md) has the steps, including those for issues #4 and #56.
