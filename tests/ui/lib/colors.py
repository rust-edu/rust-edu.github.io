"""Colors as Chromium's getComputedStyle gives them, read into sRGB, and WCAG 2.x contrast.

Chromium gives a computed color as rgb() or rgba() when it is a legacy sRGB color (a hex, a
name, rgb(), hsl() or hwb()); as color(<space> ...) when it comes from a mix in srgb or names
another predefined space; and as oklch(), oklab(), lab() or lch() in its own form, for those
and for a mix in them. parse_color reads each of these, and the hex, hsl() and hwb() that the
color stops of a gradient may hold, into sRGB: channels from 0 to 255 and alpha from 0 to 1.
A color that sRGB cannot show is clipped channel by channel, as Chromium paints it on an sRGB
screen; but where it has alpha, Chromium clips it only once it has blended it with what lies
behind, and keeps a channel above 255 until then (a channel below 0 counts as 0). The
conversions are those of CSS Color 4.
"""

import math
import re
from functools import lru_cache
from typing import NamedTuple


class Color(NamedTuple):
    """An sRGB color: r, g and b from 0 to 255, unrounded, and alpha from 0 to 1. A color with
    alpha may have a channel above 255, which over() clips once it is blended."""

    r: float
    g: float
    b: float
    a: float = 1.0


_NUMBER = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?"
_TOKEN = re.compile(rf"({_NUMBER})(%|deg|grad|rad|turn)?", re.IGNORECASE)
_FUNCTION = re.compile(r"([a-z][a-z0-9-]*)\((.*)\)", re.IGNORECASE | re.DOTALL)
_HEX = re.compile(r"#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})", re.IGNORECASE)


class _Value(NamedTuple):
    number: float
    unit: str  # "", "%" or an angle's unit


def _token(text: str) -> _Value:
    # `none`, a missing component, counts as zero once the color is converted.
    if text.lower() == "none":
        return _Value(0.0, "")
    match = _TOKEN.fullmatch(text)
    if not match:
        raise ValueError(f"not a number: {text!r}")
    return _Value(float(match[1]), (match[2] or "").lower())


def _scaled(value: _Value, full: float) -> float:
    # A number as it is, or a percentage of what 100% stands for in that place.
    if value.unit == "%":
        return value.number / 100 * full
    if value.unit:
        raise ValueError(f"an angle where a number belongs: {value}")
    return value.number


def _hue(value: _Value) -> float:
    degrees = {"": 1.0, "deg": 1.0, "grad": 0.9, "rad": 180 / math.pi, "turn": 360.0}
    if value.unit not in degrees:
        raise ValueError(f"not a hue: {value}")
    return value.number * degrees[value.unit] % 360


def _clamp(value: float, low: float, high: float) -> float:
    return min(high, max(low, value))


def _alpha(text: str | None) -> float:
    if text is None:
        return 1.0
    return _clamp(_scaled(_token(text), 1.0), 0.0, 1.0)


def _arguments(body: str) -> tuple[list[str], str | None]:
    """The channels and the alpha of a color function, in either syntax: with commas, the
    legacy one, or with spaces and a slash before the alpha."""
    if "," in body:
        parts = [part.strip() for part in body.split(",")]
        return (parts[:3], parts[3]) if len(parts) == 4 else (parts, None)
    channels, slash, alpha = body.partition("/")
    return channels.split(), (alpha.strip() if slash else None)


# The transfer functions, from encoded to linear light and back; each keeps the sign of a
# value below zero, as CSS Color 4 extends them.


def _signed(function, value: float) -> float:
    return math.copysign(function(abs(value)), value)


def _srgb_decode(value: float) -> float:
    return _signed(lambda c: c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4, value)


def _srgb_encode(value: float) -> float:
    return _signed(lambda c: 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055, value)


def _a98_decode(value: float) -> float:
    return _signed(lambda c: c ** (563 / 256), value)


def _prophoto_decode(value: float) -> float:
    return _signed(lambda c: c / 16 if c <= 16 / 512 else c**1.8, value)


def _rec2020_decode(value: float) -> float:
    alpha, beta = 1.09929682680944, 0.018053968510807
    return _signed(lambda c: c / 4.5 if c < beta * 4.5 else ((c + alpha - 1) / alpha) ** (1 / 0.45), value)


