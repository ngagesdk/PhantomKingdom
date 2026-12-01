# Releasing on the App Store

Everything App Store Connect asks for, in the order it asks. Texts and
screenshots are in `fastlane/` (standard fastlane deliver layout, so
`fastlane deliver` can upload them; copying them by hand works as well).

## 0. Before you start

- Apple Developer Program membership (paid, yearly), as an individual or an
  organization. The seller name shown on the App Store is the account's
  legal name.
- Publish `PRIVACY.md` at a public URL; `fastlane/metadata/*/privacy_url.txt`
  points to its GitHub URL on `main`.
- Rights: the listing must not suggest the app contains or is the original
  game. Keep the "your own game card" wording and the disclaimer. App Review
  may ask how the app relates to Pocket Kingdom and its owner (guidelines
  5.2.1 and 5.2.2); answer that it is an independent reimplementation that
  ships no game data, and that the PhantomKingdom name and artwork are the
  project's own (CC0, see the main README).
- Do not put third-party trademarks (Pocket Kingdom, N-Gage, Nokia, SEGA)
  in the name, subtitle or keywords (guideline 2.3.7); the description may
  name them to explain what the app works with. The prepared texts follow
  this.
- Game Center is off for now (`PK_GAME_CENTER = NO`), and the screenshots
  and texts do not show or mention it. Skip section 6 until it is set up.

## 1. Identifiers (developer.apple.com > Certificates, Identifiers & Profiles)

| Field | Value |
|---|---|
| App ID | explicit, `de.ngagesdk.phantomkingdom` |
| Capabilities | Game Center |

Xcode's automatic signing creates this when you select your team on the
PhantomKingdom target (Signing & Capabilities) and build for a device.

## 2. Create the app (App Store Connect > Apps > +)

| Field | Value |
|---|---|
| Platform | iOS |
| Name (30) | `metadata/en-US/name.txt` (PhantomKingdom) |
| Primary language | English (U.S.) |
| Bundle ID | `de.ngagesdk.phantomkingdom` |
| SKU | `phantomkingdom-ios` (any unique text) |
| User access | Full access |

## 3. App Information

| Field | Value |
|---|---|
| Subtitle (30) | `metadata/en-US/subtitle.txt` |
| Category | Games; subcategories Strategy, Role Playing (`metadata/primary_*`) |
| Content rights | "Does your app contain, show, or access third-party content?" Yes: it accesses game files the user provides from their own copy; you hold the rights to everything shipped in the app |
| Age rating | see below |
| Privacy policy URL | `metadata/en-US/privacy_url.txt` |

Add German (de-DE) under the language menu with the files in
`metadata/de-DE/`; the screenshots are shared.

Age rating questionnaire (the final answers are yours; Apple calculates the
rating from them):

| Question | Answer |
|---|---|
| Cartoon or fantasy violence | Infrequent/Mild (fantasy battles between units, no blood) |
| Realistic violence, prolonged graphic or sadistic violence | None |
| Violent themes, guns or other weapons | None (fantasy units only) |
| Horror or fear themes, mature or suggestive themes | None |
| Profanity or crude humor | None |
| Sexual content or nudity | None |
| Alcohol, tobacco or drug use | None |
| Medical or wellness topics | None |
| Simulated gambling, contests, gambling | None / No |
| Unrestricted web access | No |
| Messaging and chat | Yes: N-Gage Arena has letters and chat between players on the PhantomLink server |
| User-generated content | Yes: kingdom names and letters are seen by other players |
| Advertising | No |
| Parental controls, age assurance | No |
| Shared location | No |

## 4. Pricing and Availability

Free. All countries or the ones you choose. If you distribute in the
European Union, App Store Connect asks for trader status under the Digital
Services Act; a trader's address and contact details are shown on the
product page.

## 5. App Privacy

Privacy policy URL as above. Data collection, matching
`PhantomKingdom/PrivacyInfo.xcprivacy`:

| Data type | Collected | Linked to the user | Tracking | Purpose |
|---|---|---|---|---|
| Identifiers > User ID (Arena user name, N-Gage ID) | Yes | Yes | No | App Functionality |
| User Content > Gameplay Content (kingdom and match data) | Yes | Yes | No | App Functionality |

