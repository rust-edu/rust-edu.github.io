"""WCAG 2.x AA in each variant's theme: 4.5:1 for text, 3:1 for large text, for the drawings of
buttons and for focus rings. A failure lists each element with its colors and ratio. The pages
are the key pages, and the 404 page reached from /news/, whose "Go back" button shows."""

import warnings

import pytest
from playwright.sync_api import Page

from lib.audit import audit_page, format_results, format_rings, save_report, snapshot, walk_focus
from lib.colors import parse_color
from lib.variants import Variant
from pages import CHECKED, Target, open_page, page_id

# Each color as getComputedStyle gives it, and as the browser paints it on a pixel of an sRGB
# canvas: the browser's own conversion, to hold Python's against.
_COMPUTED_AND_PAINTED_JS = """(values) => {
    const probe = document.createElement("span");
    document.body.append(probe);
    const canvas = document.createElement("canvas");
    canvas.width = 1;
    canvas.height = 1;
    const context = canvas.getContext("2d", { willReadFrequently: true });
    const out = values.map((value) => {
        probe.style.color = value;
        const computed = getComputedStyle(probe).color;
        context.clearRect(0, 0, 1, 1);
        context.fillStyle = computed;
        context.fillRect(0, 0, 1, 1);
        return { value, computed, painted: [...context.getImageData(0, 0, 1, 1).data] };
    });
    probe.remove();
    return out;
}"""

# The forms that the site's CSS gives, and one of each space that CSS Color 4 names, all
# opaque, as a canvas keeps 8 bits of a color with alpha.
_SPACES = [
    "color-mix(in srgb, #ff0000 50%, #0000ff)",
    "color-mix(in oklch, #ffffff 50%, #000000)",
    "color-mix(in srgb, #0b7261 18%, #fbf8f3)",
    "color-mix(in oklab, #0b7261 45%, #ded5c6)",
    "light-dark(#2a3439, #e8e2d9)",
    "rgb(12 200 99)",
    "hsl(200 60% 40%)",
    "hwb(30 10% 20%)",
    "color(srgb 0.2 0.4 0.6)",
    "color(srgb-linear 0.2 0.4 0.6)",
    "color(display-p3 0.3 0.6 0.4)",
    "color(a98-rgb 0.4 0.5 0.6)",
    "color(prophoto-rgb 0.4 0.5 0.6)",
    "color(rec2020 0.4 0.5 0.6)",
    "color(xyz-d65 0.2 0.3 0.4)",
    "color(xyz-d50 0.2 0.3 0.4)",
    "lab(54.29 80.82 69.91)",
    "lab(60 -20 30)",
    "lch(60 40 200)",
    "oklab(0.6 -0.1 0.05)",
    "oklch(0.7 0.1 150)",
    "oklch(0.628 0.2577 29.23)",
]


def test_colors_read_as_the_browser_paints_them(page: Page) -> None:
    page.goto("/")
    found = page.evaluate(_COMPUTED_AND_PAINTED_JS, _SPACES)
    wrong = []
    for color in found:
        parsed = parse_color(color["computed"])
        painted = color["painted"]
        if (
            parsed is None
            or any(abs(p - q) > 1.5 for p, q in zip(parsed[:3], painted[:3], strict=True))
            or painted[3] != 255
        ):
            wrong.append(f"  {color['value']} -> {color['computed']} -> {parsed}, painted {painted}")
    assert not wrong, "read otherwise than the browser paints:\n" + "\n".join(wrong)


def test_colors_of_the_sites_forms_read_as_expected(page: Page) -> None:
    page.goto("/")
    values = {
        "mix_srgb": "color-mix(in srgb, #ff0000 50%, #0000ff)",
        "mix_oklch": "color-mix(in oklch, #ffffff 50%, #000000)",
        "oklch": "oklch(1 0 0)",
        "light_dark": "light-dark(#ffffff, #000000)",
        "alpha": "color-mix(in srgb, #000000 40%, transparent)",
    }
    found = dict(zip(values, page.evaluate(_COMPUTED_AND_PAINTED_JS, list(values.values())), strict=True))
    read = {name: parse_color(color["computed"]) for name, color in found.items()}
    assert all(color is not None for color in read.values()), found

    def near(actual, expected, slack=2.0):
        return all(abs(a - e) <= slack for a, e in zip(actual, expected, strict=True))

    assert near(read["mix_srgb"], (127.5, 0, 127.5, 1)), found["mix_srgb"]
    assert near(read["oklch"], (255, 255, 255, 1)), found["oklch"]
    assert read["mix_oklch"].a == 1 and 90 < read["mix_oklch"].r < 130, found["mix_oklch"]
    assert near(read["alpha"], (0, 0, 0, 0.4), 0.01), found["alpha"]
    assert read["light_dark"] in ((255, 255, 255, 1), (0, 0, 0, 1)), found["light_dark"]


