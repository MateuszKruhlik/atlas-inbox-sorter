# <img src="docs/atlas-inbox-sorter.png" width="80" height="80" align="middle" alt=""> Atlas Inbox Sorter

I built a small shortcut to sort my design references in Atlas for Mac. It finds the images and clips behind saved links, checks what I already have and keeps the original posts and descriptions.

I wanted to see how the stamps slid out from behind a little yellow cover. In **Motion**, I found three posts about that stamp album animation. All three pointed to a video I already had.

![Three saved posts still have their own notes. All three point to the same video, which appears once in Motion.](docs/one-clip.svg)

## How I look for a reference

I’m a product designer. When I sit down to work, I usually start with one of two questions.

| What am I designing? | What am I looking for? |
| --- | --- |
| Hardware · Mobile apps · Web apps · Websites | Typography · Layout · Motion |

A recording of a mobile interaction can show up in both **Mobile apps** and **Motion**. I can get to it either way. There’s still just one file.

[Why I kept all 43 tags and put seven views in the sidebar](docs/design.md)

## Try the stamp album example

You only need Python 3.11 or newer on macOS or Linux. Run this from the repository root.

```sh
python3 -m examples.stamp_album
```

This runs the sorter twice on a simulated library. It keeps all three links and descriptions, finds one clip in Motion and makes no changes on the second run.

The illustration and notes above are examples. The script uses invented posts and a text stand-in for the clip. It works offline without Atlas, a model or an account.

## Try the native preview on a Mac

I wanted to see what would happen to each link before I let the shortcut touch my library. The [SwiftUI preview](mac/Onboarding/README.md) lets you play the stamp animation and try twelve fictional cards. Give a category a name and, if it helps, describe what belongs there. I use “Parowanie urządzeń” to collect examples of how a phone connects to a device for the first time.

You can also preview suggestions from titles and tags in your own Atlas Inbox. This view is read-only. The preview is in Polish and runs on macOS 26 or later.

## On my Mac

I save things to Inbox and double-click the shortcut when I’m ready. The sorter can fetch media from public links. It reads images, text and video frames locally and sends uncertain items to **Needs review**. Nothing runs between clicks.

The Mac app is a personal prototype with a Polish interface. To use it with your own library, you’ll need to configure your folders and fit a local classifier on examples you’ve tagged. I’ve included a smaller sample [tag set](config/taxonomy.json). My library, weights and credentials are left out.

[Build and setup](docs/setup.md) · [What I tested](docs/design.md#what-i-checked) · [Next steps](TODO.md)

An independent project by Mateusz Kruhlik. I designed the workflow around my own library and used Codex to help build and test it.
