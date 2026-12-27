# Changelog

What's new in each release. The release pipeline copies a version's notes into the update window,
so write them for people using the app: short, plain, no code talk.

## Unreleased

- **Models at a glance in AI Usage.** One segmented bar replaces the list of models, with each model's name on its segment, or its share when the name doesn't fit. Point at any segment to see its model and share of your tokens.
- **Connect Apple Calendar.** Switch between Up Next, Timeline and Week right in the notch. Click an event to read its notes, open links or join a call. Add events to your Mac's calendars. The practice preview still uses samples.
- **Tooltips show in the notch.** Rest your pointer on a button or a Calendar event to see what it is.
- **Missed peeks wait under the open notch.** When a strip finishes while you're away, a small **While you were away** strip at the bottom of the next open notch loops through up to five recent ones; click one to open its module.
- **Liquid Glass is real glass now.** The open notch shows and bends what's behind it, with a bright edge, instead of looking like plain dark gray. Opening and closing a see-through notch no longer flashes sharp text through it.
- **Themes only change the notch.** The PancakeNotch window now stays Monochrome whichever theme you pick, and the Theme box is tidier.
- **PancakeNotch's data folder is private.** Shelf items, notes and usage history are readable only by your user account, including folders made by older versions.
- **Safer updates.** The update system includes Sparkle's latest security fixes.
- **Macs without a notch are in.** On an older MacBook or desktop Mac, PancakeNotch draws a slim virtual notch at the top center of the screen. Keep it there always, or choose On hover in Notch settings so it appears only when you touch the top edge.
- **Module right-click menus match the notch.** Right-click a module tab or Library tile for the same black PancakeNotch menu style as the Shelf, with arrow-key and VoiceOver support.
- **Track GitHub in the notch.** See pull requests waiting for your review, your own pull requests with checks and review state, and assigned or mentioned issues. GitHub uses the GitHub CLI's sign-in, starts off, and has Home widgets, settings, practice rows and a Learn lesson.
- **Find Homebrew's gh in a custom home folder.** The GitHub CLI is now found when Homebrew lives in `~/.homebrew`.
- **Focus GitHub on what needs you.** Choose which pull requests and issues appear, with clearer colors for review, fix, ready, waiting, draft and merged rows.
- **Clipboard on Home.** Add a Clipboard widget to Home to copy a recent text, link or image again in one click, pin it, or keep it on the Shelf.
- **Turn Home pages with ←/→.** On a multi-page Home, the left and right arrow keys move between pages before continuing on to the Library or modules.
- **Frosted looks cleaner.** One even fade on every page, clear card and panel edges, no more dark smudges around cards and text (Liquid Glass too), and grey labels are easier to read over bright windows, also in the Library with Liquid Glass.

