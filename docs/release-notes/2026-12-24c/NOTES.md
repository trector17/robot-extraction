# Scrapline playtest build: Dec 24 (third build): Wire board in the Plaza

Same download as before: `Scrapline-Windows.zip`, extract it, run `Scrapline.exe`.

## What's new

**A Wire board in the Plaza.** You can now read today's Scrapline Wire again whenever you like. The board hangs on the Plaza notice wall, just right of the Plaza Events board. Press **E** at the board and today's paper comes up in front of you, the same sheet the game shows the first time you arrive each day.

![The Wire board next to the Plaza Events board](https://raw.githubusercontent.com/trector17/robot-extraction/main/docs/release-notes/2026-12-24c/wire-board.jpg)

A lamp over the board shows the state: **amber** while today's edition is unread, **green** once you have read it. The strip under the paper says "NEW - E TO READ" or "READ - E TO READ AGAIN".

## What to expect

- The board is locked until the Wire is printing for you: after you register your pilot and finish your first raid. Before that the strip reads "PRINTING SOON".
- If a panel or close-up is open, the board asks you to put down what you are holding first.
- The paper still comes up on its own once a day. Reading it from the board does not change that.

## What to try first
1. Walk to the notice wall in the Plaza and look for the Wire board.
2. Press E to read today's paper, then press any key to put it down.
3. Check that the lamp turns green.

## Known issues
- The first start after a fresh install can take 35 to 45 seconds.
- Tests that ran: the Wire board, morning paper, sign, district art, hub and deploy (raid load) suites. The full suite was not run (small change in one area). We have not measured frame rate.