Apple counts data as collected when it leaves the device and is kept by you
or your partners. If neither you nor a partner operates the default server
and you prefer "Data Not Collected", remove `NSPrivacyCollectedDataTypes`
from the privacy manifest too, so the two agree. Game Center data is
Apple's and is not declared. The imported game files stay on the device. Optional PhantomLink save sync
transmits the save and N-Gage ID to the server selected by the player; assess
the operator and retention when completing App Privacy.

## 6. Game Center (Features > Game Center), later

When Game Center should go live: set `PK_GAME_CENTER = YES` in the
project's build settings, render the screenshots again with
`python3 scripts/make-screens.py` (it shows the Game Center buttons
unless `--no-game-center` is given), add the feature to the description
and privacy policy, and set up App Store Connect:

Enable Game Center for the app version, then create the 18 achievements and
2 leaderboards listed in [../README.md](../README.md#game-center), with the
titles from `tools/achievements/achievements.txt` and images from
`tools/achievements/pk_achievements.py` (512 x 512 or 1024 x 1024 PNG).
Questing Hero and Arena Veteran report progress in tenths; Game Center needs
no extra setting for that. Leaderboards: Classic, Integer, High to Low,
"Best score". Add them to the version under "Game Center" before
submitting. Without these entries the achievements and leaderboard screens
stay empty and reports fail (the app logs the errors).

## 7. Version (iOS App, 1.5.0)

| Field | File |
|---|---|
| Screenshots, iPhone with Dynamic Island, medium display (required) | `screenshots/en-US/iphone63_*.png` (1206 x 2622) |
| Screenshots, iPhone with Dynamic Island, large display | `screenshots/en-US/iphone69_*.png` (1320 x 2868) |
| Screenshots, iPad 13-inch (required, the app runs on iPad) | `screenshots/en-US/ipad13_*.png` (2064 x 2752) |
| Promotional text (170) | `metadata/<lang>/promotional_text.txt` |
| Description (4000) | `metadata/<lang>/description.txt` |
| Keywords (100) | `metadata/<lang>/keywords.txt` |
| Support URL, marketing URL | `metadata/<lang>/support_url.txt`, `marketing_url.txt` |
| What's New | `metadata/<lang>/release_notes.txt` (not shown for the first version) |
| Copyright | `metadata/copyright.txt` |
| Build | see 8 |

The screenshots are HTML renders of the start screen (same texts, colours,
layout, `scripts/make-screens.py`), like the Android store screenshots.
Replace or add real captures, including the game itself, before
publishing: run the app in the iPhone 17 / iPhone Air and iPad Pro 13-inch
simulators and use File > Save Screen. Captures must have exactly the sizes
above and no transparency.

App Review Information:

| Field | Value |
|---|---|
| Sign-in required | No |
| Contact | `metadata/review_information/` (first name, last name, email); add a phone number in App Store Connect |
| Notes | `metadata/review_information/notes.txt` |

App Review cannot play without game data. The notes explain this; if
review asks for a demonstration, offer a screen recording of the game
running with your own data (attach it under App Review Information).

Version release: manually, after approval (recommended for the first
release).

## 8. Build and upload

1. Raise `CURRENT_PROJECT_VERSION` (build number, +1 for every upload) and,
   for a new version, `MARKETING_VERSION` in the project's build settings.
2. In Xcode: scheme PhantomKingdom, destination "Any iOS Device (arm64)",
   Product > Archive. The first build phase builds the engine with CMake.
3. Organizer > Distribute App > App Store Connect > Upload.
4. Encryption: the app declares `ITSAppUsesNonExemptEncryption = NO` in its
   Info.plist (it uses only the system's encryption, CommonCrypto for the
   save format), so no export compliance question comes up.
5. The build appears in TestFlight after processing. Test it there
   (internal testers need no review; external testers need a short beta
   review), then select it for the version in section 7.

## 9. Upload the texts and screenshots with fastlane (optional)

    cd ios
    fastlane deliver

`fastlane/Deliverfile` uploads `metadata/` and `screenshots/` without a
binary and without submitting. Sign in with an App Store Connect API key
(`--api_key_path`) or an Apple ID. The age rating, App Privacy, Game Center
and the review contact's phone number are set in App Store Connect.

## 10. Each update

1. Raise `CURRENT_PROJECT_VERSION` and `MARKETING_VERSION`, keeping
   `MARKETING_VERSION` in step with the Android `versionName` where the
   releases match.
2. Update `metadata/<lang>/release_notes.txt` (en-US and de-DE).
3. Archive, upload, select the build for a new version, submit.
