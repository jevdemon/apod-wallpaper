# Changelog

## 1.2.0 (2026-12-06)

- New optional floating info window (`-InfoWindow`) showing the date, title, explanation with its links, and credits for the current picture. Click the caption bar to collapse or expand it (the ✕ collapses rather than closes; Exit is on the right-click menu), drag to move, stays at the bottom of the window stack like a desktop widget, remembers its position, right-click menu. `-Install -InfoWindow` opens it at every sign-in through a second scheduled task, **APOD Wallpaper Info Window**.
- Each run now writes `today.json` (details with links and credits) alongside `today.txt`; the info window reads it. If no photo is found in the last 14 days, it holds the video's description instead.
- The title is now read from the APOD block that holds the explanation, which works on both image and video days.
- `-Uninstall` removes both scheduled tasks.
- On video days, walks back through the APOD archive (up to 14 days) to the most recent photo, uses it as the wallpaper, and shows a popup naming today's video and the date being shown. The info window shows that day's details with a note linking to today's video. Previously the wallpaper was left unchanged.
- Rerun days now get the real APOD date (from the page's Date row or the archive listing) instead of the original article's date from its URL, so files and the info window show the right day.

## 1.1.0 (2026-10-29)

- On video days, shows an informational popup saying the wallpaper will stay the same, instead of skipping silently. Shares the once-per-day popup limit with failure alerts.

## 1.0.0 (2026-10-25)

Initial release.

- Scrapes today's picture from the new APOD page at `science.nasa.gov/apod`.
- Falls back to the APOD RSS feed if the page can't be parsed.
- Downloads the full-size original image when available.
- Validates downloads (must be an image, larger than 30 KB) so the site logo or an error page is never set as wallpaper.
- Skips video days and leaves the current wallpaper in place.
- Shows a popup (at most once per day) when the page layout changes or a run fails.
- `-Install` / `-Uninstall` manage a Task Scheduler task that runs daily and at logon.
