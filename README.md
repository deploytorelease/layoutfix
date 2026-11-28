# SwiftGlobe

SwiftGlobe is a free macOS utility for diagnosing keyboard layout switching lag. If a few letters come out in the previous layout after you switch, try disabling the floating language indicator beside the text cursor.

## Download

[Download the latest release](https://github.com/deploytorelease/layoutfix/releases/latest). Download `SwiftGlobe-macOS-universal.zip`, unzip it, and move SwiftGlobe to Applications. The release is signed with Developer ID and notarized by Apple. It supports Apple silicon and Intel on macOS 14 or newer.

SwiftGlobe was originally released as LayoutFix.

## Try the fix

SwiftGlobe opens on **Switching**, where the indicator setting and the before-and-after test are both visible.

1. In **Switching test**, record a baseline. Use your usual shortcut and immediately type five letters.
2. Select **Disable indicator**. Reopen affected apps or sign out and back in to reload the setting across the session.
3. Record **After** using the same shortcut, starting layout, and five keys.
4. Select **Restore original setting** to undo the change. Reopen affected apps again or sign out and back in.

**Layouts** shows direct shortcuts and enabled input sources. **Switching** shows system shortcut assignments and potential conflicts. Choose a preset for Previous or Next, activate an enabled layout, or open macOS settings to record a different key combination. To assign separate layouts to left and right Command, choose an input source for each side, enable Command taps, and grant Input Monitoring when macOS asks. A quick press and release switches layouts while SwiftGlobe is running. Keep holding Command to use it normally in a shortcut.

In **Layouts → Direct layout shortcuts**, record a combination for each layout, for example **⌘1** for ABC or **⌘2** for Russian. Use Command, Control, or Option with another key. These shortcuts work without Input Monitoring. Choose combinations you can spare across apps, since a global shortcut can replace an app’s local shortcut.

**General** offers **Open at Login** and **Show in Menu Bar**. At login SwiftGlobe starts without opening its window. Closing the window keeps the app and its global shortcuts running. Quit SwiftGlobe to stop them. You can hide the menu bar icon from General or from the icon’s menu.

**Text tools** converts pasted text by matching physical keys between two enabled layouts. It also stores replacement phrases locally for copying and exports an Apple-compatible property list. Drag the exported file into macOS Text Replacements for automatic expansion in compatible apps.

**Switching** groups the floating indicator and switching test with system keyboard options for input source shortcuts, Caps Lock, Fn/Globe, Quick Note, and per-document switching. Try the options individually and compare the results. SwiftGlobe backs up the original macOS settings. Each change can be undone on its own, and **Restore all changes** restores the backups and turns off direct shortcuts and Command taps. If the indicator was already disabled, **Use system default** removes the override. If macOS still uses a previous setting, sign out and back in. The Fn/Globe action may require a restart.

- [Apple’s keyboard shortcuts](https://support.apple.com/en-us/102650)
- [Apple’s Input Sources settings](https://support.apple.com/en-us/guide/mac-help/mchl84525d76/mac)
- [Reported workarounds for layout switching lag](https://chimit.me/posts/macos-input-source-switch-lag/)

The optional test at the bottom of Switching counts how many of five typed letters matched the previous layout. Use the same switch direction and physical keys for both samples. Only keys that produce different letters in the two layouts can be compared. Incomplete or entirely incomparable samples leave the previous result in place. Results describe typing inside SwiftGlobe. Other apps and input methods may behave differently.

## What changes

SwiftGlobe writes the same user preference as `defaults write kCFPreferencesAnyApplication TSMLanguageIndicatorEnabled -int 0`. macOS uses this undocumented preference for the floating indicator. Its effect can vary by macOS version and shortcut. The input menu in the menu bar can still show the current layout.

Original values, including whether they existed, are backed up in `~/Library/Application Support/LayoutFix/`. Keyboard and shortcut settings use undocumented macOS preferences and preserve unrelated entries in the same dictionary. If the setting was already disabled, the app leaves it as it found it. Sample typing is kept in memory during the test. Only the summary results are saved locally. The app runs without administrator access or Accessibility permission. Optional global Command taps require Input Monitoring. The event listener examines modifier state and whether another key or mouse button was used. It never extracts or saves typed characters, and it skips macOS Secure Input.

## Build and test

Install Xcode 26 or newer, or the matching Command Line Tools. The app targets macOS 14 and later.

```sh
swift test
./scripts/build-app.sh
open dist/SwiftGlobe.app
```

The build script puts the universal app and ZIP in `dist/`.

To sign a local review build with an installed development certificate, set `LAYOUTFIX_DEVELOPMENT_IDENTITY` to its full `Apple Development: …` identity when running the script.

### Notarized builds

For public distribution, install a **Developer ID Application** certificate with its private key and [set up a Keychain profile for `notarytool`](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). Then run:

```sh
LAYOUTFIX_SIGNING_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
LAYOUTFIX_NOTARY_PROFILE='layoutfix-notary' \
./scripts/build-app.sh
```

The script signs with Hardened Runtime, submits the app to Apple, staples the returned ticket, and checks Gatekeeper acceptance before producing the distribution ZIP.

## License

[MIT](LICENSE)
