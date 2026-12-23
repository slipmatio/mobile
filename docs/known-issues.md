# Known issues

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