# The matrices of CSS Color 4: from each space's linear light to CIE XYZ, in D65 light unless
# their name says D50, and from XYZ D65 to linear sRGB.

_XYZ_TO_LINEAR_SRGB = (
    (12831 / 3959, -329 / 214, -1974 / 3959),
    (-851781 / 878810, 1648619 / 878810, 36519 / 878810),
    (705 / 12673, -2585 / 12673, 705 / 667),
)
_LINEAR_P3_TO_XYZ = (
    (608311 / 1250200, 189793 / 714400, 198249 / 1000160),
    (35783 / 156275, 247089 / 357200, 198249 / 2500400),
    (0.0, 32229 / 714400, 5220557 / 5000800),
)
_LINEAR_A98_TO_XYZ = (
    (573536 / 994567, 263643 / 1420810, 187206 / 994567),
    (591459 / 1989134, 6239551 / 9945670, 374412 / 4972835),
    (53769 / 1989134, 351524 / 4972835, 4929758 / 4972835),
)
_LINEAR_REC2020_TO_XYZ = (
    (63426534 / 99577255, 20160776 / 139408157, 47086771 / 278816314),
    (26158966 / 99577255, 472592308 / 697040785, 8267143 / 139408157),
    (0.0, 19567812 / 697040785, 295819943 / 278816314),
)
_LINEAR_PROPHOTO_TO_XYZ_D50 = (
    (0.7977666449006423, 0.13518129740053308, 0.0313477341283922858),
    (0.2880748288194013, 0.711835234241873, 0.00008993693872564),
    (0.0, 0.0, 0.8251046025104602),
)
# Bradford's adaptation of D50 white to D65.
_D50_TO_D65 = (
    (0.955473421488075, -0.02309845494876471, 0.06325924320057072),
    (-0.0283697093338637, 1.0099953980813041, 0.021041441191917323),
    (0.012314014864481998, -0.020507649298898964, 1.330365926242124),
)
_D50_WHITE = (0.3457 / 0.3585, 1.0, (1.0 - 0.3457 - 0.3585) / 0.3585)


def _multiply(matrix, vector) -> list[float]:
    return [sum(m * v for m, v in zip(row, vector, strict=True)) for row in matrix]


def _xyz_d65_to_srgb(xyz) -> list[float]:
    return [_srgb_encode(c) for c in _multiply(_XYZ_TO_LINEAR_SRGB, xyz)]


def _xyz_d50_to_srgb(xyz) -> list[float]:
    return _xyz_d65_to_srgb(_multiply(_D50_TO_D65, xyz))


def _lab_to_srgb(lightness: float, a: float, b: float) -> list[float]:
    # CIE Lab, whose white is D50, to XYZ D50.
    kappa, epsilon = 24389 / 27, 216 / 24389
    f1 = (lightness + 16) / 116
    f0 = a / 500 + f1
    f2 = f1 - b / 200
    x = f0**3 if f0**3 > epsilon else (116 * f0 - 16) / kappa
    y = f1**3 if lightness > kappa * epsilon else lightness / kappa
    z = f2**3 if f2**3 > epsilon else (116 * f2 - 16) / kappa
    return _xyz_d50_to_srgb([x * _D50_WHITE[0], y * _D50_WHITE[1], z * _D50_WHITE[2]])


def _srgb_to_oklab(srgb) -> list[float]:
    # The inverse of the function below: linear sRGB to the cone responses, their cube roots,
    # and OKLab.
    r, g, b = (_srgb_decode(c) for c in srgb)
    l_ = math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m_ = math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s_ = math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return [
        0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_,
    ]


