# <img src="../../docs/atlas-inbox-sorter.png" width="56" height="56" align="middle" alt=""> Atlas Preview for Mac

I start with a small question. If I save three posts about the same animation, can I play it once and still find all three notes?

The example has twelve fictional cards. The first ten fit into eight rows because three posts share one clip. Try adding Typography to the studio website. Then decide whether to leave two uncertain cards in Inbox or put them aside for review. The totals change before you commit to anything.

I made the examples around details I would save as a designer, like the markings on an amplifier dial, the first pairing of headphones and a type specimen. The four fictional [photo assets](Artwork/Photos) were generated with ImageGen. The build renders the [editorial layouts](Artwork/EditorialStudies.swift), [two product interfaces](Artwork/InterfaceStudies.swift) and separate thumbnails locally. The examples contain no images from my Atlas library.

## Run locally

Use a Mac with macOS 26 or later, a current Swift toolchain and the macOS 26 SDK or newer. From the repository root, run the following commands.

```sh
bash mac/Onboarding/build.sh
open "build/Onboarding/Atlas Preview.app"
```

The build produces an ad hoc signed app for the Mac you build it on. The toolchain generates the original icon, poster and four-second video locally. The built app needs neither the developer tools nor Python, Homebrew, a trained model or an AI account. I tested it on one Apple silicon Mac. Distribution signing, notarization and testing on a second Mac are still open.

## Try a category of your own

1. Choose **Wypróbuj na 12 kartach**. The seven starting categories share one list. A checkmark enables suggestions for that category. Click a name or pencil to edit it.
2. Choose **Dodaj kategorię** and enter **Parowanie urządzeń** (device pairing). A name is enough. **Podpowiedz opis** previews a description. Choose **Użyj opisu** to use it or write your own. The form shows an example of a matching card as you type.
3. Choose **Dodaj**, then **Sprawdź 10 kart**. Open **Pierwsze połączenie**. It should now have a category. **Zmień** lets you add another category or correct the suggestion. A card can belong to several categories while keeping one file.
4. Try a more specific description. I use **Detale** with **Pokrętła głośności** to pick out volume knobs. The same card can stay in Hardware. **Do przejrzenia** is a review state for unresolved cards.

The initial example uses prepared assignments. A new or edited category is matched against short fictional captions. An optional description takes priority over the name, so it can narrow a broad category. Manual corrections take priority over new suggestions. Disabling a category hides it from pending cards. Turn it back on before confirming to see earlier choices again. Only visible assignments are filed. Cards already filed keep their assignments.

**Zacznij od nowa** resets the fictional cards and keeps your categories. The preview stores your settings and sample progress in this Mac’s local preferences. It can read the previous preview’s saved example. Text in an open, unsaved editor is temporary.

## Preview your Inbox

Open Atlas, enable its local MCP server and choose **Połącz z Atlasem**. The preview reads the library name, Inbox total, up to ten entries and available smart-folder names. It looks for a unique collection named Inbox. The server may return additional metadata when listing entries.

Choose **Pokaż propozycje** to match just the titles and tags on this Mac. **Kategorie** opens the same local list, even when the Inbox is empty. The preview never follows saved links, reads image pixels or plays a video from your library. It has no Atlas write commands. The response and suggested assignments stay in memory while this view is open. The live connection never resumes automatically.

## What happens if I describe a category in Polish?

Write **Pokrętła głośności** in the description field. The preview keeps those words. It can suggest **Volume knob** and skip **Volume slider**, even without a translation pack. It uses [a small bilingual vocabulary](CategoryLanguage.swift) of design concepts and looks for additional qualifiers. A description such as **Ikony baterii** should pick up **Battery icons** and skip **Weather icons**.

For an unfamiliar phrase, the matcher can also use a temporary translation of the category description, or its name if the description is empty. This path requires installed Polish and English translation languages on the Mac. It asks the system translator only about category text. It never gives it the card titles, tags or images. There is no automatic language download. If translation is unavailable, the original text still works for local keyword matching. Unknown terms or complex conditions can produce no suggestions.

## Where the suggestions come from

- **Descriptions.** After a click, [the description helper](Matching.swift) can ask Apple’s on-device Foundation Models framework for Polish wording when a compatible model and language are available. It receives only the category name. Otherwise the app looks up a short description in a built-in list. If several topics fit, an installed Polish Natural Language embedding can rank those options. You can dismiss any suggestion. Unknown names can be left without a description.
- **Card matching.** [The local matcher](LocalSuggestions.swift) looks for Polish and English topic cues and shared words, allowing some changes in word endings. It can miss synonyms or match a broad term too generously. It does not interpret complex rules such as exclusions. The app does not download model weights, require an API key or use Astra.
- **Filing.** Only the offline example simulates filing. The separate [personal shortcut](../../docs/setup.md) has its own classifier and configuration and can change a configured library. Editing preview categories does not reconfigure that shortcut.

## Check the preview

```sh
set -e
bash mac/Onboarding/Tests/check.sh
out="$(mktemp -d)"
BUILD_DIR="$out" bash mac/Onboarding/build.sh --proof
"$out/Atlas Proof.app/Contents/MacOS/AtlasPreview" --playback
```

The checks cover the batch boundary, filing, manual corrections, preference migration, local text suggestions and synthetic MCP responses. The playback check exercises the AppKit player with the packaged video. For optional window snapshots on a Mac that already permits screen capture, create a directory and pass its absolute path as the only argument to the proof executable. The screenshots use fictional data. No proof controls ship in Atlas Preview.
