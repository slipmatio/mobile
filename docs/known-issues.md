# Known issues

## A chat with more than 100 unread messages opens at the end

The app loads only the newest 100 messages, so it does not have the first unread one. The chat has
no "Unread messages" line, and reading does not lower the unread count until the user scrolls up to
the first unread message.

The fix has two parts:

1. **Load all the unread messages.** The branch `fix/chat-100-unread` does this with the
   `from_message_id` parameter of the API.
2. **Open the chat at the line.** With that branch, the first open on iOS still lands at the end:
   the list scrolls up a little and goes back several times. The cause is not known. The chat opens
   at the line if the app already has all the messages. Android is not tested.

To test the first open, delete the messages of the chat that the app has saved.

## Some old messages of an artist look like messages of a member

This affects only `/me` and Markdown messages from before the API stored whether the artist or the
member speaks. For these, the app compares the name on the message with the name of the artist, which
fails in two cases:

- The artist has a new name. The old messages look like messages of the member, and lead to the
  member's profile.
- The artist and the member have the same name. The member's own messages look like messages of the
  artist.

There is no fix, because the identity of these messages was never stored.

## Android

### An open row of the chat list can act on the wrong chat

If the first row is swiped open when another chat takes its place, the row stays open, and its
buttons act on the new chat. This happens when the pins change on another device. For the cause, see
"Android: a row that moves to the top of a list is not visible" in `learnings.md`.

### The chat list moves by one row when the pins change on another device

This happens when the second chat is the first visible one, and the user unpins the first chat on
another device.

### A chat shows old messages for a moment when it opens

The oldest loaded messages are visible for about 0.5 s in a debug build. Then the chat shows the
correct place.

## iOS

### A new message moves the list down in a short chat

In a chat with only a few messages, the list moves down by the height of the title bar. It stays
there until the user touches it.

### Message bubbles have empty space above very large text

This happens with the very large text sizes of the system.
