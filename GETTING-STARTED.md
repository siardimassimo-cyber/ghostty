# Getting Started with Ghostty Sidenav

1. **Build:** run `zig build -Doptimize=ReleaseFast` from the repo root (needs Zig and Xcode).
   The app lands in `macos/build/ReleaseLocal/Ghostty.app`.

2. **Install:** `ditto macos/build/ReleaseLocal/Ghostty.app "/Applications/Ghostty Sidenav.app"`.
   Delete any old copy first; the new name keeps upstream `Ghostty.app` intact.

3. **Hook up Claude Code:** choose Ghostty Sidenav > Install Claude Code Hooks.
   This adds the status hooks to `~/.claude/settings.json`.

4. **Use it:** run `claude` in a Ghostty Sidenav tab (restart running sessions).
   The tab's dot turns yellow (idle), green (running) or red (needs you).

5. **Toggle the sidenav:** press `Cmd+B` or use View > Toggle Sidenav.
   If you move the app, repeat step 3 to update the hook path.
