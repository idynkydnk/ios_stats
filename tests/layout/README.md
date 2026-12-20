# Native standings layout checks

Run **Check iPhone standings layout** on GitHub Actions. Browser, desktop, and
simulator interaction for this project must stay on a cloud computer; do not run
this UI workflow on the user's Mac.

The cloud job builds the actual application sources with an isolated test entry
point, then exercises the production `RankingTable`, section card, navigation
link, and vertical scroll container. It does not sign in, contact the live API,
or alter real game data. The test entry point is outside the production app
source directory and never ships in the app.

Coverage:

- 320-, 375-, and 390-point content widths on a real iOS simulator runtime.
- All seven standard and five accessibility text sizes at 375 points. The
  320- and 390-point cases cover default, XXXL, and accessibility sizes 1, 3, and 5.
- Long player names, ratings through 100.00, wins, losses, 100% win rates,
  and both positive and negative point differentials.
- Separate four-digit record cases at the default text size.
- A 402-point screen with both Today's Stats and Standings at the default
  text size. The test compares the visible height of the digits in screenshots
  with the player names so a full-size cell cannot hide shrunken text.
- At every standard text size, the player name and all six values share one table row
  under shared headings. Rating, W, L, and +/− are visible immediately.
  Horizontal scrolling reaches win percentage and total games on narrow screens,
  without overlapping values or numbers wrapping onto a second line.
- Each of the six metrics must exist, retain its complete accessible value,
  and fit inside the viewport when scrolled into view. Only accessibility sizes use the stacked
  layout and vertical scrolling alone. Screenshots allow review of wrapping
  and truncation.

The generated Xcode project is temporary. Results and screenshots are retained
as workflow artifacts for seven days. This checks the native component with
controlled data; it does not replace testing authentication, live refresh, or
installation through TestFlight.

Verified October 9, 2026: [18-scenario cloud run](https://github.com/idynkydnk/ios_stats/actions/runs/38021837786)
passed, covering 180 metric visibility/value checks. A separate
[large-record run](https://github.com/idynkydnk/ios_stats/actions/runs/38021487957)
passed all 15 width/text-size combinations. Screenshots were inspected at the
smallest width, ordinary text, XXXL, and accessibility sizes, including size 5.
All metrics stayed within the content width; larger text used vertical wrapping.

Verified October 10, 2026: [compact-row cloud run](https://github.com/idynkydnk/ios_stats/actions/runs/38051815603)
passed all 18 scenarios and 180 metric checks. Normal text keeps all five
values on one row beneath each name at all three widths, including ratings of
100.00 and four-digit records. Larger text retains the adaptive wrapping layout.

October 11, 2026: Updated the checks for website-style table rows at normal
text size and the existing stacked layout at larger text sizes.

Verified October 11, 2026: All 18 scenarios were checked across two cloud runs.
The [full run](https://github.com/idynkydnk/ios_stats/actions/runs/38189082111)
completed the 15 ordinary-record width/text-size combinations, then stopped
because the large-record assertion did not allow VoiceOver's thousands separator
("1,234" versus "1234"). After correcting only that comparison, the
[large-record rerun](https://github.com/idynkydnk/ios_stats/actions/runs/38190283500)
passed the remaining three widths. The production layout was unchanged between
those runs. Normal-text screenshots show aligned table rows with horizontal
scrolling; larger text retains the stacked layout and vertical scrolling.

The workflow selects a current Xcode version and matches the production app's
concurrency settings. Its optional **large_records_only** input runs the three
large-record scenarios. The full suite covers 26 scenarios.

October 11, 2026: Today's stats now put point difference before win percentage,
and add total games after win percentage. The normal-text checks require rating,
wins, losses, and point difference inside the initial table viewport at all three
widths, including four-digit records. Win percentage and total games can require
horizontal scrolling. These updated UI checks still need a cloud run.
