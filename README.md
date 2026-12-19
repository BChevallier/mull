# mull

**mull logs what you watch, read and hear, and nudges you to engage with it a little more actively.**

You finish a podcast, a book, a film or an episode. You type its name, pick it from the results, and mull opens a quiet page with a rating and a line or two to write: what stayed with you, and how it connects to something you already know. Writing is never required. Over time you get an honest record of what you take in, and what you took from it.

A native app for Mac, iPhone and iPad, written in SwiftUI.

<p>
  <img src="docs/images/iphone-library.png" width="200" alt="The library: a shelf of covers by month, with the hours per medium">
  <img src="docs/images/iphone-entry.png" width="200" alt="A film's page: a rating, two takeaways and the connection question">
  <img src="docs/images/iphone-collections.png" width="200" alt="Collections: a podcast, a book series, an author and a series, each with its progress">
  <img src="docs/images/iphone-wall.png" width="200" alt="A podcast's wall: the episodes you logged lit, the others grey">
</p>

<sub>The screenshots use works in the public domain, with their old covers.</sub>

## What it does

- **Log in seconds.** One search box finds books (Open Library), podcast episodes (Apple Podcasts), films (Wikidata), series episodes (TVmaze), and articles or videos from a pasted link.
- **Reflect lightly.** A rating, a few takeaways and the connection question. Prompts can be changed per medium, and skipping is one tap. "Later" keeps an entry around for seven days, then lets it go.
- **Series, one episode at a time.** Pick a show and mull opens its episode list at the one after your last. You can also write about a whole show once you've finished it.
- **Collections.** Collect a podcast, a series, an author's books or a film series, and watch its wall light up as you log. "Want to" keeps what you mean to get to, and you can make lists of your own.
- **Library, Voices and Stats.** A cover shelf by month, everyone you read, hear and watch, and where your time went: hours per medium, with books and articles timed at your own reading speed.
- **Safari extension.** Log the page you're on and write your reflection in the popover.
- **Your writing stays yours.** Export to an Obsidian vault, Markdown, CSV or a complete backup at any time.

## Privacy

There is no account, no analytics, no AI, no notifications and no streaks. Your journal lives on your device.

The only things that leave it are lookups: the text you search for goes to Open Library, Apple (podcasts, books and film posters), TVmaze, Wikidata and Wikimedia Commons. A YouTube link you paste is looked up on YouTube for its title, channel and thumbnail. Requests identify the app by name and this repository, never you.

## Price

mull is **free until 31 January 2027**. From 1 February 2027 it costs **€5, once**, for iPhone and Mac together. If you download it before then, it's yours for free, updates included. No subscription, no ads, no account.

mull is open source: you're free to read the code, change it and build it yourself. The App Store price pays for putting it there.

## Status

Version 1.0.0 is in preparation for the App Store: one purchase for iPhone, iPad and Mac, with the Safari extension on the Mac. iCloud sync is off for now.

## Build it yourself

You need a Mac with Xcode 26 or later (the app targets macOS 26 and iOS 26) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate     # creates Mull.xcodeproj from project.yml
open Mull.xcodeproj   # run the "Mull" scheme
scripts/check.sh      # format, build Mac and iPhone, launch both, run all tests
```

Other scripts in `scripts/`:
- `relaunch.sh` rebuilds the Mac app, installs it in /Applications and reopens it.
- `run-iphone.sh` runs it in the iPhone simulator.
- `render.sh` renders screens to PNG without opening the app.

## How it's built

- **All behaviour lives in `JournalCore`,** a framework with no UI. The views only show what it returns. Everything mull does (logging, reflections, episodes, stats, exports, the Safari bridge) is reached through one `Journal` interface, and tested there with Swift Testing.
- **Lookups are tested against recorded answers.** Each source (Open Library, Apple, TVmaze, Wikidata) goes through an `HTTPTransport`, so tests replay recorded responses instead of hitting the network.
- **The data is SwiftData, ready for CloudKit.** Every attribute is optional or has a default, there are no unique constraints, and order is stored explicitly. A test checks every model against these rules.
- **Data people already have is never lost.** Changes to what's stored come with an upgrade test that opens a journal saved by an older version.
- **`StoreLocation` decides where the journal lives:** the shared App Group on Mac, so the app and the Safari extension read the same journal; the app container on iPhone for now; in memory for tests.
- **Changes are small and test-first.** Each one starts with a failing test, is built on its own branch and is merged through a small pull request.

## License

The code is licensed under the GNU General Public License v3.0: anything built from it must stay under the same license, with its source. See [LICENSE](LICENSE) and, for what it doesn't cover (the name, the icon, the fonts), [NOTICE.md](NOTICE.md).

## Trademarks

The name "mull" and the app icon are not covered by the license. Don't use them for your own or modified versions, so that copies can't pass as the original.

Apple, App Store, Apple Books, Apple Podcasts, iPad, iPhone, Mac, macOS and Safari are trademarks of Apple Inc., registered in the U.S. and other countries and regions. YouTube is a trademark of Google LLC. Open Library is a project of the Internet Archive; Wikidata and Wikimedia Commons are run by the Wikimedia Foundation; TVmaze and Obsidian are the names of their owners' services. These names are used only to say where mull's lookups and exports go. mull is not made, sponsored or endorsed by any of them.