## 0.8.0

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Themes: Frosted and Liquid Glass.** Under Notch › Theme, pick Frosted (matte black fading into a soft blur of what's behind) or Liquid Glass (macOS 26 or later; older Macs get Frosted) for the open notch and the PancakeNotch window. Monochrome stays the default, the closed notch stays black, and Reduce transparency or Increase contrast keeps everything solid.
- **Jump straight to a module.** Set a global shortcut for any active module under Keyboard settings. It opens the notch on that module, switches to it when another page is open, or closes the notch when you're already there.
- **Calendar (practice preview).** Try a countdown, meeting reminders and a sample agenda under **Modules** or **Learn**. Join marks a sample meeting as joined without opening a call. Calendar starts off and doesn't read your calendars.
- **Battery warnings in full screen.** Keep Awake's 20% and 10% plug-in strips can now appear briefly over full-screen apps, with a toggle under Keep Awake settings.
- **More at a glance beside the notch.** The timer ending soonest shows its name when it has one, timed Keep Awake sessions show rounded time left, and the **+n** count lists the hidden active modules so you can open one directly.
- **Long song titles scroll in Now Playing.** Overflowing track titles gently glide across the open player, Home widgets, and song peek strip instead of cutting off; Reduce Motion keeps them static.
- **Clipboard history is easier to reuse.** Search recent copies with ⌘F, move through matches with ↑/↓, press Return to copy, and Esc to clear. Right-click a copy to copy it again, pin it, keep it on the Shelf, AirDrop it, or open a copied link. Pinned copies stay after you quit; unpinned ones are still forgotten, and turning off Remember what I copy forgets pinned ones too.
- **Copy Shelf file paths with ⌥⌘C.** Select files in the Shelf and press ⌥⌘C to copy their paths, one per line.
- **See when Shelf items will auto-clear.** With auto-clear turned on, unpinned tiles show a small countdown badge in the corner (`2d`, `12h`, or `soon`); pinned items keep their pin mark instead.
- **Send a note to the Shelf.** In Notes, click Send to Shelf above a note, or right-click it in the list, to put a copy on the Shelf as a Markdown file named after its first line. Drag it into an email or chat, AirDrop it or convert it like any file, and click Undo to take it back off.
- **Home editing is quicker.** While editing Home, hold a dragged widget near the top or bottom edge of the notch (or the left or right edge in the Home editor) to turn pages. In the Home editor, double-click any widget tile to step through its sizes, with Undo support.
- **Open Settings from the menu bar.** Click the PancakeNotch menu bar icon and choose Settings… to jump straight to General settings.
- **Disconnecting asks once more.** Removing a usage hub or cloud account's key now takes a second click, and VoiceOver announces the confirmation. Linked CLIProxyAPI accounts in AI Usage have a two-click Disconnect too.

## 0.7.0

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Search the PancakeNotch window with ⌘K.** Click Search at the top of the sidebar, or press ⌘K, to find any setting, module, lesson or Help topic. Typos and other words work too, like "music" for Now Playing. Pick a result to go straight there, and the setting lights up for a moment. Your last few picks show first.
- **Home opens where you left it.** Reopening the notch shows the Home page you were last on, instead of always the first.
- **Module settings open in a sheet.** Choosing Settings for a module opens its controls in a focused sheet in the PancakeNotch window.
- **Number keys are easier to learn.** Rest the pointer on a tab to see its name and number key, like "Shelf — press 1". VoiceOver reads the key too.
- **Open Shelf files faster.** In the Shelf, double-click a file tile, or select files and press ⌘O, to open them in their default apps.
- **Notes are quicker to use.** Press ⌘N inside a note to start the next one, and click a note in the large Notes widget to open it.
- **Usage hubs in AI Usage.** Connect CLIProxyAPI or an HTTP quota source under AI Usage settings, and the accounts and quota windows it reports appear in the notch, with percent left and reset times when the hub reports them. Keys stay in your Keychain.
- **Grok Build cloud agents and Copilot sign-in in Agents.** Agents settings now has a Cloud accounts section: connect Devin, Grok Build (Cursor's cloud agents, renamed) and GitHub Copilot there, and their cloud agents show up next to your other agents. Grok Build and Copilot take a key you paste, kept in your Keychain; Copilot still works with the GitHub CLI too. The open Agents list has a Cloud accounts button that takes you there.
- **Control Devin cloud sessions from Agents.** A session paused for a reply or approval counts as stopped. Stop puts a running session to sleep, Archive archives a finished one in Devin and takes it off the list, and cleared sessions stay hidden until Devin starts working again. The Continue quick reply is gone; open the session in Devin to answer.
- **Cloud accounts explain themselves.** Rows show how many tasks the service lists, expired keys say to make a new one, GitHub token steps name the permission to tick (Agent tasks, under Repository permissions, Read-only), and key links open the page where the key is made. The GitHub CLI is found in more places, including MacPorts, Nix, mise and asdf.
- **Copied API keys stay out of the Shelf's clipboard history.** A Devin, Grok Build or GitHub key you copy to paste into Cloud accounts isn't kept.
- **Codex cloud is gone from Cloud accounts.** New versions of Codex no longer let other apps list your cloud tasks, so it couldn't work anymore. Codex running on your Mac still shows up in Agents as before.
- **Faster everywhere.** Keeping the notch open while music plays uses far less CPU and battery. AI Usage imports and scans, long notes, Agents widgets, Shelf clipboard images, PDF conversion setup, and GIF conversion all move faster.
- **Help is easier to browse.** The Help site now has a page for each topic, with search and breadcrumbs.
- **New favorites keep the notch steady.** Adding a favorite moves it up just below your other favorites without taking the first two places, so the modules beside the notch stay where they were.
- **Copy Version in About.** About now has a Copy Version button for bug reports and support.
- **Icons beside the notch have more room.** Status icons and counts stay readable when several modules are active.
- **Install from the ZIP.** Unzip PancakeNotch.zip and move PancakeNotch to Applications.
- **Fixes and polish.** Long video times fit in Now Playing, a paused timer keeps its ring colour, Notes highlights land in the right place with emoji and accented letters, Codex is found in your own Applications folder, closing the notch after typing returns typing to the app you were using, and ⌘/⇧ clicks on Shelf tiles no longer close the notch.

## 0.6.0

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **The Library: every module in one place.** Click the grid button next to Home, or swipe sideways on Home with two fingers, to see all your modules. Search by name or a word like "music" or "files", open one from Recently used, and click the star on a tile to give it a tab in the bar. A dashed tile is a module that's off: click it to turn it on.
- **A tidier bar.** Tabs sit closer together, and new installs start with five favorites, Agents included. A module without a tab shows its icon and name beside the camera while it's open.
- **A reminder to connect Devin.** When PancakeNotch finds Devin on your Mac, even if you install it later, it offers to connect it: once in a strip under the notch, in a Connect row at the top of Agents, and on a card in Overview and Modules. Not Now stops it for Devin only.
- **Timers shift colour as time runs out.** The ring and time beside the notch, in Home and on the Timer page now shade from white to yellow halfway through, orange at 30% left and red at 10% left.
- **Drop files right at the top edge.** Drag a file from Finder to the very top of the screen and the Shelf opens and stays open, without flickering. Choose **Allow Mission Control** in Shelf settings if you prefer the Mac’s top-edge gesture.
- **Agents rows keep their inset.** Resting the pointer on an agent no longer lets its hover fill reach the sides of the notch.

## 0.5.1

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Number keys switch modules.** Open the notch with your shortcut or a click, then press 1–9 to jump to the module with that number on the Modules page, or 0 to go to Home. Typing in a note or a search box still types the number.
- **Home and tabs stay visible.** If your favorite modules won't all fit in the open notch, Home and the current module's tab stay visible alongside the favorites that fit.
- **The extra-module count fits inside the notch.** When more modules are active than fit beside the camera, the +n count now sits inside the notch instead of hanging below it.
- **The timer turns amber in its last minute.** Under a minute left, the ring and time in the notch change from white to amber, so a short timer catches your eye before it ends.
- **Undo Home edits in the notch.** While editing Home in the notch, press ⌘Z to undo a change and ⇧⌘Z to redo it, or use the small undo button beside Done.
- **A reminder to plug in.** With Keep Awake on, a strip under the notch tells you when your battery reaches 20% and again at 10%. Turn it off with **Warn me to plug in** in Keep Awake's settings.
- **Fixed a note losing its last few characters.** Text typed in one fast burst — an expander, macro or dictation — now saves in full.

## 0.5.0

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Notes.** A new module for jotting things down for later, right in the notch: the first line is the title and it saves as you type. Pin the notes you need most, undo a delete, and sort by last edited, newest or oldest.
- **Find a note fast.** A search field sits above the Notes list: press ⌘F and type a few words. Only notes with all of them stay, pinned ones first, with the words highlighted. Use the arrows and Return to open a match, and Esc to clear. In Notes' settings, hide the field until you search, search titles only, or keep the search for next time.
- **Count as you write.** Notes shows live word and character counts for the whole note or just the text you select. Turn them off with **Show text counts** in Notes settings.
- **Text files become notes.** Drop a .txt or .md file on the Shelf (or on Notes) and it's kept as a note. In Notes' settings, choose All text to turn dropped text into notes too, or Off to keep everything on the Shelf.
- **Notes on Home and in Learn.** Small, medium and large Notes widgets for Home, and a short hands-on Notes lesson.
- **Run several named timers.** Use **New timer** to start another countdown without stopping the others. The notch shows the one ending soonest and how many others are running; each rings when it ends.
- **Devin in Agents.** Connect Devin (Devin CLI and the Devin app) under Agents settings, and its sessions show up in the notch next to Claude Code, Codex and Cursor: working, needs you or done, with what it's doing right now. Allow once or Deny the commands it wants to run, right from the notch.
- **Screenshots on the Shelf.** Turn on Catch new screenshots in Shelf settings and every new screenshot lands on the Shelf, with a short note under the notch, ready to drag into a chat, AirDrop or convert. It uses the folder your Mac saves screenshots to.
- **Clipboard history on the Shelf.** Turn on **Remember what I copy** in Shelf settings, then open **Clipboard** to reuse, pin, drag out or AirDrop recent copies. Passwords are skipped, and the history clears when PancakeNotch quits.
- **See what a finished agent changed.** When a local agent finishes, Agents shows its branch, how many files and lines changed, and its last commit, on its row, in the peek under the notch and on the Agents Home widget. Rest the pointer on it for Open in your editor, Terminal here and Copy summary. Only changes made while the agent works count, not edits you already had. PancakeNotch asks git when the agent starts and when it stops, on your Mac only.
- **Devin cloud sessions in Agents.** Sessions that run on Devin's servers now show up too, next to your local agents: working, needs you, done or stopped, with their pull request once there is one. Click one to open it in your browser. Connect with a Devin personal access token under Agents settings; it's kept in your Keychain and only sent to Devin. PancakeNotch asks Devin only while a session runs, or when you come back to your Mac.
- **Codex cloud and GitHub's coding agent in Agents.** Turn on Codex cloud or GitHub coding agent under Agents settings, and their cloud tasks show up next to your other agents: working, needs you, done or stopped, with the pull request once there is one. PancakeNotch uses the Codex CLI and the GitHub CLI you're already signed in to, and asks only while a task runs or when you come back to your Mac.
- **Pull request checks.** With GitHub coding agent on, a finished cloud agent's pull request shows whether its checks are running, passed or failed.
- **Quick replies to Devin.** A Devin cloud session waiting for your next message gets Continue and Stop right in the notch.
- **Reduce motion.** A new switch under General › Motion calms PancakeNotch down: fades instead of springs, slides and wiggles, and still sound bars, in the notch and the window. It's also on whenever Reduce motion is on for your whole Mac (Accessibility › Display), which PancakeNotch now follows everywhere, including the peek strip and Home's page scrolling.
- **Paste onto the Shelf.** Press ⌘V in the open Shelf to add what you copied: files, pictures, links and text, just like a drop. Or click **⌘V to paste** at the top of the Shelf. What you pasted is selected, so Delete takes it back off, and ⌘C copies selected items. Turn it off with **Paste with ⌘V** in Shelf settings.
- **Devin in AI Usage.** With Devin cloud connected, AI Usage gets a Devin account showing the ACUs your sessions used today, in 7 days and in 30 days, and the sessions that used the most.
- **Pin Shelf items.** Right-click an item on the Shelf and choose Pin, click the pin beside the back arrow when an item is open, or select it and press P. Pinned items stay at the front, show a small pin and are never cleared by themselves: not after a while, not after you drag them out, and not by Clear all unless you choose that in Shelf settings. Undo right after pinning, and Unpin All in Shelf settings.
- **See what didn't fit beside the notch.** A small **+n** shows how many active modules didn't fit. Open it to see Home, or go straight to a hidden module if you use tabs-only navigation.
- **Peek strips wait while you look.** Rest your pointer on a strip below the notch to keep it open. Click it to open its module.
- **One undo history for Home.** Undo a Home layout change from either the notch or the window editor, even if you made it in the other one.

## 0.4.0 — beta

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Home.** The Module Menu is now Home: your modules as widgets, all in the open notch at once. Pause a song, start a timer or turn Keep Awake on right there, or click a widget to open its module. There's also a clock, your battery and a number from Statistics.
- **Edit Home in the notch.** Press and hold a widget or gap to move, remove, resize or add widgets. Done, Esc or a click outside finishes; Edit beside Settings opens the full editor.
- **Make it yours.** A new Home page in the PancakeNotch window: drag widgets around (the others make room), pick small, medium or large, add pages (up to three), undo, or start from a ready-made layout. The window's first page is now called Overview.
- **Search for widgets.** A search bar under the Home editor's Widgets heading finds them by name or by a related word, like "music" for Now Playing or "files" for the Shelf. If a match belongs to a module that's off, it says so.
- **Pages when you need them.** The Home editor shows pages with widgets. Use + after the page tabs to add one (up to three); an emptied page disappears.
- **Open on Home.** A new Notch setting, When the notch opens, show, can start the notch on Home instead of the module you used last.
- **Paused music leaves room for Home.** With Last module, the notch opens on Home when your music is paused or nothing is playing. Playing music and things that need you still come first.
- **Learn Home.** A short hands-on lesson shows how Home works.
- **Hold anywhere below Home’s buttons to edit.** The bottom strip and side margins now work too, and holding a widget button won’t press it.
- **A quieter Home editor.** Widget badges, size controls and outlines fade away when its window is inactive, and return when you come back.
- **The whole remove badge works.** Clicking the edge of a widget's − badge removes it, instead of finishing editing.
- **Fixes.** AI Usage's account menu closes when you switch windows, including to the PancakeNotch window, so it no longer keeps the notch open, and Now Playing clears when you close the browser tab that was playing a video.

## 0.3.1 — beta

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Peek at an agent.** Rest the pointer on an agent in the Agents list and its row opens a little to show its whole name, everything it's doing, and the app it runs in (like "Claude Code in T3 Code"), before you click into it.
- **Listening and watching, kept apart.** Statistics has a new Media section with a Listening | Watching switch: your music, podcasts and audiobooks on one side, videos and streams (like YouTube or Twitch in your browser) on the other, each with time per day and its top songs or videos, artists or channels, and apps, side by side. Plays from before the update are sorted too, and apps show by name.
- **No more ads in your music.** Spotify ads no longer count as songs in Statistics.
- **What shows beside the notch.** A new Help section explains which modules get the two spots beside the notch and why, and the Modules page now shows where each one goes, including the Timer's second spot.

## 0.3.0 — beta

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Timer and Stopwatch.** A timer and a stopwatch with laps, like the ones on your phone, right in the notch. Start a quick time or set your own on the wheels; the time left shows beside the notch with a ring that drains. When it ends, a sound plays and the notch opens on Done (or, if you prefer, just a small strip slides out under it). It keeps time while your Mac sleeps or the app is closed.
- **Keep Awake.** Keep your Mac from falling asleep for 30 minutes to 4 hours, or until you stop it, right from the notch or the menu bar. It also turns on by itself while an AI agent works or the Shelf converts a file, and stops 2 minutes after. A coffee cup beside the notch shows it's on. By default the screen stays on (so it won't lock by itself); choose Can sleep to let it dim and lock while your Mac keeps working. It stops when the battery gets low and comes back on when you plug in; you can have it keep going instead.
- **Your AI limits, ready again.** AI Usage can briefly show the account, plan and limit that reset under the notch, with a small ring that fills back up. It is on by default, with a switch and a practice example in the module settings.
- **Convert files.** Drop files on the new Convert area while you drag them to the notch, and turn them into another format in one click: pictures to JPEG, PNG, HEIC, TIFF or PDF, PDFs to pictures or text, sound to M4A, WAV and more, videos to MP4, MOV, their sound or a short GIF, and text to PDF. Several pictures and PDFs can become one PDF. It stays light: anything too big for the memory limit says so instead.
- **The notch opens on what you point at.** Clicking or hovering a spot beside the notch, or a strip under it, opens that module. Something waiting for you, like an agent that needs an answer or a finished timer, comes first and always gets a spot beside the notch. If you switch away from the music, your choice stays put when the next song starts.
- **Open on click only.** A new setting in Notch makes the notch open only when you click it, not when the pointer passes over it.
- **Safer Allow.** Allow in the notch now only approves what it fully shows: commands appear whole, and file changes show a Review button with every changed line and where the file really is. PancakeNotch also reads media, agent and Shelf files more carefully.
- **Fixes.** A strip under the notch no longer brings up the last module you used beside it, the notch opens early for drags from Finder and the Dock, helpers stay under the right conversation, the Shelf works from the keyboard (arrow keys, Tab, choosing items to remove), Convert says honestly when the Shelf is full, AI Usage totals update when the day changes, and VoiceOver reads commands with their real line breaks.

## 0.2.0 — beta

**This is a beta.** PancakeNotch is still being tested, so expect bugs: some things may not work as they should yet. If something goes wrong, please report it on GitHub.

- **Agents.** Follow your Claude Code, Codex and Cursor conversations from the notch: working, needs you, done or stopped, with Allow once / Deny right in the notch when the whole request fits. Helpers sit in a dropdown under the conversation that started them, including helpers started from T3 Code.
- **AI Usage.** See how much of each plan's limits is left, plus tokens and their estimated API value for today, 7 days or 30 days. A small gauge beside the closed notch can show the account and limit you choose. Your history stays on your Mac.
- **Your agents, your way.** Name agents by their conversation title, your last message or the Git branch. Choose which tools show, how long finished agents stay, and whether to show helpers and what each agent is doing.
- **Try them safely.** New hands-on lessons with practice agents and accounts, plus Help for both.
- **Smoother everywhere.** Gentle fades on buttons and switches, numbers that roll instead of jumping, and many small alignment fixes.
- **Full screen.** The notch hides only while a video really fills the screen, and the top edge of the screen no longer makes it flicker.
- **Fixes.** Dragging from Finder opens the notch again, the notch closes properly when you leave while it opens, the Shelf keeps long names readable, and the app window is easier to find your way around.
- **Safer.** PancakeNotch reads other apps' files more carefully and keeps its own data private to your Mac account.

## 0.1.0 — first beta

- **The notch, put to work.** Hover the notch to open it; it closes when you move away.
- **Now Playing.** See and control what's playing in Music, Spotify or your browser, with album art and sound bars beside the notch.
- **Shelf.** Drop files, text and links on the notch to keep them handy, then drag them out, share them or AirDrop them.
- **Module Menu.** Switch between modules, pick favorites and choose which sit beside the notch.
- **Learn.** Short hands-on lessons, and a welcome that checks the notch and your music work on this Mac.
- **Statistics.** Your listening and notch use, plus the app's own memory and CPU, kept only on your Mac.
- **Help.** Quick fixes for common problems, right in the app.
- **Automatic updates.** PancakeNotch checks once a day and asks before installing.
