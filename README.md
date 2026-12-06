# APOD Wallpaper for Windows

<img width="1917" height="1072" alt="image" src="https://github.com/user-attachments/assets/9138a34d-b6c7-46d9-b272-47d45ea087fd" />

Sets your Windows desktop wallpaper to NASA's [Astronomy Picture of the Day](https://science.nasa.gov/apod/) every morning. It's one PowerShell script with no installer, no API key, and no tray app.

## Why this exists

In 2026, APOD moved from `apod.nasa.gov` to `science.nasa.gov/apod`. Many long-running APOD wallpaper tools broke quietly:

- **Old scrapers** look for the original `apod.nasa.gov` page layout, find nothing, and fail without telling you.
- **Tools using the official API** (`api.nasa.gov/planetary/apod`) now receive the NASA Science site logo instead of the picture. Your wallpaper becomes a blurry NASA "meatball."

If your APOD wallpaper stopped updating, or turned into the NASA logo, this script is a drop-in replacement.

## How it works

- Reads today's APOD page at `science.nasa.gov/apod` and downloads the full-size image.
- If the page can't be parsed, it falls back to the official APOD RSS feed. The feed may lag a day or two, but it beats nothing.
- Every download is checked. It must be an actual image larger than 30 KB, so a logo or error page never becomes your wallpaper.
- On days when APOD is a video, it walks back through the [APOD archive](https://science.nasa.gov/apod/archive/) to the most recent day that has a photo (up to 14 days back), uses that as your wallpaper, and shows a popup saying today's APOD is a video and which date you're seeing instead. The info window shows that day's details, with a note and a link to today's video.
- If something breaks (site down, page layout changed again), you get a popup, at most once per day, with an option to open the log.
- Optionally, a small floating window shows the date, title, explanation (with its links), and credits for the current picture. See [Info window](#info-window).

## Requirements

- Windows 10 or 11
- Windows PowerShell 5.1 (built in) or PowerShell 7+

## Quick start

### 1. Download

Either clone the repo:

```powershell
git clone https://github.com/jevdemon/apod-wallpaper.git C:\APOD
```

Or download `Set-ApodWallpaper.ps1` from the [latest release](https://github.com/jevdemon/apod-wallpaper/releases) and save it somewhere permanent, such as `C:\APOD\`.

> **Keep it out of your Downloads folder.** The scheduled task points at the script's full path, so if you move or delete the file later, the task stops working.

### 2. Unblock the file

Windows marks files downloaded from the internet as untrusted (the "Mark of the Web"), and PowerShell may refuse to run them. Remove the mark with:

```powershell
Unblock-File C:\APOD\Set-ApodWallpaper.ps1
```

Alternatively, right-click the file → **Properties** → check **Unblock** → **OK**.

If you downloaded a ZIP, unblock the ZIP before extracting it, and every file inside inherits the unblocked state. Files from `git clone` aren't marked, so you can skip this step.

### 3. Test it

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -Verbose
```

Your wallpaper should change to today's APOD within a few seconds. You should see output like:

```
VERBOSE: Downloaded https://assets.science.nasa.gov/.../DarkMatter_KipacAmnh_1200.jpg (257 KB)
VERBOSE: Set wallpaper: 2026-10-25 'Dark Matter in a Simulated Universe' via science.nasa.gov/apod
```

You can also confirm the failure popup works:

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -TestAlert
```

> **Why `-ExecutionPolicy Bypass`?** Windows blocks unsigned scripts by default. `Bypass` applies only to that single command and doesn't change your system settings. If you'd rather allow local scripts permanently, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once.

### 4. Schedule it daily

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -Install
```

This creates a Task Scheduler task named **APOD Wallpaper** that runs:

- every day at 7:00 AM, and
- one minute after you sign in, so the network has time to connect.

If your PC was off or asleep at 7:00 AM, the task runs as soon as it can. The script also runs once right after installing, so you can see it work.

To pick a different time or picture style:

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -Install -At 6:30AM -Style Fit
```

You can see or edit the task in **Task Scheduler** (`taskschd.msc`) under **Task Scheduler Library**.

If `-Install` says *access denied*, run it once from an elevated PowerShell window (**Run as administrator**). The task itself still runs as your normal user.

### 5. (Optional) Turn on the info window

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -Install -InfoWindow
```

This does everything step 4 does, and also creates a second task, **APOD Wallpaper Info Window**, that opens the info window 30 seconds after you sign in. Add the same `-At` and `-Style` options you used in step 4. See [Info window](#info-window) for how it works.

### 6. Check your background setting

Go to **Settings → Personalization → Background** and make sure it's set to **Picture**. If it's on **Windows Spotlight** or **Slideshow**, Windows will override the script.

## Info window

A small, borderless, dark window that floats on your desktop and shows the current picture's details, similar to the info panel some older APOD tools had:

- **Date** and **title**. Click the title to open that day's APOD page.
- **Explanation**, with the same links as the APOD page. Click a link to open it in your browser.
- **Credit** line, with its links.
- On video days, a note that the wallpaper wasn't changed, with a link to watch the video.

How to use it:

- **Collapse or expand it:** click the "Astronomy Picture of the Day" caption bar (or the arrow). Collapsed, only the caption bar stays on your desktop.
- **✕** collapses it to the caption bar; it doesn't close it.
- **Move it:** drag the caption bar (or the date).
- **Right-click** anywhere on it for: Collapse/Expand, Open today's APOD page, Update wallpaper now, Open picture folder, and **Exit info window**, which closes it. If you installed it with `-InfoWindow`, it opens again at your next sign-in.

It has no taskbar button and doesn't appear in Alt+Tab. Like a desktop widget, it stays at the bottom of the window stack, below all your other windows, even after you click it. Minimize or move windows to see it. It remembers its position and collapsed state. If the saved position is off-screen (for example, after unplugging a monitor), it moves back to the top-right corner of your main screen.

It refreshes on its own within about 15 seconds after the daily run changes the wallpaper. Long explanations scroll inside the window.

To open it once without scheduling it:

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -InfoWindow
```

The command returns right away; the window runs in its own hidden Windows PowerShell process. Only one window opens, however many times you run it. To stop it from opening at sign-in, run `-Install` again without `-InfoWindow`.

The first time, the window says "No picture yet" until the script has run once with this version.

## Options

| Parameter    | Default  | Description |
|--------------|----------|-------------|
| `-Style`     | `Fill`   | How the picture fits your screen: `Fill`, `Fit`, `Stretch`, `Center`, or `Span` (multi-monitor). |
| `-At`        | `7:00AM` | Daily run time (used with `-Install`). |
| `-KeepDays`  | `30`     | Downloaded images older than this are deleted. |
| `-Install`   |          | Create or update the scheduled task, then run once. |
| `-InfoWindow` |         | Open the floating info window. With `-Install`, also open it at every sign-in. |
| `-Uninstall` |          | Remove the scheduled tasks. Downloaded images are kept. |
| `-TestAlert` |          | Show the failure popup once, to confirm it works. |
| `-Verbose`   |          | Print progress to the console. |

## Files

Everything the script creates lives in `%LOCALAPPDATA%\APODWallpaper`:

| File | Contents |
|------|----------|
| `apod-YYYY-MM-DD.jpg` | Downloaded pictures, pruned after `-KeepDays` |
| `today.txt` | Title, date, link, and explanation for the current picture |
| `today.json` | The same details, with links and credits, for the info window |
| `window.json` | Info window position and collapsed state |
| `apod.log` | One line per run. Check here first if something seems off |
| `last-alert.txt` | Date of the last popup (failure or video-day notice), used to limit popups to one per day of each kind |

## Troubleshooting

**The wallpaper didn't change.**
Open `%LOCALAPPDATA%\APODWallpaper\apod.log`. The last few lines will say what happened. Common causes:

- Today's APOD is a video and none of the last 14 days had a photo either. You'll get a popup saying so. (Normally on video days the most recent photo is used instead.)
- Your background is set to Spotlight or Slideshow (see step 5).
- The network wasn't up yet. The task retries at the next trigger.

**I got a popup saying the page layout changed.**
NASA probably restructured the APOD page again. The script will use the RSS feed in the meantime. Please [open an issue](https://github.com/jevdemon/apod-wallpaper/issues) and include the relevant lines from `apod.log`.

**A PowerShell window flashes briefly at 7:00 AM.**
That's a known Task Scheduler quirk with `-WindowStyle Hidden`. It's harmless.

**I moved the script.**
Run `-Install` again from the new location (add `-InfoWindow` if you use it). It updates the existing tasks.

**The info window doesn't appear.**
Check the end of `apod.log` for an "Info window" line. If it says it opened but you can't see it, it's probably behind your other windows (it always stays at the bottom); minimize them to check. It may also be collapsed to its thin caption bar. If you dragged it somewhere awkward, close it, delete `window.json`, and open it again to reset its position.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File C:\APOD\Set-ApodWallpaper.ps1 -Uninstall
```

This removes both scheduled tasks. If the info window is open, right-click it and choose **Exit info window**. Then delete the script and the `%LOCALAPPDATA%\APODWallpaper` folder if you no longer want the downloaded pictures.

## Credits

All pictures and explanations are from [Astronomy Picture of the Day](https://science.nasa.gov/apod/), run by Robert Nemiroff and Jerry Bonnell. Each image is credited to its own creator, and many are copyrighted. See [About APOD](https://science.nasa.gov/apod/apod-about/) for usage terms. This script downloads images only for personal desktop use.

This project isn't affiliated with or endorsed by NASA.

## License

[MIT](LICENSE)
