# Things to verify

These checks are open. Delete an item when it passes. If it fails, fix it or move it to
[known issues](known-issues.md).

## iOS and Android

- [ ] **Song requests, on a real phone:** open the requests of an artist with thousands of songs.
      Scrolling and search do not stutter. Use a release build, because debug builds are slower.
- [ ] **Slash commands, as an admin of the channel:** every command in the list works.
- [ ] **Slash commands, as a normal member:** the list does not show the admin commands. If the user
      types one, a clear message shows and the draft stays.
- [ ] **Song card without link previews:** turn off "Show link previews" in the settings. A message
      with a song card shows the title of the song as a link.

## iOS

- [ ] **Notification permission after a new install:** open the settings before you send a message.
      "Notifications are off on this phone" shows, and a tap opens the permission dialog of the
      system.
- [ ] **"Sounds and banners", on a real phone:** the row opens the notification settings of Slipmat.
