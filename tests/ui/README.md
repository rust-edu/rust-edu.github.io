# Browser checks of the site

Checks of the rendered pages in Chromium, with [Playwright for Python](https://playwright.dev/python/)
and pytest, and screenshots to compare a change by eye. They test what the site looks like and
how its theme button, its links and its layout behave. `make check` runs them after its checks of
the content and the build, and CI runs them in a job of their own, `make ci-ui`.

They need [uv](https://docs.astral.sh/uv/) and Docker. uv installs Python if none fits, and the
exact versions of `uv.lock` into `.venv` here. The checks start a preview of their own,
`make serve-ui`, at <http://127.0.0.1:1112>, and stop it when they are done, so a `make serve` at
port 1111 goes on as it is. `UI_PORT=…` picks another port, and `EDU_CMS=…` runs that `edu-cms`
instead of the image, as for `make serve`. A server that already answers at the port is used as
is, and `uv run pytest --base-url https://…` checks another server and starts none. The first
run, and the first after `uv.lock` changes, installs the packages and Playwright's Chromium.
The Docker build never sees this folder.

## Run them

From the root of the repository:

| Command | What it does |
| --- | --- |
| `make test-ui` | Runs the checks below, each in four variants: `light-desktop` and `dark-desktop` (1280×800), `light-mobile` and `dark-mobile` (a Pixel 7 at 390×844). |
| `make screenshots SHOTS_LABEL=before` | Saves full-page screenshots of the key pages into `screenshots/before/`. `SHOTS_LABEL` is `current` if not given. |

For a change of style: `make screenshots SHOTS_LABEL=before`, then the change, then
`make screenshots SHOTS_LABEL=after`, and compare the two folders. Each file is
`<page>-<desktop|mobile>-<light|dark>.png`.

In this folder, `uv run pytest test_contrast.py -k dark-desktop` runs one file in one variant,
`uv run pytest test_colors.py test_audit.py` the checks that need no browser, and
`uv run playwright show-trace test-results/…/trace.zip` replays a failed check, in the full
Chromium: after `make ci`, which installs only the headless shell, `uv run playwright install
chromium` adds it. A failed contrast
check also leaves its measurements in `test-results/…/contrast.json` or `hover.json`. The
`test-results/` is always this folder's, and each run empties it.

## What they check

The key pages are in `pages.py`: `/`, `/news/`, `/news/campus-tour/`, `/resources/`, `/workshop/`
and a missing page, which must answer 404, for the 404 template. The checks of colors also open
the 404 page from `/news/`, as its "Go back" button shows only then.

- `test_contrast.py`: in each page and variant, each element with visible text meets WCAG 2.x AA
  against what lies behind it: 4.5:1, or 3:1 for large text (24px, or 18.66px bold). The
  background is the element's and its ancestors', blended down to the first opaque one; a
  background image on the way makes it an estimate, which the report says. Text painted by a
  gradient (`background-clip: text`) counts at the gradient's weakest color. Closed menus are
  opened, and what they show is checked too. The drawings in buttons and links need 3:1, and so
  does each focus ring, reached by Tab, against what lies behind it; text that focus shows or
  recolors, such as the skip link and the 404 page's cards, meets AA, measured once the focus's
  transitions have ended. The same check runs again with the system's
  `prefers-contrast: more`, on the desktop in both themes. A failure lists each element with its
  selector, text, colors, ratio and the ratio it needs.
- `test_hover.py`: each link and button whose hover the stylesheet styles (the menu, the feeds'
  buttons, the theme button, the next steps of the home and 404 pages, the ways back, the rows of
  the news, the 404 page's cards and the footer's links), and each other link of the content,
  meets the same AA under the pointer. Each page must show the controls that `ON_PAGE` and
  `EVERY_PAGE` list, and each hovered control must give a measurement, so that a renamed class
  cannot take one out of the check unseen. Text that the stylesheet adds (`::before`,
  `::after`), such as the arrow of the 404 page's cards, is not text of the page, and neither
  check measures it.
- `test_theme.py`: the theme button switches `data-theme`, keeps the choice in `localStorage`
  across pages and a reload, names the next theme in its `aria-label` and `title`, swaps the logo
  and the sun and the moon, and works from the keyboard. The system's dark theme without
  `data-theme` gives the same `--color-*` tokens as `data-theme="dark"`, and `data-theme` wins
  over the system both ways. Without JavaScript the button stays hidden.
- `test_layout.py`: no horizontal scroll at 320px wide, nor with the browser's text at 200%
  (default font size 32px, so rem media queries grow too). The menu stays in view as a long page
  scrolls, the skip link shows on focus and leads below the header, and the menu's links show a
  focus outline from the keyboard.
- `test_back_links.py`: the 404 page's "Go back" button is hidden when the page is opened
  directly, shows when the visitor came from `/news/`, and leads back there; each news post links
  back to the news, above its title and after its text.
- `test_screenshots.py`: the screenshots, only with `-m screenshots`; no assertion.

Layout and the ways back are the same in both themes: the dark variants skip them.

## How colors are measured

The browser only answers what it alone knows: small scripts in `lib/audit.py` walk the page and
return computed styles as text, boxes, and each element's parent. Everything else is Python, in
`lib/`: `colors.py` reads every form of color that Chromium's `getComputedStyle` gives (`rgb()`,
`color(srgb …)`, `color(display-p3 …)` and the other predefined spaces, `oklch()`, `oklab()`,
`lab()`, `lch()`, and the hex, `hsl()` and `hwb()` of a gradient's stops) into sRGB, clipping
what sRGB cannot show as Chromium does (a color with alpha only once it is blended), and does
the WCAG arithmetic; `audit.py` blends the backgrounds, picks the text a reader sees, and
compares. A gradient's steps are interpolated as Chromium paints them, premultiplied by alpha,
in sRGB when each stop is a legacy color and in OKLab otherwise or when the gradient names it;
a gradient in another space is not measured, and the run's summary warns of it. `test_colors.py` and `test_audit.py`
check that arithmetic with no browser, against pixels that Chromium painted, and the first
checks of `test_contrast.py` hold the reading against the colors that Chromium paints.

The arithmetic is exact, but Chromium paints each layer in 8 bits, so a painted ratio can differ
from the measured one by up to about 0.05. A color that sits within that of 3:1 or 4.5:1 passes
or fails by a rounding: keep a margin instead.
