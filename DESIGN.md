---
version: alpha
name: Noble Liquid
description: Walking brewery teaser and taproom HUD. Warm tavern wood, brass gold, deep navy, Zilla Slab titles, Outfit controls.
colors:
  primary: "#1B3342"
  secondary: "#24506A"
  tertiary: "#F2CF7E"
  neutral: "#FBF5F0"
  ink: "#22303A"
  wood: "#8B5A3C"
  brass: "#F2CF7E"
  brass-hot: "#FFF4D2"
  navy: "#1B3342"
  slate: "#24506A"
  board: "#2F5F78"
  peach: "#F5B5A8"
  floor-shadow: "#101C24"
  cream: "#FBF5F0"
  on-primary: "#FBF5F0"
  on-tertiary: "#22303A"
typography:
  nameplate:
    fontFamily: Zilla Slab
    fontSize: 22px
    fontWeight: 700
    lineHeight: 1.15
    letterSpacing: 0.04em
  headline:
    fontFamily: Zilla Slab
    fontSize: 32px
    fontWeight: 700
    lineHeight: 1.15
  body:
    fontFamily: Outfit
    fontSize: 22px
    fontWeight: 560
    lineHeight: 1.38
  hud:
    fontFamily: Outfit
    fontSize: 20px
    fontWeight: 700
    lineHeight: 1.15
  button:
    fontFamily: Outfit
    fontSize: 20px
    fontWeight: 700
    lineHeight: 1.2
  hint:
    fontFamily: Outfit
    fontSize: 18px
    fontWeight: 700
    lineHeight: 1.2
rounded:
  sm: 8px
  md: 14px
  lg: 16px
  pill: 999px
  nameplate: 10px
spacing:
  xs: 6px
  sm: 10px
  md: 16px
  lg: 18px
  hud-inset: 12px
  hit: 48px
  hud-pill: 52px
motion:
  press:
    duration: 140ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  dialog:
    duration: 160ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  modal:
    duration: 180ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
  toast:
    duration: 160ms
    timingFunction: cubic-bezier(0.23, 1, 0.32, 1)
components:
  hud-objective:
    backgroundColor: "{colors.tertiary}"
    textColor: "{colors.on-tertiary}"
    typography: "{typography.hud}"
    rounded: "{rounded.pill}"
    padding: 10px
    height: 52px
  hud-full-game:
    backgroundColor: "{colors.secondary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.hud}"
    rounded: "{rounded.lg}"
    padding: 10px
    height: 52px
  dialog-box:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.sm}"
    padding: 18px
  dialog-action:
    backgroundColor: "{colors.tertiary}"
    textColor: "{colors.on-tertiary}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    height: 54px
  button-primary:
    backgroundColor: "{colors.tertiary}"
    textColor: "{colors.on-tertiary}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    height: 56px
  button-secondary:
    backgroundColor: "{colors.secondary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    height: 52px
  button-ghost:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.tertiary}"
    typography: "{typography.button}"
    rounded: "{rounded.md}"
    height: 48px
  touch-e:
    backgroundColor: "{colors.peach}"
    textColor: "{colors.ink}"
    rounded: 22px
    size: 84px
  touch-e-ready:
    backgroundColor: "{colors.tertiary}"
    textColor: "{colors.ink}"
    rounded: 22px
    size: 84px
  modal-card:
    backgroundColor: "{colors.secondary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.lg}"
    padding: 22px
  nameplate:
    backgroundColor: "{colors.brass}"
    textColor: "{colors.ink}"
    typography: "{typography.nameplate}"
    rounded: "{rounded.nameplate}"
  joystick:
    backgroundColor: "{colors.board}"
    textColor: "{colors.brass-hot}"
    size: 118px
  page:
    backgroundColor: "{colors.navy}"
    textColor: "{colors.neutral}"
  wood-ring:
    backgroundColor: "{colors.wood}"
    textColor: "{colors.cream}"
  modal-scrim:
    backgroundColor: "{colors.floor-shadow}"
    textColor: "{colors.cream}"
  slate-chip:
    backgroundColor: "{colors.slate}"
    textColor: "{colors.neutral}"
---

## Overview

Noble Liquid is a cozy brewery you run yourself. The web slice at noble.graffold.com is a three-floor corner building: cellar brewhouse, taproom, and upstairs stage. Craft brewing is the hero loop. Pizza and live music are supporting amplifiers. Day prep is untimed. Night service is a short rush of tilt-pours, with pies and amp tames boosting beer tips. The chrome around that floor should feel like a well-kept taproom sign, not a generic game overlay and not a SaaS landing page.

