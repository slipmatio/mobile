# Known issues

## A chat with more than 100 unread messages opens at the end

The app loads only the newest 100 messages, so it does not have the first unread one. The chat has
no "Unread messages" line, and reading does not lower the unread count until the user scrolls up to
the first unread message.

Fix: load the history from `firstUnreadId` with the `from_message_id` parameter of the API.

## Android

### The chat list scrolls when the pins change

- A chat that the user pins lands above the visible rows. The user must scroll up to see it.
- When the user unpins the first visible chat, the list scrolls down with it.

This also happens when the pins change on another device. For the cause, see "Android: a row that
moves to the top of a list is not visible" in `learnings.md`.
