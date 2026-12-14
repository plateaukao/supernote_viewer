# Supernote Viewer

A read-only macOS app for Supernote `.note` files. It opens local notes
offline and displays one page at a time. Use **⌘O** to open a note and
the arrow keys to move between pages.

## Build

Requires macOS 14 or later and Xcode or the Xcode Command Line Tools.

```sh
./build.sh
open "build/Supernote Viewer.app"
```

The viewer renders Ratta RLE bitmap layers and embedded PNG templates.
The format implementation refers to [supernote-web-viewer](https://github.com/cristianvasquez/supernote-web-viewer)
and its [supernote-typescript parser](https://github.com/philips/supernote-typescript).

## Sign and notarize a release

Install a **Developer ID Application** certificate with its private key.
Create a Keychain profile once. The command prompts for credentials.

```sh
xcrun notarytool store-credentials supernote-viewer
```

Build, sign with the hardened runtime, submit to Apple, and staple the
ticket after acceptance.

```sh
SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=supernote-viewer ./notarize.sh
```

The release ZIP is written to `build/` with the app version and build
architecture in its filename. The deployment target is macOS 14.
