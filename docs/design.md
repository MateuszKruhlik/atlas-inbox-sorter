# <img src="atlas-inbox-sorter.png" width="52" height="52" align="middle" alt=""> What I wanted to find again

At one point I thought I had a thumbnail problem. A few cards in Motion showed me the text of a post. I wanted to play the clip I’d saved it for.

Then I checked every link in my library. **95 of the 99 links already had thumbnails.** The four without a thumbnail were outside my visual references.

Even with perfect covers, I’d still have three posts in Motion for one stamp animation.

## What belongs in the sidebar?

I had tags for components, flows, full pages, platforms and interface states. All of those can describe a single reference. When I’m working on how a screen changes, “full page” tells me very little about where to start looking.

I kept the 43 tags I had and collapsed the tag list. I put seven smart folders in the sidebar, in this order.

| The question in my head | Where I start |
| --- | --- |
| What am I designing? | Hardware, Mobile apps, Web apps, Websites |
| What am I looking for? | Typography, Layout, Motion |

Say I’m designing a companion app for a physical device. I might start in Hardware to see how other products communicate a change of state. Then I’ll open Motion to look for an interaction that could work on the phone. For that second question, a useful example could come from almost any product.

All seven folders use the same rule. Show me files from References with the right tag. Leave the links out of the grid.

## Three links were worth keeping

Three posts pointed to the same video. Each had its own source and description. I wanted to keep all three, and I only wanted to see the animation once.

So the sorter checks each attachment separately. If I’ve already saved two images from a carousel of three, it can pick up the missing image and leave the other two alone.

A video also has to earn its place in Motion. The sorter checks a few frames, including the last one, for visible change. It combines that with visual cues and any description. For a long design talk I want to watch later, a link in Learning and tools is usually enough.

[Run the three-link example](../README.md#try-the-stamp-album-example) · [Read the attachment matching code](../atlas_inbox/planning.py)

## Why I picked a shortcut

I considered checking Inbox every minute, then once a day. I realised I was happy to double-click an icon on my desktop. It also gives me a clear boundary for each run. If I save another reference while the sorter is busy, it waits for my next click.

I care more about keeping a useful note than getting every item into the right folder on the first attempt. Unknown tags stay put. If the evidence is weak, I get a short list to look through. If I edit an item while it’s being processed, the sorter pauses on a conflict.

## What I checked

I used my own library to work out the rules. These observations come from the original Mac tool and the cleanup that preceded it. The offline example in this repository uses invented data.

Of the 99 links I checked, 38 had matching media already. Another 24 supplied 30 missing files. I kept 36 long educational recordings and one finished broadcast as links.

To check the shortcut, I replayed those same 99 links against a simulated Atlas server using saved responses from the source sites. It recovered the same 22 videos and 8 images as the earlier cleanup. The file hashes matched. The source cards and their descriptions were intact. A second run made no changes.

## What it misses

In a separate replay of 89 previously reviewed files, the sorter suggested 159 tags. Of those, 133 matched earlier decisions. It picked up only 8 of 24 Typography examples and 14 of 44 Layout examples. I adjusted the rules using these examples, so these numbers tell me where to look for mistakes. They can’t predict how well it will sort somebody else’s library.

The awkward part is that the sorter can recognise a website and still miss the reason I saved it. If it was the type, I’ll have trouble finding it in Typography. That’s the first thing I want to check with a fresh batch.

[Back to the project](../README.md)
