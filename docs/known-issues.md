# Known issues

## A chat with more than 100 unread messages opens at the end

The app loads only the newest 100 messages, so it does not have the first unread one. The chat has
no "Unread messages" line, and reading does not lower the unread count until the user scrolls up to
the first unread message.

Fix: load the history from `firstUnreadId` with the `from_message_id` parameter of the API.

## A message as the artist can go out under the user's own name

This happens when the user loses the right to post as the artist while the app is connected. The app
learns about it only when the chats load again. Until then, Slipmat accepts the message and posts it
under the user's own name.

Fix: the API must refuse a message as the artist from a user without the right.

## Some messages of an artist look like messages of a member

The API does not tell whether a `/me` or Markdown message is from the artist or from the member who
wrote it. The app compares the name on the message with the name of the artist, which fails in two
cases:

- The artist has a new name. The old messages look like messages of the member, and lead to the
  member's profile.
- The artist and the member have the same name. The member's own messages look like messages of the
  artist.

Fix: the API must send the identity with each message.

## Android

### The chat list scrolls when the pins change

- A chat that the user pins lands above the visible rows. The user must scroll up to see it.
- When the user unpins the first visible chat, the list scrolls down with it.

This also happens when the pins change on another device. For the cause, see "Android: a row that
moves to the top of a list is not visible" in `learnings.md`.

### A chat shows old messages for a moment when it opens

The oldest loaded messages are visible for about 0.5 s in a debug build. Then the chat shows the
correct place.

## iOS

### A new message moves the list down in a short chat

In a chat with only a few messages, the list moves down by the height of the title bar. It stays
there until the user touches it.

### Message bubbles have empty space above very large text

This happens with the very large text sizes of the system.
