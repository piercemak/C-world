# SeedSpace Roku build 23

## Using the remote

- **Sign-in** — QR and password sign-ins are saved on this Roku until the server expires or revokes the session. Press * on the profile picker to sign out on this device. Press OK to retry a failed connection.
- **Profiles** — Choose a portrait with Left or Right. For more than four profiles, use Up or Down to reach another row. OK opens the library. Browse → Switch profile lets Back return to the prior library before choosing someone else.
- **Library** — OK opens details. Play starts the highlighted title. Up from a top card reaches the numbered rail when there are multiple pages. Left and Right move between numbers, OK jumps, and Down returns to the grid. Up again reaches All titles, Movies, Shows, Search and Browse. The first and last numbers stay available around a moving window. Rewind and Fast-forward change pages from the grid.
- **Recently Watched** — Left at the start of page one or from All titles reaches the stacked thumbnails. OK opens the resume cards. Right returns to the grid. Back clears filters before returning to profiles.
- **Details** — Up from an episode reaches Seasons. OK opens the season list. Back cancels. Down returns to the episode row. Continue is offered on shows with saved progress.
- **Playback** — OK reveals controls. Move Left or Right to select an action, OK to press it. Play/Pause, Replay and the seek keys also work directly. Up reaches the timeline. Left or Right previews a time in 15-second steps. OK commits once, Back cancels, and Play commits and resumes. Back outside preview returns to details. Star opens settings.
- **Quality** — Supported HLS titles expose the server's Auto, Data Saver and available resolution choices beside Restart. Switching reopens the stream at the current position. Data Saver uses the server's restricted playlist. Roku still chooses the variant within that playlist. The Apple player’s throughput algorithm is specific to AVPlayer.
- **Skip and retry** — OK activates the focused skip card. Down on the outro card keeps watching. Failure moves focus to Try again. Back exits to details.

## Design and engineering notes

Focus moves between SceneGraph nodes. The player constructs its action order from available streams and adjacent episodes. The timeline owns focus during preview. A seek is deferred until confirmation so each repeated key does not initiate another network request. The controls use a common focus and press animation, with separate UI textures for the normal and selected states. The profile and episode components interpolate the grid's focus percentage. Card slots stay fixed. Only page changes move the grid horizontally.

The TV design follows MacDesktopSettings.swift, MacDesktopView.swift, MacPlatform.swift, LibraryPagination.jsx, desktopLibraryViews.css and browserPlayer.css. The browser's hover becomes remote focus. Video, audio tracks and captions use Roku's decoder. The timeline shows time, without frame thumbnails. The profile screen selects existing accounts. Profile editing, offline downloads, phone pairing and Apple-specific rendering effects are outside this build.

Roku references:
- [BrightScript style](https://developer.roku.com/dev/docs/brightscript-style-guide)
- [Key design principles](https://developer.roku.com/dev/docs/key-design-principles)
- [Remote buttons](https://developer.roku.com/dev/docs/remote-control-buttons)
- [Focus chain](https://developer.roku.com/dev/docs/ifsgnodefocus)
- [MarkupGrid](https://developer.roku.com/dev/docs/markupgrid)
- [SceneGraph animation](https://developer.roku.com/dev/docs/animation)
- [Video](https://developer.roku.com/dev/docs/video)

## Validation

From the Roku directory, with BrighterScript and the brs interpreter installed, run

```sh
bsc --no-project --create-package false --copy-to-staging false
python3 tests/layout.py
brs source/PlaybackRules.brs tests/player-rules.brs
brs components/PagedCatalogGrid.brs tests/grid-navigation.brs
brs components/MainScene.brs tests/episode-navigation.brs
brs source/PlaybackRules.brs components/SeedPlayer.brs tests/transport.brs
```

Check each test's success line. The interpreter does not implement the device's network Task nodes. Run make-controls.py using Pillow only when changing the bundled button textures. Use package-roku.sh for a fresh artwork build.

On a TV, verify focus remains legible over bright scenes, profile scrolling past the fourth profile, short last pages, rapid repeated keys, caption placement, quality changes when paused and playing, auto-skip cancellation, and recovery from a failed stream. Verify Back returns to the intended episode and grid position.
