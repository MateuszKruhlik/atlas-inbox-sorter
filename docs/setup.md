# <img src="atlas-inbox-sorter.png" width="52" height="52" align="middle" alt=""> Running Atlas Inbox Sorter

The [offline example](../README.md#try-the-stamp-album-example) is the quickest way to try the filing rules. The Mac app is for a library you’ve already organised. It learns from your examples. There are no pretrained personal weights in this repository.

## 1. Check the source

Run commands from the root of a fresh clone. Use Python 3.11 or newer on macOS or Linux. The example uses the standard library. The test suite also starts a short-lived HTTP server on loopback with a fake credential. Two video tests use Homebrew’s ffmpeg on a Mac and skip when it’s missing.

```sh
python3 --version
python3 -m examples.stamp_album
python3 -m unittest discover -s tests -q
```

The example uses invented post IDs and a text file as a stand-in for an existing video. It exercises matching, planning, filing, smart folder checks and a repeat run. It doesn’t test network access, image recognition or video playback.

## 2. Build the Mac app

I build on Apple silicon with the Xcode command line tools. The deployment target is macOS 14. The launcher expects Python 3.11+, ffmpeg and ffprobe under `/opt/homebrew/bin`. The app uses the Atlas installation in `/Applications`, its local MCP server and its installed SigLIP2 image model.

```sh
build_dir="$(mktemp -d)"
python3 -m atlas_inbox.build "$build_dir"
bundle="$build_dir/Atlas Inbox Sorter.app"
codesign --verify --deep --strict "$bundle"
```

This compiles Swift and packages the Python runtime code with the [sample taxonomy](../config/taxonomy.json). It does not install or launch the app. A local ad hoc signature is enough for this build check. The bundle has no distribution signature, bundled interpreter, personal icon, weights or library connection. Use `--icon` with your own square PNG if you want to supply artwork.

**Stop here to inspect the project without accessing a library.** The following steps are optional. Start with a separate test library whose contents you can restore.

## 3. Prepare one library

Use a fresh private directory outside the clone. Keep the same terminal open for the remaining commands.

```sh
work="$(mktemp -d "$HOME/AtlasSorter.XXXXXXXX")"
cp config/taxonomy.json "$work/settings.json"
```

Edit your copy of the settings to match your test library. The sorter expects four distinct collections. Keep the actual system Inbox as the input. The other roles are visual references, learning material and items for review.

You can rename the views or start with a subset. Keep at least one view. For each one, create a smart folder in Atlas that matches **all three** rules.

| Field | Rule | Example for Motion |
| --- | --- | --- |
| Collection | Is in | References |
| Tag | Contains | `motion` |
| Type | Is not | Link |

Leave the tag identifiers in English. The visual classifier knows the [labels in the code](../atlas_inbox/classifier.py). Adding a word to the configuration alone won’t teach it a new concept. File and tag a representative set of images and clips first. Check that their thumbnails are available locally.

Open the intended library, enable its local MCP server and set `library` below to its exact absolute path. The default endpoint is `http://127.0.0.1:50473/mcp`. The client reads Atlas’s token file locally. There’s no need to paste a token into this project.

```sh
library="/absolute/path/to/your/test-library"
profile="$work/profile"
python3 -m atlas_inbox.prepare --library "$library" --output "$profile" \
  --policy "$work/settings.json"
```

This step has read-only access to Atlas. It creates a private snapshot of the library, a copy of the taxonomy and a binding to the library path, name, collection IDs and folder rules. The command refuses to overwrite an existing profile. Keep the snapshot private. It contains notes, paths and source URLs.

## 4. Fit local weights

The Swift helper reads the compiled image model at `~/Library/Application Support/Atlas/Models/ViT-B-16-SigLIP2_image_8bit.mlmodelc`. If that file is missing or incompatible, stop here. This project does not download the model.

NumPy is only needed for fitting. The following commands install it into a disposable virtual environment. Fitting uses your local files, so the results will depend on the examples in your library.

```sh
python3 -m venv "$work/venv"
"$work/venv/bin/python" -m pip install 'numpy>=2,<3'
"$work/venv/bin/python" -m atlas_inbox.fit "$profile/snapshot.json" "$profile/model" \
  --helper "$bundle/Contents/MacOS/AtlasFeatures" --policy "$profile/taxonomy.json"
```

## 5. Install only if you intend to file items

This command checks the open library, builds a new bundle, installs it in `~/Applications` and puts a shortcut on the Desktop. It uses a separate settings and history directory under `~/Library/Application Support/Atlas Inbox Sorter`. It does not register a login item or a scheduled task.

```sh
python3 -m atlas_inbox.build "$(mktemp -d)" --install \
  --policy "$profile/taxonomy.json" --model "$profile/model" --binding "$profile/binding.json"
```

**Opening the configured app can change the library immediately.** It can import media, set source metadata on its new files, add tags and collection memberships and clear filed items from Inbox. There is no confirmation screen or bulk undo. The panel and reports are in Polish. **Wynik** opens the report and **Do przejrzenia** counts items needing a decision.

### What leaves the Mac

Image analysis, OCR and classification run locally. Resolving a saved link can send an HTTPS request to a public page, X’s public syndication service or a media host. Those services see the request. The downloader uses no browser session or Atlas credential. A page may expose only a preview, especially on Instagram and Pinterest. An incomplete result can still need review.

### If a run stops

The app records its progress locally and checks Atlas after each change. Open it again with the same library to resume. If an item has changed, compare the report with the current item before trying again. Don’t delete the active run to get past a conflict.

The shortcut and app can be removed separately. Removing them leaves the library and local history intact. Reports, snapshots, weights and cached frames can contain private information. Keep these out of issue reports and Git history.

[Back to the project](../README.md)
