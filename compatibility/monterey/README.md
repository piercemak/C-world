# SeedSpace for Monterey

This Intel-only Catalyst edition runs the SeedSpace desktop interface against the same backend. Its minimum system is macOS 12. The Monterey bundle and login keychain service have their own identifiers. Sign in with your existing account.

To build from the CWorld repository on the development Mac, run `bash compatibility/monterey/build.sh`. Xcode builds a temporary copy and applies the Monterey API fallbacks there. If an upstream edit conflicts with the patch, the build stops before packaging. The installer is written to `dist/monterey`. Install this updater-enabled edition once. Automatic checks use the signed Monterey feed. You can also choose **Check for Updates…** from the app menu. Catalyst releases build both editions from the same commit and version.

On the 2015 Mac, open the DMG and drag SeedSpace Monterey into Applications. For an ad-hoc signed download, use Finder’s Control-click → Open on first launch if needed. Verify sign-in, profile selection, browsing, playback of a familiar 1080p HLS episode, seeking, captions and progress after quitting and reopening. Check 4K and HDR separately because decoding depends on the hardware and source encoding.
