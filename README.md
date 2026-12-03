# Remyy

A voice assistant with a glowing HUD for your Mac. Talk to it, and it talks back in real time using Google's Gemini Live API. It can search the web, keep memories, set timers, read your calendar, control your Mac, and (only when you turn the camera on) see you.

![Remyy live view](docs/screenshot-live.png)
*Screenshot uses sample data.*

## What it does

- **Live voice conversation** with interruption, using the Gemini Live API. Pick a voice and preview it.
- **Wake word.** Put it in standby and say "Remyy" to wake it.
- **News and facts lookup** (free, no extra key): Google News headlines plus Wikipedia summaries, with the sources shown as link chips. News needs the helper running; Google News gives headlines only. Optionally add a free Guardian key and/or a free NewsData.io key on the setup screen for article summaries. They are not required. Keys stay in your browser and are only sent to the local helper, which calls those services. Enter your city on the setup screen so weather and local news work without asking.
- **Weather** from [Open-Meteo](https://open-meteo.com/) (free, no key, separate from your Gemini limits). Only the city name you enter is sent to it. Open-Meteo's free service is for non-commercial use.
- **Persistent memory.** Tell it to remember things; it is stored in `~/.remyy/memory.json`, a plain file you can read or edit.
- **Screen vision.** Ask "what's on my screen?" and it captures one screenshot to answer.
- **Calendar and Notes.** Read today's events, add events, find and add notes.
- **Mac controls.** Open or quit apps, volume, mute, media keys, open URLs, notifications, sleep the display.
- **Camera (off by default).** Turn it on from the top bar; hide just the preview if you like.
- **Panels.** Timers, today's calendar, now playing (Spotify or Music), live CPU / memory / disk / temperature / battery stats, a conversation log, and a morning briefing.
- **Confirmation before risky actions** (quit an app, add an event or note, sleep the display), by voice ("yes" / "no") or by clicking. You can switch each one off.
- **Themes:** cyan, green, violet, rose.

## Requirements

- macOS 11 or later (developed on an Apple Silicon Mac; not tested on Intel Macs)
- [Google Chrome](https://www.google.com/chrome/)
- Python 3 (run `xcode-select --install` once if `python3` isn't found)
- A Gemini API key from [Google AI Studio](https://aistudio.google.com/apikey). You pay Google for your own usage; check their current pricing and free-tier limits.
- A microphone. Headphones are strongly recommended so Remyy doesn't hear itself.

## Install

```bash
git clone <this repo's URL>
cd remyy
bash install_remyy_app.sh
```

This builds `~/Applications/Remyy.app` on your Mac (nothing is downloaded or run from elsewhere). Open it from Finder or Spotlight. It starts a small local helper, opens Chrome in full screen with its own profile, and shuts the helper down when you quit (Cmd+Q).

On first launch, paste your Gemini API key on the setup screen and press Start. macOS will ask for permissions as features are used: microphone, camera, Calendar, Notes, screen recording, and automation of System Events, Music and Spotify. Anything you deny just disables that feature.

**Run without the app:** `python3 remyy_server.py` starts the helper and opens Remyy in your default browser at `http://localhost:8000/remyy.html`. Options: `--port 8000 --no-browser`.

**Which port?** Running `python3 remyy_server.py` yourself uses port **8000** by default (change it with `--port`). The `Remyy.app` made by `install_remyy_app.sh` starts the same helper on port **8765** so the two never clash, so you can have both. Use whichever address matches how you started it.

**Uninstall:** delete `~/Applications/Remyy.app` and, to remove all data, the folder `~/.remyy`.

## Privacy

- Your voice (and camera frames or screenshots, only when you use those features) is sent to Google's Gemini service. Remyy has no server of its own and sends nothing to the author.
- Screen questions go to Google's Gemini API using your key. News lookups send your search words to Google News and Wikipedia, plus The Guardian and NewsData.io if you add keys. Weather lookups send your city name to Open-Meteo.
- The wake word uses Chrome's built-in speech recognition, which is processed by Google's speech service while standby is on. Turn the wake-word checkbox off to avoid it.
- Your API key is saved in the local storage of Remyy's own Chrome profile (`~/.remyy/chrome-profile`) on your Mac. Anyone with access to your account on the Mac can read it.
- The conversation log is stored in that same browser profile and can be exported or cleared from the **Log** panel, or turned off on the setup screen.
- Calendar event titles, notes, search results and screen contents are treated as data, never as instructions. This reduces, but cannot completely remove, the risk of a prompt-injection attack through content the assistant reads.

## Safety design of the helper

The helper (`remyy_server.py`) listens on `127.0.0.1` only, creates a random token each launch that only the page it serves knows, and checks the `Host` and `Origin` headers so other websites cannot call it. It exposes only a fixed list of actions; there is no shell access or arbitrary script execution. Read it, it is one file.

## Optional: iStatistica temperatures

If you run iStatistica Pro with its web access enabled, Remyy shows CPU temperature and fan speed from it. It looks at `http://localhost:4027/api/` by default; to use another address create `~/.remyy/config.json`:

```json
{ "istatistica_url": "http://localhost:4027/api/" }
```

## Troubleshooting

- **Full screen:** Remyy opens in normal Chrome full screen, so right-click works. Move the mouse to the top of the screen to show the menu bar, or press Ctrl+Cmd+F to leave full screen.
- **Wrong microphone:** pick one from the **Microphone** list on the setup screen. If Chrome still uses another, check Chrome's Settings, Privacy and security, Site settings, Microphone.
- **"Couldn't connect":** check the API key and your internet connection. Google's live model names change; the **Model** field on the setup screen can be edited. Remyy tries a few fallback models.
- **"Port 8765 is being used"** (Remyy.app) or **"Address already in use"** on port 8000 (`python3 remyy_server.py`): another program holds that port. Quit it and relaunch, or for the manual helper pick another with `--port 8001`.
- **Logs:** `~/.remyy/launcher.log`.
- **After updating the files,** run `bash install_remyy_app.sh` again.

## Known limits

- The Mac controls, stats and installer are macOS-only.
- This was tested on one Apple Silicon Mac and in a simulated browser environment, not on many Macs or macOS versions. Expect rough edges.
- It depends on Google's preview Live API models and on Chrome features that can change.
- Thinking time before a reply is up to the model.

## Disclaimer

Remyy is an independent project. It is not affiliated with or endorsed by Google, Apple or Spotify. Gemini is a trademark of Google. Use at your own risk; see the license.

## License

MIT. See [LICENSE](LICENSE).

## Liquid theme

Pick **Liquid (like the iPhone app)** under Theme for a soft gradient backdrop, a glass orb and rounded glass panels. The other themes keep the original HUD look.

## Minimal mode

Tick **Minimal mode** on the setup screen, or press the **Minimal** button during a session, to show just the orb like the iPhone app. The panels and controls fade away; move the mouse or press a key to bring the controls back for a few seconds. Click the orb to wake it or put it to sleep. Use **Full view** to switch back. The choice is remembered.

## iCloud memory (share memory with the iPhone app)

The iPhone app keeps its memory in iCloud key-value storage. The native Mac app can use the same store, so a fact you tell Remyy on one device shows up on the other (newest change wins). It needs a paid Apple developer account, because iCloud is a restricted capability. It does not work with the Chrome version or the ad-hoc built app.

One-time setup:

1. Sign in to iCloud on the Mac (System Settings > Apple ID).
2. In Xcode: Settings > Accounts > your team > Manage Certificates > **+** > Apple Development.
3. On developer.apple.com > Certificates, Identifiers & Profiles:
   - **Devices**: add this Mac, using the Provisioning UDID from System Information > Hardware.
   - **Identifiers**: open `com.paulwagner.Remyy` and check iCloud (key-value storage) is on. It already is if the iPhone sync works.
   - **Profiles** > **+** > *macOS App Development* > pick that App ID, your Apple Development certificate and this Mac. Download the `.provisionprofile` file.
4. Put the file next to `install_remyy_native.sh` (or in Downloads) and run the installer again.

The installer then signs the app with your certificate and tells you "iCloud memory: ON". The memory panel says "Synced with your iPhone through iCloud". The first time, the Mac and iCloud memories are combined so nothing is lost. The app ID changes to `com.paulwagner.Remyy`, so macOS asks again for microphone, camera and speech access, and the Gemini key needs entering once. Memory stays in `~/.remyy/memory.json` on the Mac as well. Without a profile the installer builds exactly as before.

## Releasing a download (for the app's publisher)

`release_remyy_mac.sh` builds a signed and notarized `Remyy-<version>.zip`. People who download it can open it without Gatekeeper warnings, and iCloud memory sync works for them with no developer account.

One-time setup, on developer.apple.com > Certificates, Identifiers & Profiles (the account holder does this):

1. **Certificates** > **+** > *Developer ID Application*. Upload a certificate signing request (Keychain Access > Certificate Assistant > Request a Certificate from a Certificate Authority, saved to disk), download the `.cer` and double-click it to add it to the keychain.
2. **Profiles** > **+** > *Developer ID* (under Distribution) > platform *macOS* > App ID `com.paulwagner.Remyy` > that certificate. Download the `.provisionprofile`.
3. Save the notarization login once: `xcrun notarytool store-credentials "remyy-notary"` (Apple ID, team ID, app-specific password).

Each release: put the Developer ID profile next to the scripts and run `bash release_remyy_mac.sh`. It signs with the hardened runtime, sends the app to Apple, waits for approval, staples the result and writes `release/Remyy-<version>.zip`. Attach that file to the GitHub Release.

Keep the Apple Development profile for installs on your own Mac. If both profiles sit in the folder, `install_remyy_native.sh` uses the first one it finds, so set `REMYY_PROFILE=/path/to/file.provisionprofile` to choose.

## Reminders, sports and self-check

- **Apple Reminders:** add, list and complete reminders by voice. macOS asks for permission the first time.
- **Sports scores:** live and recent scores for the big leagues (NBA, NFL, MLB, NHL, college, soccer, UFC, F1, golf, tennis) from ESPN's public scoreboard feed. It is unofficial and may change without notice.
- **Self-check:** the setup screen has a *Run self-check* button that tests your key, microphone, helper, Calendar, Reminders, news, sports and weather, and says what failed.

## Native Mac app (optional)

Instead of Chrome you can build Remyy as a real Mac app with its own window and Dock icon. It needs macOS 12 or newer and Apple's Command Line Tools (`xcode-select --install`).

```
bash install_remyy_native.sh
```

This compiles `remyy_mac.swift` and installs `~/Applications/Remyy.app`. An existing Chrome-based `Remyy.app` is kept as `Remyy (Chrome).app`. Run the script again after updating any Remyy file.

Differences from the Chrome version:
- The app keeps its own settings, so enter your Gemini key and settings once. Memories carry over (they live in `~/.remyy`).
- It uses Safari's web engine, which has no speech recognition of its own, so the app provides the "say Remyy" wake word through Apple's Speech framework (on-device when your Mac supports it). The wake listener always uses the system default microphone.
- macOS asks for microphone, camera, speech recognition, Calendar, Reminders and screen recording permission for "Remyy". Reinstalling can make it ask again.
- Quit with Cmd+Q. Full screen with Ctrl+Cmd+F.

## Update notice

Once a day the setup screen asks GitHub's public API for the latest release of this repository and shows a banner if it is newer than the version in `remyy.html` (`APP_VERSION`). Nothing is sent except that request. Maintainers: when you publish a new GitHub Release, tag it like `v1.2.0` and set `APP_VERSION` to match.