def _oklab_to_srgb(lightness: float, a: float, b: float) -> list[float]:
    # Björn Ottosson's matrices, from OKLab to linear sRGB by way of the cone responses.
    l_ = (lightness + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m_ = (lightness - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s_ = (lightness - 0.0894841775 * a - 1.2914855480 * b) ** 3
    linear = (
        4.0767416621 * l_ - 3.3077115913 * m_ + 0.2309699292 * s_,
        -1.2684380046 * l_ + 2.6097574011 * m_ - 0.3413193965 * s_,
        -0.0041960863 * l_ - 0.7034186147 * m_ + 1.7076147010 * s_,
    )
    return [_srgb_encode(c) for c in linear]


def _hsl_to_srgb(hue: float, saturation: float, lightness: float) -> list[float]:
    def channel(n: int) -> float:
        k = (n + hue / 30) % 12
        a = saturation * min(lightness, 1 - lightness)
        return lightness - a * max(-1.0, min(k - 3, 9 - k, 1.0))

    return [channel(0), channel(8), channel(4)]


def _hwb_to_srgb(hue: float, white: float, black: float) -> list[float]:
    if white + black >= 1:
        gray = white / (white + black)
        return [gray, gray, gray]
    return [c * (1 - white - black) + white for c in _hsl_to_srgb(hue, 1.0, 0.5)]


def _polar(chroma: float, hue: float) -> tuple[float, float]:
    return chroma * math.cos(math.radians(hue)), chroma * math.sin(math.radians(hue))


def _predefined(space: str, values: list[float]) -> list[float] | None:
    # The spaces of color(): their channels are 0 to 1, or 0% to 100%.
    match space:
        case "srgb":
            return values
        case "srgb-linear":
            return [_srgb_encode(c) for c in values]
        case "display-p3":
            return _xyz_d65_to_srgb(_multiply(_LINEAR_P3_TO_XYZ, [_srgb_decode(c) for c in values]))
        case "a98-rgb":
            return _xyz_d65_to_srgb(_multiply(_LINEAR_A98_TO_XYZ, [_a98_decode(c) for c in values]))
        case "rec2020":
            return _xyz_d65_to_srgb(_multiply(_LINEAR_REC2020_TO_XYZ, [_rec2020_decode(c) for c in values]))
        case "prophoto-rgb":
            return _xyz_d50_to_srgb(_multiply(_LINEAR_PROPHOTO_TO_XYZ_D50, [_prophoto_decode(c) for c in values]))
        case "xyz" | "xyz-d65":
            return _xyz_d65_to_srgb(values)
        case "xyz-d50":
            return _xyz_d50_to_srgb(values)
    return None


def _function(name: str, body: str) -> tuple[list[float], float] | None:
    """The sRGB channels, 0 to 1 and not yet clipped, and the alpha of a color function."""
    channels, alpha_text = _arguments(body)
    if name == "color":
        if len(channels) != 4:
            return None
        space, values = channels[0].lower(), [_scaled(_token(text), 1.0) for text in channels[1:]]
        srgb = _predefined(space, values)
        return (srgb, _alpha(alpha_text)) if srgb is not None else None
    if len(channels) != 3:
        return None
    first, second, third = (_token(text) for text in channels)
    match name:
        case "rgb" | "rgba":
            srgb = [_clamp(_scaled(value, 255.0), 0.0, 255.0) / 255 for value in (first, second, third)]
        case "hsl" | "hsla":
            # Saturation and lightness are percentages, with or without the sign.
            saturation, lightness = (_clamp(value.number / 100, 0.0, 1.0) for value in (second, third))
            srgb = _hsl_to_srgb(_hue(first), saturation, lightness)
        case "hwb":
            white, black = (_clamp(value.number / 100, 0.0, 1.0) for value in (second, third))
            srgb = _hwb_to_srgb(_hue(first), white, black)
        case "lab":
            lightness = _clamp(_scaled(first, 100.0), 0.0, 100.0)
            srgb = _lab_to_srgb(lightness, _scaled(second, 125.0), _scaled(third, 125.0))
        case "lch":
            lightness = _clamp(_scaled(first, 100.0), 0.0, 100.0)
            a, b = _polar(max(0.0, _scaled(second, 150.0)), _hue(third))
            srgb = _lab_to_srgb(lightness, a, b)
        case "oklab":
            lightness = _clamp(_scaled(first, 1.0), 0.0, 1.0)
            srgb = _oklab_to_srgb(lightness, _scaled(second, 0.4), _scaled(third, 0.4))
        case "oklch":
            lightness = _clamp(_scaled(first, 1.0), 0.0, 1.0)
            a, b = _polar(max(0.0, _scaled(second, 0.4)), _hue(third))
            srgb = _oklab_to_srgb(lightness, a, b)
        case _:
            return None
    return srgb, _alpha(alpha_text)


def _hex(digits: str) -> Color:
    if len(digits) <= 4:
        digits = "".join(digit * 2 for digit in digits)
    values = [int(digits[i : i + 2], 16) for i in range(0, len(digits), 2)]
    alpha = values[3] / 255 if len(values) == 4 else 1.0
    return Color(values[0], values[1], values[2], alpha)


def _srgb_color(srgb, alpha: float) -> Color:
    """A Color from sRGB channels from 0 to 1, not yet clipped. An opaque color is clipped to
    the sRGB gamut, channel by channel; one with alpha keeps what is above 1 for over() to
    blend, as Chromium does, and only what is below 0 is cut."""
    if alpha >= 1:
        return Color(*(_clamp(c, 0.0, 1.0) * 255 for c in srgb), alpha)
    return Color(*(max(c, 0.0) * 255 for c in srgb), alpha)


@lru_cache(maxsize=4096)
def parse_color(text: str) -> Color | None:
    """An sRGB Color for a CSS color, or None for anything that is not one (`none`, a url(),
    a system color's name, or a form that this does not know)."""
    value = text.strip()
    if value.lower() == "transparent":
        return Color(0.0, 0.0, 0.0, 0.0)
    if match := _HEX.fullmatch(value):
        return _hex(match[1])
    match = _FUNCTION.fullmatch(value)
    if not match:
        return None
    try:
        converted = _function(match[1].lower(), match[2].strip())
    except (ValueError, ZeroDivisionError, OverflowError):
        return None
    if converted is None:
        return None
    srgb, alpha = converted
    if not all(math.isfinite(c) for c in srgb):
        return None
    return _srgb_color(srgb, alpha)


# WCAG 2.x arithmetic, on opaque sRGB colors.


def luminance(color) -> float:
    """WCAG 2.x relative luminance of an opaque sRGB color."""

    def linear(channel: float) -> float:
        s = channel / 255
        return s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4

    return 0.2126 * linear(color[0]) + 0.7152 * linear(color[1]) + 0.0722 * linear(color[2])


def contrast(first, second) -> float:
    """WCAG 2.x contrast ratio of two opaque colors, from 1 to 21."""
    high, low = sorted((luminance(first), luminance(second)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def over(top, bottom) -> Color:
    """A color with alpha painted over an opaque one, blended in sRGB as browsers do, and
    clipped to the sRGB gamut after the blend, as Chromium clips it."""
    a = top[3]
    return Color(*(min(255.0, top[i] * a + bottom[i] * (1 - a)) for i in range(3)), 1.0)


# The spaces that mix() interpolates in: those of the gradients that the checks can measure.
MIX_SPACES = frozenset({"srgb", "oklab"})


def mix(first: Color, second: Color, t: float, space: str = "srgb") -> Color:
    """The color a fraction t of the way from first to second, in sRGB or OKLab, as a gradient
    paints it: premultiplied by alpha, so that a transparent stop brings no color of its own."""
    if space not in MIX_SPACES:
        raise ValueError(f"no interpolation in {space}")
    alpha = first.a + (second.a - first.a) * t
    if alpha <= 0:
        return Color(0.0, 0.0, 0.0, 0.0)
    if space == "srgb":
        ends = [[c * color.a for c in color[:3]] for color in (first, second)]
    else:
        ends = [[c * color.a for c in _srgb_to_oklab([c / 255 for c in color[:3]])] for color in (first, second)]
    channels = [(c + (d - c) * t) / alpha for c, d in zip(*ends, strict=True)]
    if space == "srgb":
        return Color(*channels, alpha)
    return _srgb_color(_oklab_to_srgb(*channels), alpha)


def to_hex(color) -> str:
    """#rrggbb, or #rrggbbaa when the color is not opaque, for reports. Halves round up; a
    channel above 255, which a color with alpha may hold, shows as ff."""
    text = "#" + "".join(f"{_clamp(math.floor(c + 0.5), 0, 255):02x}" for c in color[:3])
    if len(color) > 3 and color[3] < 1:
        text += f"{math.floor(color[3] * 255 + 0.5):02x}"
    return text


def floor2(ratio: float) -> float:
    """A ratio cut to two decimals, never rounded up: a report never shows a pass that is not."""
    return math.floor(ratio * 100) / 100
