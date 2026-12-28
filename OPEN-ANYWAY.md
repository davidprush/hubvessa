# Opening Hubvessa the first time

Hubvessa is signed ad hoc. It has no Apple developer certificate and is not notarized, so macOS asks you once.

1. Open the DMG and drag Hubvessa to Applications.
2. Open Hubvessa. macOS says that it can't check the app. Choose Done, not Move to Trash.
3. Open System Settings, Privacy & Security, and scroll down to Security.
4. Beside the line about Hubvessa, choose Open Anyway. Enter your password or use Touch ID, then choose Open Anyway once more.

macOS remembers the answer until you replace the app. Do the same after an update.

Open Anyway is shown for about an hour after step 2. If it is not there, open Hubvessa again.

## Check that the file is the right one

Compare the DMG with the SHA-256 that was published with it, before you open it:

```sh
shasum -a 256 ~/Downloads/Hubvessa-*.dmg
```

## Check that the app works on this Mac

This builds a hub in a temporary folder, sends a message, finishes a project, moves the hub away and back, and deletes the folder. A hub you already use is not touched.

```sh
/Applications/Hubvessa.app/Contents/MacOS/Hubvessa --self-check
```

## Needs

An Apple Silicon Mac with macOS 15 or later.
