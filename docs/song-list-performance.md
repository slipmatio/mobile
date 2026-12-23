# Song list performance

On an iPhone 16 Pro, the list of all songs in the requests does not scroll smoothly. This plan
makes it smooth for a collection of any size.

The causes come from reading the code. No profiler has confirmed them or their order.

## Goal

A release build on a real iPhone shows no hitches in Instruments during fast scrolling through
50,000 songs, while votes arrive.

Always measure a release build. Debug builds are not optimized.

## Causes

All paths are in `Sources/Slipmat/`.

1. **Each row is expensive to make.** SwiftUI builds and measures a new tree of views for each row
   that comes on screen. A row has up to two buttons, a cover with a clip shape and a border, an
   image task and a height that depends on its content (`SongRow.swift:38`, `SongRow.swift:202`). A
   row without a cover also draws a gradient, four circles and a symbol (`SongCover.swift:85`).
2. **The list updates during scrolling.** `StartPage` stores which shelves are on screen
   (`BrowseView.swift:42`). Each change runs its body again, with the list and the visible rows.
3. **Each vote updates all visible rows.** A vote from any listener replaces `openRequests`
   (`RequestRoom.swift:144`), which every row reads. It also runs the body of `StartPage` again,
   because the "Most wanted now" shelf reads `requests`.
4. **Covers load late.** A cover starts to load when its row appears, and the download stops when
   the row disappears (`RemotePhoto.swift:52`). Each loaded cover then changes its row again, with
   an animation.
5. **Rows repeat work.** `canRequest` filters all requests for each row (`RequestRoom.swift:167`).
   `Song.detail` (`Catalog.swift:30`) and the URL of the cover (`SongCover.swift:70`) are made again
   each time that a row is drawn.

Image decoding is not a cause. It runs away from the main thread.

## Fix

On iOS, use a `UITableView` in a `UIViewRepresentable` inside `AlphabetList`. This covers all songs,
the genre pages and the list of artists.

### Table

- Give all rows the same height with `rowHeight`, and set `estimatedRowHeight` to 0. Do not
  implement `heightForRowAt`, because the table then asks for the height of every row.
- Make each letter a section header with a fixed height. A jump to a letter is then a scroll to a
  section.
- Read each item by its number from `Catalog`. Do not use a diffable data source, which needs an ID
  for every row.

### Rows

- Reuse cells. A song cell has one image view, two labels and one button. Set their frames in
  `layoutSubviews`, without Auto Layout.
- Make the text of the second line when `Catalog` is built, which is not on the main thread.

### Covers

- Start downloads in `prefetchRowsAt`, before the rows are visible.
- Decode each cover in the background, at the exact size in pixels, with the round corners and the
  border in the image.
- Set the image on the cell without a layout change. First check that the cell still shows the same
  song.
- Keep the downloaded covers in a disk cache that is large enough for a whole collection.
- Draw one placeholder image for each color of `Theme.avatarColor`, and reuse it.

### Votes

- Store `canRequest`. Compute it only when the requests or the session change.
- After a vote, update only the visible cells whose `SongState` is different.

### Shelves

- Keep the SwiftUI shelves, and host them in the `tableHeaderView`.
- Show the letter index when the header is off screen. Use the scroll offset, not SwiftUI state that
  updates the list.

## Order of work

1. Profile a release build on a real iPhone, as the baseline.
2. Move `AlphabetList` to the table on iOS.
3. Add prefetching and the disk cache for covers.
4. Profile again and compare with the goal.
5. Move the songs of the artist page and the search results to the same table. They have lists of
   their own (`ArtistPage.swift:34`, `SearchResults.swift:36`).

Android keeps the SwiftUI list. Measure it separately.
