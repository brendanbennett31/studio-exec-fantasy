# Design guardrails

Rules for any visual change, and especially for the planned aesthetic overhaul. Each rule comes
from something the November 2026 audit found on the live site, or from the "looks vibecoded"
checklist Brendan shared. Read this before restyling a page, and check your work against it before
asking to ship.

## Readability

- **Text size:** never below 12px. Body text is 14–15px on phones, labels 12–13px. The audit found
  about 70% of league-page text at 9–12px.
- **Contrast:** at least 4.5:1 for small text against its own background. Muted grey no darker
  than `#9a9ab0`, dim grey no darker than `#80809a` on the `#08080d` / `#111119` surfaces. No light
  font weights (300) for body copy on dark backgrounds.
- **Zoom:** never set `user-scalable=no` or `maximum-scale` in the viewport meta.
- **Charts:** axis and label text must be at least 11px *as rendered*. A 700-unit-wide SVG scaled
  down to a 320px phone shrinks its text by more than half. Size chart text in screen pixels, or
  draw a narrower chart on small screens.
- **Money:** always `$12M` / `$1.2B` through the shared formatter, never `$2473M` or `$18.0M`.

## Phone first

- **Touch targets:** at least 44px tall for anything you can tap (tabs, back links, toggles).
- **First screen:** the content people came for (standings, their films) must be visible without
  scrolling. Headers, logos and stat tiles get one compact band, not half the screen.
- **Navigation:** no tab bar that scrolls off the screen edge with no hint. On phones, use a bottom
  tab bar with at most 5 items, and put the rest under "More".
- **Tables:** never cut the main column (the film title) down to a few letters. Below ~600px,
  switch to stacked rows.
- **No hover-only information:** anything shown on hover (tooltips, details, "hover to explore")
  must also work with a tap. Copy says "tap", not "hover".
- **Test at 375px wide** before shipping any layout change.

## Motion

- **Visible by default:** content is visible at first paint. Never start a hero or a section at
  `opacity:0` and wait for a scroll observer or an animation delay to show it. A short fade from an
  already-readable state is fine.
- **Reduced motion:** respect `prefers-reduced-motion` (`REDUCED_MOTION` in league.html).
- **One moment, not many:** one deliberate animated moment per screen at most (the draft SOLD, the
  season kickoff). No scroll-reveal on every section.
- **No decorative cursor effects:** no particle fields that follow the mouse, cursor-following
  beams or parallax for decoration.

## Looks to avoid (they read as template / AI-generated)

- Purple-to-blue gradients, and gradient-filled headline text.
- A small pill or "eyebrow" badge above the hero headline.
- Three identical icon-and-blurb boxes in a row as the main "how it works". Show the real product
  (a real Standings card, a real film row) instead.
- Cards that gain a coloured border or glow bar on hover. A coloured stripe is fine when it carries
  meaning (a team's colour).
- Glassmorphism (frosted, blurred, translucent cards). Blur only where it does a job (a sticky
  header over scrolling content, a modal backdrop).
- Grain or noise texture laid over gradients.
- Stock icon sets used everywhere untouched (Lucide, Heroicons), and untouched component-kit looks
  (shadcn defaults).
- Trend font pairings (Space Grotesk + Instrument Serif, serif italic accent words). Our identity
  is Bebas Neue for display plus monospace for numbers, like a box-office board. Build on it.
- Emoji as section markers or in headings.
- Buttons whose only hover feedback is fading out.

## Copy

- **No em dashes (—) in user-facing text.** Use a full stop, a comma, a colon or parentheses. (Code
  comments can keep them.)
- **Plain and friendly:** no buzzwords ("seamless", "elevate", "unleash", "next-level"). Say what the
  button does ("Place bid", then "Bid placed").
- **Wording:** "admin", never "commissioner".
- **Proofread headings:** the landing page shipped "HOW ROINTS ARE TALLIED".

## Consistency

- **One scale, written once as CSS variables:** spacing 4 / 8 / 12 / 16 / 24 / 32; radius 4 / 8 /
  12 (plus 999 for pills); type 12 / 13 / 15 / 18 / 24 / 34 (display sizes separate). The audit
  counted 111 padding values, 15 radii and 21 font sizes in league.html.
- **Colours come from tokens,** not hex literals inside inline styles. The red-carpet endgame theme
  must be a token swap, never CSS that matches inline style strings
  (`[style*="rgb(17, 17, 25)"]`).
- **One name per team on every tab:** the player name with their colour dot as the main label,
  the studio name as the secondary line, everywhere (Standings, Trends, Awards, By Price,
  Calendar).
- **One avatar:** the player's initials, the same on every page.

## Before asking to ship a visual change

1. Look at it at 375px and at desktop width, on a real phone if you can.
2. Check contrast of any new text colour (4.5:1).
3. Search the diff for `—`, `user-scalable`, `opacity:0`, `fontSize:9`/`10`/`11`, and new hex
   literals.
4. Read the copy out loud once.
