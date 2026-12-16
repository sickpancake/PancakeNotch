# Ear rules

The **ears** are the two spots that grow beside the closed notch (the Compact state). This page is the reference
for which module shows there and where. In the app and in Help they're called the "spots beside the notch":
**#1** is the first spot (left) and **#2** the second spot (right). Users read the plain-English version in Help,
under [What shows beside the notch](https://sickpancake.github.io/PancakeNotch/help/#beside-the-notch).

The logic lives in `EarAllocator`, `NotchViewModel.ears(layout:)`, `activityChanged()` and `moduleUnderPointer()`
(`Sources/NotchCore`), driven by each module's `isActive`, `waitsForYou`, `wantsFocus`, `earConfiguration`
(content and preferred spot) and `compactEars(layout:)`. Allocation chooses owners and sides without building
views; only the chosen owners build their views, and pointer targeting uses the same allocation rules. Tests:
`EarAllocatorTests` (the pre-refactor allocation across 576,240 combinations), `EarRenderingTests`,
`EarRulesTests`, `NotchModulesTests`, `FirstEarTests` and `SecondEarTests` (NotchCoreTests),
`NowPlayingEarTests`, `KeepAwakeEarTests`, and each module's own tests. If you change a rule, change this page, Help and the tests together.

## When the ears are out

1. The notch rests in Compact while **any module is active**; otherwise it's closed, plain black.
2. It's also Compact, whatever is active: after a click shrinks the open panel (it stays Compact until a click on
   the open panel, Esc or the shortcut closes it; a click on the shrunk notch opens it again), for ~1.5 s after a
   Shelf drop, and while a peek strip shows under the notch.
3. Switched-off modules never get an ear. A module's own "beside the notch" setting keeps it out of the ears too,
   except for the shrink after a click, which shows the module the open notch last showed anyway (ADR-0013's Shelf
   rule, applied to every module). While the notch hides (full screen, Mission Control), the ears hide too.

## When each module is active

| Module | Active while | Turned off by |
| --- | --- | --- |
| Now Playing | a song plays, or is paused until you switch to another module; it comes back when the notch opens on Now Playing or the song plays again | "Show album art and sound bars beside the notch" |
| Shelf | it holds 15 items or more ("!" at 20, full); also briefly after a drop | "Show the Shelf's count beside the notch" |
| Agents | a thread works or needs you, or finished, was stopped or failed and you haven't looked yet | no ear setting; switch Agents off or hide its tools |
| AI Usage | the followed limit is under 10% left ("When close", default), or always once there's a reading ("Always") | "Beside the closed notch": Never |
| Timer | any timer or the stopwatch runs, is paused, or is stopped but not reset; **always while Done** | "Beside the notch": Don't show (Done still shows) |
| Keep Awake | it keeps the Mac awake | turning Keep Awake off |
| Calendar | the next event starts within ten minutes, or a call started (up to five minutes ago) and you haven't joined or dismissed it; **it `waitsForYou` once started** | turning Calendar off |

## Who gets which ear

4. The candidates are the active modules (plus the brief after-drop Shelf), in the user's order from the Modules
   page. Modules with no ear content are skipped.
5. With no candidates, the module the open notch last showed appears, but only for the shrink after a click. A peek strip with nothing
   active shows no ears.
6. Normally the **top two by rank** take #1 and #2. Others wait and show once a spot frees up.
   **Waiting alerts come first:** a module that `waitsForYou` (an agent that needs you, a Timer showing Done) is
   chosen before every module that doesn't, whatever its rank. Ranking still orders them among themselves.
7. **Set spots:**
   - Keep Awake takes **#1** (`earConfiguration.placement == .first`), unless #2 is also claimed and another
     module waits for you:
     then the waiting one gets a spot first and Keep Awake waits.
   - The Timer takes **#2** on "Second spot" (the default) and always while Done
     (`earConfiguration.placement == .second`). On "By order" it ranks like any other module.
   - The after-drop Shelf count, when the Shelf isn't active on its own (under 15 items), borrows **#2**, but
     never from a waiting alert: a waiting Timer keeps #2, and the count shows once a spot is free.
   - Set spots are filled before ordinary activity, never before waiting alerts.
   - The other spot goes to the best-ranked other candidate. If two modules ask for #2, the better-ranked one
     gets it, and the other can still take #1 when Keep Awake doesn't and it outranks the remaining candidates.
     Keep Awake and the Timer together fill both spots unless something else waits for you.
8. **A module alone:** one with an extra view fills both ears (Now Playing: art in #1, sound bars in #2). A #2
   module (the Timer on "Second spot" or while Done) stays in #2 and leaves #1 empty. Any other module takes #1.
9. **Two showing:** each shows only its main view (Now Playing drops its sound bars).
10. **More than two:** a small **"+n"** count sits inside the ear with the displaced content, at its
    outer edge (the side most of the waiting candidates wanted; a tie goes to #1), and counts the modules
    that didn't fit. Nothing hangs below the notch: the module in that ear keeps the rest of the ear
    (`NotchLayout.compactEarContentWidth`). Pointing at the count opens Home — tabs-only navigation opens the best-ranked
    displaced module instead. The count only reports the overflow; the ranking rules above still pick
    the two spots exactly as before.
11. **Swap sides** flips left and right for everything, including a lone module's two views and the
    "+n" count's ear.

## Several timers

12. The Timer is one module however many timers run (up to 10): it takes one ear, by the rules above.
13. The ear shows **one timer**: a Done one first (the one that ended earliest), else the one ending
    soonest, else the paused one with least left. A small **"+n"** after the time counts the other
    timers. It sits inside the Timer's own ear, and is not the overflow count of rule 10. When the
    Timer's ear also shows that overflow count, the other timers are added to it instead, so the ear
    shows one "+n" (for example "+3" for two other timers and one hidden module), never two.
14. **Each Done is its own alert.** Every timer that ends rings, opens the notch (or shows the strip) and
    is announced once. Done timers queue: the ear and the Done card show the earliest, and stopping it shows
    the next. The Timer keeps `waitsForYou` and #2 while any timer is Done.

## Opening from the ears

12. Hovering (unless "Open on click only" is on) or clicking **any module's ear** opens it. Clicking anywhere
    on a peek strip opens its module (`moduleUnderPointer()`). If its time runs out while the pointer is over
    the strip, it stays visible until the pointer leaves, then closes after the usual close delay.
    Over the hardware notch in the middle it opens on the
    best-ranked module that `waitsForYou`, else Home if chosen in settings and available, else the best-ranked
    that `wantsFocus` (music actually playing, unless you moved on), else the module used last. With Last module,
    a remembered Now Playing page falls back to Home when paused or empty and Home is available.
    Home also opens with no modules; Tabs-only navigation keeps Home unavailable.
13. If you switch away from a song while it plays, Now Playing stops wanting focus (`hasYielded`) until you open it
    again or the music starts after a stop of 10 s or more; the short gap between songs doesn't count. Its ear
    still shows while a song plays.
14. Peek strips are separate: a strip never changes who holds a spot.