The material is warm tavern wood (`#8B5A3C`), brass and gold (`#F2CF7E`), cream (`#FBF5F0`), and deep navy/slate (`#1B3342`, `#24506A`). Titles and speaker nameplates use Zilla Slab. HUD, dialog body, and buttons use Outfit. Dialogs are tactile RPG panels: gold fill, wood outer ring, navy board, a nameplate sitting on the top edge.

This file is the durable source of truth for agents. Match these tokens and rules before inventing a new look. The hosted page chrome lives in `web/shell/noble.html`. Desktop game scenes are a separate surface; do not restyle them from this teaser pass unless a later brief says so.

## Colors

- **Primary / navy (`#1B3342`)**: Dialog board, page ground behind the canvas, ink-dark surfaces.
- **Secondary / slate (`#24506A`)**: Full Game pill, modal card, secondary actions.
- **Tertiary / brass (`#F2CF7E`)**: The single interaction accent. Objective pill, primary buttons, dialog border, ready E button.
- **Wood (`#8B5A3C`)**: Outer ring on pills, dialogs, and the modal. Structure, not decoration sprayed everywhere.
- **Neutral / cream (`#FBF5F0`)**: Body copy on navy and slate.
- **Ink (`#22303A`)**: Type on gold and peach.
- **Peach (`#F5B5A8`)**: Idle E button and mash Cool. Warm, secondary, never a second primary.
- **Board (`#2F5F78`)**: Joystick well, loading splash.
- **Brass-hot (`#FFF4D2`)**: Ready-state ring only.

Gold is the only CTA color. Peach is idle/cool. Slate is chrome. Do not introduce purple, teal-on-white, or a second accent.

## Typography

Zilla Slab Bold is for the brewery voice: modal title and the RPG nameplate (`BREWERY`, `GRAIN SCALE`). Outfit is for everything a thumb hits or a player reads at a glance.

Nameplates stay uppercase with a little tracking. That is a tavern sign, not an eyebrow label. Do not add tracked-capital labels anywhere else.

Keep dialog body at 22px on phones and 26px on wide screens. HUD pills stay 20px / 22px. Never drop interactive labels under 18px. Optical centering beats mathematical centering: Zilla Slab sits a pixel high in the nameplate (`padding: 8px 14px 7px`).

Use `-webkit-font-smoothing: antialiased` and `text-rendering: geometricPrecision` on the overlay. Objective copy such as `1/4 · Grain Scale` stays on one line.

## Layout

Mobile first. The walking floor is the product. HUD sits in the top safe area: objective left, Full Game right, both the same 52px height, vertically centered type, `box-sizing: border-box`.

The objective pill failed that test when it was a `div` with `content-box` sizing: `min-height: 52px` plus 12px padding became 76px, and the label sat high with empty gold underneath. Every overlay control uses `border-box`, flex centering, and nowrap on HUD labels. The room pill sits with the objective and Full Game chips and may wrap onto a second HUD line on a narrow phone.

Touch targets are at least 48×48px. HUD pills and modal buttons are 52–56px. The A button is 88px, B is 68px, and 1/2 are 52×48 pills. The stick is 118px.

Honor `env(safe-area-inset-top/right/bottom/left)` on HUD, dialog, stick, E, modal padding, and toasts. `viewport-fit=cover` is already on the shell.

Dialog sits above the stick and A/B cluster on phones (`bottom: 196px + safe-area`). On screens 820px and wider, the dialog centers at `min(760px, 100% - 48px)`, the HTML touch layer hides, and a quiet key-hint chip under the HUD reads `WASD · E/Space · Shift · 1 · 2`.

`user-select: none` on overlay chrome. `touch-action: manipulation` on buttons to stop iOS double-tap zoom. The stick keeps `touch-action: none`.

## Elevation & Depth

Depth comes from the double ring, not from drop shadows or glassmorphism.

- Objective pill: 3px wood ring, then 3px gold outer ring.
- Full Game: 3px gold ring on slate.
- Dialog and modal: 4px gold border, 4px wood outline.
- Modal scrim: `rgba(16, 28, 36, 0.62)`.

No purple glow, no frosted panels, no stacked cards. A ready E button may use a quiet brass halo. That halo is a state cue, not decoration.

## Shapes

