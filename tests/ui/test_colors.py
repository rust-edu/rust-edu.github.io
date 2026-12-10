"""The reading of colors and the arithmetic of contrast, with no browser."""

import pytest

from lib.colors import Color, contrast, floor2, luminance, mix, over, parse_color, to_hex


def near(actual: Color | None, expected: tuple, slack: float = 0.5) -> bool:
    return actual is not None and all(abs(a - e) <= slack for a, e in zip(actual, expected, strict=True))


# Each form that Chromium's getComputedStyle gives, and those of a gradient's stops, with the
# sRGB color it stands for: 0-255 channels, 0-1 alpha.
FORMS = [
    ("rgb(255, 0, 0)", (255, 0, 0, 1)),
    ("rgba(0, 0, 0, 0.5)", (0, 0, 0, 0.5)),
    ("rgb(127.5, 64, 0)", (127.5, 64, 0, 1)),
    ("rgb(255 0 0 / 50%)", (255, 0, 0, 0.5)),
    ("rgb(100% 50% 0%)", (255, 127.5, 0, 1)),
    ("rgb(300, -5, 0)", (255, 0, 0, 1)),
    ("RGBA(0, 0, 255, 1)", (0, 0, 255, 1)),
    ("color(srgb 1 0.5 0 / 0.25)", (255, 127.5, 0, 0.25)),
    ("color(srgb 100% 50% 0%)", (255, 127.5, 0, 1)),
    ("color(srgb 1.2 -0.1 0.5)", (255, 0, 127.5, 1)),
    ("color(srgb-linear 1 0.214041 0)", (255, 127.5, 0, 1)),
    ("color(srgb-linear 0 0 0 / 40%)", (0, 0, 0, 0.4)),
    # Gray has the same numbers in display-p3 as in sRGB: one white, one transfer.
    ("color(display-p3 0.5 0.5 0.5)", (127.5, 127.5, 127.5, 1)),
    # sRGB red is inside display-p3 ...
    ("color(display-p3 0.917488 0.200287 0.138561)", (255, 0, 0, 1)),
    # ... and display-p3 red is outside sRGB: clipped, it is sRGB red.
    ("color(display-p3 1 0 0)", (255, 0, 0, 1)),
    ("color(xyz-d65 0.95047 1 1.08883)", (255, 255, 255, 1)),
    ("color(xyz-d50 0.964212 1 0.825188)", (255, 255, 255, 1)),
    ("color(a98-rgb 1 1 1)", (255, 255, 255, 1)),
    ("color(prophoto-rgb 1 1 1)", (255, 255, 255, 1)),
    ("color(rec2020 1 1 1)", (255, 255, 255, 1)),
    ("oklch(0.628 0.2577 29.23)", (255, 0, 0, 1)),
    ("oklch(1 0 0)", (255, 255, 255, 1)),
    ("oklch(0.5 0 none)", (99, 99, 99, 1)),
    ("oklch(62.8% 64.4% 29.23deg / 0.5)", (255, 0, 0, 0.5)),
    ("oklab(0.627955 0.224863 0.125846)", (255, 0, 0, 1)),
    ("oklab(0 0 0)", (0, 0, 0, 1)),
    ("lab(54.29 80.82 69.91)", (255, 0, 0, 1)),
    ("lab(100 0 0)", (255, 255, 255, 1)),
    ("lch(54.29 106.84 40.85)", (255, 0, 0, 1)),
    ("lch(50% 0 0 / 0.75)", (119, 119, 119, 0.75)),
    ("hsl(120, 100%, 25%)", (0, 127.5, 0, 1)),
    ("hsla(0, 0%, 100%, 0.2)", (255, 255, 255, 0.2)),
    ("hsl(120deg 100% 50% / 0.5)", (0, 255, 0, 0.5)),
    ("hsl(0.5turn 100 50)", (0, 255, 255, 1)),
    ("hwb(0 0% 0%)", (255, 0, 0, 1)),
    ("hwb(90 60% 60%)", (127.5, 127.5, 127.5, 1)),
    ("#0b7261", (11, 114, 97, 1)),
    ("#fff", (255, 255, 255, 1)),
    ("#ff000080", (255, 0, 0, 128 / 255)),
    ("transparent", (0, 0, 0, 0)),
]


@pytest.mark.parametrize(("text", "expected"), FORMS, ids=[text for text, _ in FORMS])
def test_each_form_reads_into_srgb(text: str, expected: tuple) -> None:
    color = parse_color(text)
    # Lab and OKLab numbers in CSS Color 4's examples have four or five digits: half a step of
    # 255 is their precision.
    slack = 1.0 if text.startswith(("ok", "lab", "lch")) else 0.5
    assert near(color, expected, slack), f"{text} -> {color}, not {expected}"
    assert color is not None and abs(color.a - expected[3]) < 1e-6


@pytest.mark.parametrize(
    "text",
    [
        "not-a-color",
        "none",
        "currentcolor",
        "url(#paint)",
        "rgb(1, 2)",
        "color(nowhere 1 2 3)",
        "oklch(a b c)",
        "#ggg",
        "",
    ],
)
def test_anything_else_is_none(text: str) -> None:
    assert parse_color(text) is None


def test_black_on_white_is_21_and_a_color_on_itself_1() -> None:
    assert contrast((0, 0, 0), (255, 255, 255)) == pytest.approx(21, abs=1e-9)
    assert contrast((255, 255, 255), (0, 0, 0)) == pytest.approx(21, abs=1e-9)
    assert contrast((118, 118, 118), (118, 118, 118)) == 1