def test_gradient_text_counts_at_its_weakest_color(page: Page) -> None:
    # From black to #767676 on white: #767676, 4.54:1.
    page.goto("/")
    page.evaluate(
        """() => {
            const box = document.createElement("div");
            box.id = "gradient-probe";
            box.style.cssText = "background: #ffffff; font-size: 16px;";
            box.innerHTML = '<span style="background: linear-gradient(90deg, #000000, #767676); background-clip: text; color: transparent">gradient</span>';
            document.body.append(box);
        }"""
    )
    results, skipped = snapshot(page.locator("#gradient-probe")).audit_text()
    assert skipped == []
    assert [(r.kind, r.fg, r.bg, r.ratio, r.required, r.passed) for r in results] == [
        ("gradient", "#767676", "#ffffff", 4.54, 4.5, True)
    ]


@pytest.mark.light_only
@pytest.mark.desktop_only
def test_focus_is_measured_once_its_transition_ends(page: Page) -> None:
    # A button whose background fades from black to white as it takes focus: read at once, its
    # black text would count against a background still near black.
    page.set_content(
        """<style>
            button { color: #000000; background: #000000; transition: background-color 0.4s linear; }
            button:focus-visible { background: #ffffff; }
        </style>
        <button type="button">probe</button>"""
    )
    [stop] = walk_focus(page)
    assert [(r.text, r.fg, r.bg, r.ratio) for r in stop.text] == [("probe", "#000000", "#ffffff", 21.0)]


def _check_page(page: Page, target: Target, where: str, output_path: str) -> None:
    open_page(page, target)
    audit = audit_page(page)
    # Text that no check measures is a warning, which the summary of a run shows even when it
    # passes: a gradient in a space that the audit does not interpolate, say.
    for skip in audit.skipped:
        warnings.warn(f'not measured on {where}: {skip.selector} "{skip.text}": {skip.reason}', stacklevel=2)
    for result in audit.estimates:
        print(f"estimate: {result.selector}: {result.estimate.image}")
    assert len(audit.results) > 5, f"elements measured on {target.path}: {len(audit.results)}"
    failing = audit.failing
    if failing:
        save_report(output_path, "contrast.json", results=audit.results, skipped=audit.skipped)
    assert not failing, format_results(f"{len(failing)} below AA on {where}:", failing)


@pytest.mark.parametrize("target", CHECKED, ids=page_id)
def test_text_and_drawings_meet_aa(page: Page, target: Target, variant: Variant, output_path: str) -> None:
    _check_page(page, target, f"{target.path} ({variant.id})", output_path)


# A reader who asks the system for more contrast gets the stylesheet's prefers-contrast: more.
@pytest.mark.desktop_only
@pytest.mark.browser_context_args(contrast="more")
@pytest.mark.parametrize("target", CHECKED, ids=page_id)
def test_text_and_drawings_meet_aa_with_more_contrast(
    page: Page, target: Target, variant: Variant, output_path: str
) -> None:
    assert page.evaluate("() => matchMedia('(prefers-contrast: more)').matches")
    _check_page(page, target, f"{target.path} ({variant.id}, prefers-contrast: more)", output_path)


# The text whose colors are the same at rest is the checks' above; this one checks the rings,
# and the text that focus shows (the skip link) or recolors.
@pytest.mark.parametrize("target", CHECKED, ids=page_id)
def test_focus_rings_show_and_focused_text_meets_aa(page: Page, target: Target, variant: Variant) -> None:
    open_page(page, target)
    resting = {result.spot for result in snapshot(page).audit_text()[0]}
    stops = walk_focus(page)
    assert len(stops) > 3, f"focus stops on {target.path}: {len(stops)}"
    for stop in stops:
        if stop.passed and stop.problem:
            warnings.warn(
                f"not measured on {target.path} ({variant.id}): {stop.selector}: {stop.problem}", stacklevel=2
            )
    rings = [stop for stop in stops if not stop.passed]
    text = [result for stop in stops for result in stop.text if not result.passed and result.spot not in resting]
    where = f"{target.path} ({variant.id})"
    assert not rings, format_rings(f"{len(rings)} focus rings fail on {where}:", rings)
    assert not text, format_results(f"{len(text)} elements with text below AA when focused on {where}:", text)