Objective is a true pill. Full Game is a 16px rounded rect so the two HUD chips stay distinct. Buttons are 14px. Dialog board is 8px. Nameplate is 10px on the top corners only, sitting on the dialog like a brass plate.

Concentric rings share an inset: wood outside gold, gold outside navy. Do not invent new radii per screen.

## Motion & Micro-interaction

Press feedback is `transform: scale(0.97)` with a short ease-out, 120–160ms. Never `ease-in`. Never `transition: all`. Animate `transform` and `opacity` only.

RPG dialogs enter and leave with opacity plus a 6px rise. Desktop dialogs keep `translateX(-50%)` and add the 6px on Y. Exits are as short as entrances. `prefers-reduced-motion: reduce` cuts travel and looping pulses; opacity may still change.

The E button and stick give a press squash on pointer down. Ready E uses a slow, low-contrast brass pulse. Idle E stays peach and still.

Copy actions confirm in place (`Copied!`) and with a short toast. Restore the original label after about 1.6s. Keep the button width stable so the stack does not jump.

Keyboard confirms (E, Space, Enter) stay immediate. Do not animate those.

## Voice & Content Strategy

Talk like a brewer on the floor, not a product marketer.

- Short station lines: “Pale malt, still in the sack.”
- Actions are verbs: Let’s brew, Weigh Grain, Keep exploring.
- Full Game card: Mac, Windows, and Linux builds are on GitHub. Steam is coming soon.
- Copy confirmation is `Copied!`, not a longer rewritten sentence.

Do not invent reviews, player counts, or Steam dates. Do not add a newsletter, a gradient hero, or a second headline under the floor.

## Components

Overlay source: `web/shell/noble.html`.

- **HUD objective** → gold pill, ink type, wood/gold ring, one line, same height as Full Game.
- **Brew pill** → gold chip tracking the active brew, star grade, and keg stock.
- **Room pill** → slate chip, cream type, gold ring. Shows Cellar, Taproom, or Stage.
- **Full Game** → slate chip, cream type, gold ring. Opens the download card.
- **RPG dialog** → nameplate + navy board. One primary action. Hint “Tap A or press E” is supporting, not a second CTA. Mash uses Cool (peach) and Heat (gold). A 48px Hide/Show control collapses the board to a speaker pill so the floor stays walkable.
- **Touch stick** → translucent board well, gold ring, gold knob. Pressed state darkens the well slightly.
- **A button** → big brass/crimson circle. Primary action: stations, warp doors, pour/mash/pizza/amp, dialog advance.
- **B button** → offset diagonal circle. Drop-traps, kick a loose keg, or dash.
- **1 / 2 pills** → compact Nintendo-style quick actions. 1 checks the batch or toggles dialog. 2 opens doors in Day Prep, or rings a house encore / keg kick at night.
- **Desktop keys** → WASD and arrows move. E, Space, or J is A. Shift, K, or Q is B. 1 and 2 match the pills.
- **Get the Full Game modal** → one primary CTA (`Mac / Windows / Linux downloads`). Secondary actions: Copy install command, Homebrew cask, GitHub repo. Steam is a quiet status line, not a sixth matching button. Keep exploring dismisses.
- **Toast** → small gold chip, `Copied!`, above the home indicator.

Every button has `:focus-visible`. Hover styles apply only under `(hover: hover) and (pointer: fine)`.

## Do's and Don'ts

**Do**

- Keep the tavern palette, Zilla Slab nameplates, and Outfit controls.
- Match HUD chip heights and center labels optically.
- Give every press a 0.97 scale and a 140ms ease-out.
- Respect reduced motion, safe areas, 48px hits, and `touch-action: manipulation`.
- Keep one primary CTA on the Full Game card.
- Verify the walking floor, station dialog, and Full Game card at 390×844 and 1280×720.

**Don't**

- Do not restyle this teaser as Inter, purple gradients, glass cards, or a marketing landing page.
- Do not give six modal actions the same gold/peach weight.
- Do not leave `div` HUD chips on `content-box` with a `min-height` that inflates padding.
- Do not wrap `1/4 · Grain Scale` onto two lines.
- Do not use `transition: all`, `ease-in` entrances, or looping motion that ignores reduced-motion.
- Do not allow accidental text selection or iOS double-tap zoom on game chrome.
- Do not add emoji icons, tracked-capital eyebrows, or invented social proof.
- Do not change desktop brewery scenes or tests from a web-teaser design pass.
- Do not deploy noble.graffold.com from a design polish branch unless asked.