@pytest.mark.parametrize(
    ("foreground", "background", "ratio"),
    [
        # Known pairs, as WebAIM's checker gives them.
        ("#767676", "#ffffff", 4.54),
        ("#777777", "#ffffff", 4.47),
        # The links' teal on the light paper of the site.
        ("#0b7261", "#fbf8f3", 5.51),
        # White on Ferris's orange and on its deeper shade, as style.css says: 3.5:1 and 4.8:1.
        ("#ffffff", "#f74c00", 3.5),
        ("#ffffff", "#d03e00", 4.8),
    ],
)
def test_known_pairs(foreground: str, background: str, ratio: float) -> None:
    assert floor2(contrast(parse_color(foreground), parse_color(background))) == ratio


def test_luminance_of_white_black_and_the_middle_gray() -> None:
    assert luminance((255, 255, 255)) == pytest.approx(1)
    assert luminance((0, 0, 0)) == 0
    # sRGB #777 is about a fifth of white's light, not half.
    assert luminance(parse_color("#777777")) == pytest.approx(0.1845, abs=1e-4)


def test_a_color_with_alpha_over_an_opaque_one() -> None:
    assert over(Color(0, 0, 0, 0.5), Color(255, 255, 255)) == Color(127.5, 127.5, 127.5, 1)
    assert over(Color(10, 20, 30, 1), Color(255, 255, 255)) == Color(10, 20, 30, 1)
    assert over(Color(10, 20, 30, 0), Color(1, 2, 3)) == Color(1, 2, 3, 1)


BLACK = Color(0, 0, 0)
# The dark theme's paper, and a middle gray.
DARK = Color(27, 24, 21)
GRAY = Color(128, 128, 128)


# A color with alpha that sRGB cannot show, over an opaque one, and the pixel that Chromium
# paints, as a background and as text alike: below 0 is cut before the blend, above 255 only
# after it.
@pytest.mark.parametrize(
    ("text", "bottom", "painted"),
    [
        ("color(srgb 1.2 -0.1 0.5 / 0.5)", BLACK, (153, 0, 64)),
        ("color(display-p3 1 0 0 / 0.5)", BLACK, (139, 0, 0)),
        ("color(display-p3 1 0 0 / 0.5)", DARK, (153, 12, 10)),
        ("oklch(0.9 0.37 140 / 0.5)", BLACK, (0, 136, 0)),
        ("color(rec2020 1 0 0 / 0.7)", BLACK, (223, 0, 0)),
        ("color(srgb 2 0.5 0.5 / 0.8)", BLACK, (255, 102, 102)),
        ("color(srgb-linear 1.5 0.2 -0.1 / 0.4)", GRAY, (199, 126, 77)),
        # rgb(from oklch(0.7 0.2 30) r g b / 0.5), as getComputedStyle gives it.
        ("color(srgb 1.01411 0.380245 0.301096 / 0.5)", BLACK, (129, 48, 38)),
    ],
)
def test_a_color_with_alpha_outside_srgb_blends_before_it_is_clipped(text: str, bottom: Color, painted: tuple) -> None:
    assert near(over(parse_color(text), bottom), (*painted, 1), 1.0)


def test_an_opaque_color_outside_srgb_is_clipped_at_once() -> None:
    assert parse_color("color(srgb 2 0.5 -1)") == Color(255, 127.5, 0, 1)
    assert contrast(parse_color("color(srgb 2 2 2)"), BLACK) == pytest.approx(21)


# The steps of a gradient, as Chromium paints them on white: premultiplied by alpha, so that a
# transparent stop brings no color of its own, and in OKLab when the gradient asks for it.
def test_a_step_between_two_colors_is_premultiplied() -> None:
    white = Color(255, 255, 255)
    red = parse_color("rgb(255, 0, 0)")
    assert mix(red, parse_color("rgba(0, 0, 0, 0)"), 0.5) == Color(255, 0, 0, 0.5)
    assert near(over(mix(red, parse_color("rgba(0, 0, 0, 0)"), 0.5), white), (255, 128, 128, 1))
    assert near(over(mix(red, parse_color("rgba(0, 0, 255, 0.2)"), 0.5), white), (230, 102, 128, 1))
    assert mix(Color(0, 0, 0, 1), Color(255, 255, 255, 0), 0.5) == Color(0, 0, 0, 0.5)


def test_a_step_in_oklab() -> None:
    red, blue = parse_color("rgb(255, 0, 0)"), parse_color("rgb(0, 0, 255)")
    assert near(mix(red, blue, 0.5, "oklab"), (140, 83, 162, 1))
    assert near(mix(red, blue, 0, "oklab"), (255, 0, 0, 1))
    assert near(mix(red, blue, 1, "oklab"), (0, 0, 255, 1))
    with pytest.raises(ValueError):
        mix(red, blue, 0.5, "oklch")


def test_hex_for_reports() -> None:
    assert to_hex(Color(11, 114, 97)) == "#0b7261"
    # Halves round up, as JavaScript's Math.round does.
    assert to_hex(Color(126.5, 0.5, 254.5)) == "#7f01ff"
    assert to_hex(Color(0, 0, 0, 0.4)) == "#00000066"
    # A color with alpha may hold more than 255 until it is blended.
    assert to_hex(Color(306, 0, 127.5, 0.5)) == "#ff008080"


def test_ratios_are_cut_not_rounded() -> None:
    assert floor2(4.4999) == 4.49
    assert floor2(3.0) == 3.0
