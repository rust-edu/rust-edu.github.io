"""The contrast audit: what the browser shows, measured in Python.

The browser answers only what it alone knows, through the scripts in this file: for the
elements under a root, their computed styles as text, their boxes, their parents and whether
they are visible. Everything else happens here: reading the colors, blending each background
over the ones behind it, choosing the text that a reader sees, and comparing contrast with
WCAG 2.x AA: 4.5:1 for text, 3:1 for large text, for the drawings of buttons and for focus
rings.
"""

import json
import re
from collections.abc import Iterator
from dataclasses import asdict, dataclass
from pathlib import Path

from playwright.sync_api import Locator, Page

from lib.colors import MIX_SPACES, Color, contrast, floor2, mix, over, parse_color, to_hex

# The script that describes the elements under a root, as raw strings: each element once, in
# a table where each names its parent, so that Python can walk up from any of them. Text in
# whitespace alone is left out, as it paints nothing.
_COLLECT = """
function collect(root) {
    const numbers = new Map();
    const nodes = [];
    const boxes = (list) => [...list].map((rect) => [rect.width, rect.height, rect.right, rect.bottom]);
    function number(element) {
        if (!element) {
            return null;
        }
        if (numbers.has(element)) {
            return numbers.get(element);
        }
        const index = nodes.push(null) - 1;
        numbers.set(element, index);
        const parent = element.parentElement;
        const same = parent ? [...parent.children].filter((child) => child.localName === element.localName) : [];
        const style = getComputedStyle(element);
        nodes[index] = {
            tag: element.localName,
            id: element.id,
            classes: [...element.classList],
            nth: same.length > 1 ? same.indexOf(element) + 1 : 0,
            parent: number(parent),
            visible: element.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true }),
            color: style.color,
            textFill: style.webkitTextFillColor,
            backgroundColor: style.backgroundColor,
            backgroundImage: style.backgroundImage,
            backgroundClip: style.backgroundClip,
            webkitBackgroundClip: style.webkitBackgroundClip,
            opacity: style.opacity,
            fontSize: style.fontSize,
            fontWeight: style.fontWeight,
        };
        return index;
    }
    const texts = [];
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        if (/\\S/.test(node.data) && node.parentElement) {
            const range = document.createRange();
            range.selectNodeContents(node);
            texts.push({ element: number(node.parentElement), data: node.data, rects: boxes(range.getClientRects()) });
        }
    }
    const icons = [];
    for (const svg of root.querySelectorAll("a svg, button svg, summary svg")) {
        const control = svg.closest("a, button, summary");
        icons.push({
            svg: number(svg),
            control: number(control),
            label: control.getAttribute("aria-label"),
            name: svg.getAttribute("class"),
            rects: boxes(svg.getClientRects()),
            paints: [...svg.querySelectorAll("path, circle, rect, polygon, ellipse, line, polyline")].map((shape) => {
                const style = getComputedStyle(shape);
                return [style.fill, style.stroke];
            }),
        });
    }
    const probe = document.createElement("div");
    probe.style.cssText = "position: absolute; background-color: Canvas;";
    document.documentElement.append(probe);
    const canvas = getComputedStyle(probe).backgroundColor;
    probe.remove();
    return {
        root: number(root),
        hovered: root.matches(":hover"),
        canvas,
        scroll: [window.scrollX, window.scrollY],
        nodes,
        texts,
        icons,
    };
}
"""

# The elements under a root, or under the body when there is none.
SNAPSHOT_JS = "(root) => {" + _COLLECT + "return collect(root || document.body); }"

# Each closed menu (<details>) that shows on the page, opened, with what it then shows.
OPEN_MENUS_JS = (
    "() => {"
    + _COLLECT
    + """
    return [...document.querySelectorAll("details:not([open])")]
        .filter((details) => details.checkVisibility())
        .map((details) => {
            details.open = true;
            return collect(details);
        });
}"""
)

# The focused element: a number that stays its own from one Tab to the next, its outline, and
# what it shows. Null when the focus is on no element, past the last one.
FOCUS_JS = (
    "() => {"
    + _COLLECT
    + """
    const element = document.activeElement;
    if (!element || element === document.body || element === document.documentElement) {
        return null;
    }
    const ids = (window.__uiFocusIds ||= new WeakMap());
    if (!ids.has(element)) {
        window.__uiFocusCount = (window.__uiFocusCount || 0) + 1;
        ids.set(element, window.__uiFocusCount);
    }
    const style = getComputedStyle(element);
    return {
        id: ids.get(element),
        focusVisible: element.matches(":focus-visible"),
        outline: { style: style.outlineStyle, width: style.outlineWidth, color: style.outlineColor, offset: style.outlineOffset },
        snapshot: collect(element),
    };
}"""
)

# Waits until the transitions that a hover or a focus started have ended, as a reader sees the
# colors they end on. Endless animations, which the site has none of, are not waited for.
SETTLE_JS = """() => Promise.all(
    document.getAnimations()
        .filter((animation) => animation.effect && animation.effect.getComputedTiming().endTime !== Infinity)
        .map((animation) => animation.finished.catch(() => null)),
).then(() => null)"""

# Text under these is not painted as text: scripts, styles, and the titles of drawings.
_UNPAINTED = frozenset({"script", "style", "noscript", "template", "title", "svg"})
# The elements where a selector in a report stops: the landmarks.
_LANDMARKS = frozenset({"body", "header", "footer", "main"})
# Text painted by a gradient: its color stops, of any form.
_GRADIENT_STOP = re.compile(
    r"(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\([^()]*\)|#[0-9a-f]{3,8}\b|\btransparent\b",
    re.IGNORECASE,
)
# The stops of the legacy forms, which Chromium writes as rgb() or rgba().
_LEGACY_STOP = re.compile(r"(?:rgba?|hsla?|hwb)\(|#|transparent", re.IGNORECASE)
# The space that a gradient names for its colors, as in `linear-gradient(90deg in oklch, ...)`.
_INTERPOLATION = re.compile(r"\bin\s+([a-z][a-z0-9-]*)", re.IGNORECASE)
# The steps between two stops of a gradient: with 64, the weakest of them is within 0.001 of
# the gradient's weakest color where that is near 3:1 or 4.5:1, wherever it lies between them
# (8 could miss by 0.04). Only where a gradient crosses the background's luminance, near 1:1,
# can it still miss by 0.02.
_GRADIENT_STEPS = 64


@dataclass(frozen=True)
class Node:
    tag: str
    id: str
    classes: tuple[str, ...]
    nth: int  # its place among its parent's children of its tag, or 0 when it is the only one
    parent: int | None
    visible: bool
    color: str
    text_fill: str
    background_color: str
    background_image: str
    background_clip: str
    webkit_background_clip: str
    opacity: float
    font_size: str
    font_weight: str

    @property
    def size(self) -> float:
        return _pixels(self.font_size)

    @property
    def weight(self) -> float:
        try:
            return float(self.font_weight)
        except ValueError:
            return 400.0

    @property
    def large(self) -> bool:
        """WCAG 2.x large text: at least 24px, or 18.66px (14pt) and bold."""
        return self.size >= 24 or (self.size >= 18.66 and self.weight >= 700)

    @property
    def clipped_to_text(self) -> bool:
        return "text" in (self.background_clip, self.webkit_background_clip)


@dataclass(frozen=True)
class Box:
    width: float
    height: float
    right: float
    bottom: float


@dataclass(frozen=True)
class Run:
    """A text node: the element that holds it, its text, and its boxes on the screen."""

    element: int
    data: str
    boxes: tuple[Box, ...]


@dataclass(frozen=True)
class Drawing:
    """A drawing (svg) in a link or a button: its node, its control's, and its shapes' paints."""

    svg: int
    control: int
    label: str
    boxes: tuple[Box, ...]
    paints: tuple[tuple[str, str], ...]  # (fill, stroke) of each shape


@dataclass(frozen=True)
class Estimate:
    """A background image on the way down from an element: its colors are not counted."""

    selector: str
    image: str


@dataclass(frozen=True)
class Backdrop:
    color: Color
    estimate: Estimate | None


@dataclass(frozen=True)
class Result:
    """The contrast of one element's text or drawing with what lies behind it."""

    kind: str  # "text", "gradient" or "icon"
    selector: str
    text: str
    fg: str
    bg: str
    ratio: float  # cut to two decimals
    required: float
    size: str
    weight: str
    estimate: Estimate | None
    passed: bool

    @property
    def key(self) -> str:
        return f"{self.kind} {self.selector} {self.fg} {self.bg}"

    @property
    def spot(self) -> str:
        """The element and its colors, whatever kind of check measured them."""
        return f"{self.selector} {self.fg} {self.bg}"


@dataclass(frozen=True)
class Skip:
    selector: str
    text: str
    reason: str


def _pixels(text: str) -> float:
    try:
        return float(text.removesuffix("px"))
    except ValueError:
        return 0.0


def _boxes(raw: list) -> tuple[Box, ...]:
    return tuple(Box(*rect) for rect in raw)


def _short(text: str) -> str:
    return " ".join(text.split())[:48]


def css_escape(identifier: str) -> str:
    """An id or a class as a CSS identifier, as CSS.escape() writes it."""
    out = []
    for i, char in enumerate(identifier):
        code = ord(char)
        digit = "0" <= char <= "9"
        if code == 0:
            out.append("�")
        elif 0x01 <= code <= 0x1F or code == 0x7F or (i == 0 and digit) or (i == 1 and digit and identifier[0] == "-"):
            out.append(f"\\{code:x} ")
        elif i == 0 and char == "-" and len(identifier) == 1:
            out.append("\\-")
        elif code >= 0x80 or char in "-_" or (char.isascii() and char.isalnum()):
            out.append(char)
        else:
            out.append("\\" + char)
    return "".join(out)


class Snapshot:
    """What the browser told of the elements under a root, and the arithmetic on it."""

    def __init__(self, raw: dict):
        self.root: int = raw["root"]
        self.hovered: bool = raw["hovered"]
        self.canvas = parse_color(raw["canvas"]) or Color(255, 255, 255)
        self.scroll_x, self.scroll_y = raw["scroll"]
        self.nodes = [
            Node(
                tag=node["tag"],
                id=node["id"],
                classes=tuple(node["classes"]),
                nth=node["nth"],
                parent=node["parent"],
                visible=node["visible"],
                color=node["color"],
                text_fill=node["textFill"],
                background_color=node["backgroundColor"],
                background_image=node["backgroundImage"],
                background_clip=node["backgroundClip"],
                webkit_background_clip=node["webkitBackgroundClip"],
                opacity=float(node["opacity"]),
                font_size=node["fontSize"],
                font_weight=node["fontWeight"],
            )
            for node in raw["nodes"]
        ]
        self.runs = [Run(run["element"], run["data"], _boxes(run["rects"])) for run in raw["texts"]]
        self.drawings = [
            Drawing(
                svg=icon["svg"],
                control=icon["control"],
                label=icon["label"] or icon["name"] or "svg",
                boxes=_boxes(icon["rects"]),
                paints=tuple(tuple(paint) for paint in icon["paints"]),
            )
            for icon in raw["icons"]
        ]

    def chain(self, index: int | None) -> Iterator[tuple[int, Node]]:
        """The element and its ancestors, up to the root element."""
        while index is not None:
            node = self.nodes[index]
            yield index, node
            index = node.parent

    def selector(self, index: int) -> str:
        """A short CSS path to an element, for reports: up to an id or a landmark."""
        parts: list[str] = []
        for _, node in self.chain(index):
            if len(parts) >= 6:
                break
            if node.id:
                parts.insert(0, "#" + css_escape(node.id))
                break
            part = node.tag
            if node.classes:
                part += "." + ".".join(css_escape(name) for name in node.classes[:2])
            if node.nth:
                part += f":nth-of-type({node.nth})"
            parts.insert(0, part)
            if node.tag in _LANDMARKS:
                break
        return " > ".join(parts)

    def backdrop(self, index: int | None) -> Backdrop:
        """What lies behind an element: its own background and its ancestors', blended down to
        the first opaque one, or to the page's canvas. A background image (a gradient or a
        picture) on the way makes the result only an estimate, which the report says."""
        layers: list[Color] = []
        estimate = None
        for position, node in self.chain(index):
            if node.background_image != "none" and estimate is None:
                estimate = Estimate(self.selector(position), node.background_image[:80])
            color = parse_color(node.background_color)
            if color is not None and color.a > 0:
                layers.append(color)
                if color.a >= 1:
                    break
        base = layers.pop() if layers and layers[-1].a >= 1 else self.canvas
        for layer in reversed(layers):
            base = over(layer, base)
        return Backdrop(base, estimate)

    def opacity(self, index: int) -> float:
        opacity = 1.0
        for _, node in self.chain(index):
            opacity *= node.opacity
        return opacity

    def painter(self, index: int) -> int | None:
        """The element whose background paints this text, when it is clipped to the text."""
        for position, node in self.chain(index):
            if node.clipped_to_text:
                return position
        return None

    def shown(self, index: int, boxes: tuple[Box, ...]) -> bool:
        """Shown to a reader: a box with an area, visible, and not above or left of the page,
        where the skip link waits until it has focus."""
        boxes = tuple(box for box in boxes if box.width > 0 and box.height > 0)
        if not boxes or not self.nodes[index].visible:
            return False
        return any(box.bottom + self.scroll_y > 0 and box.right + self.scroll_x > 0 for box in boxes)

    def unpainted(self, index: int) -> bool:
        return any(node.tag in _UNPAINTED for _, node in self.chain(index))

    def check(self, index: int, foreground: Color, kind: str, required: float, text: str) -> Result:
        """The contrast of a color drawn by an element, faded by its and its ancestors'
        opacity, with what lies behind the element."""
        behind = self.backdrop(index)
        drawn = over(Color(foreground.r, foreground.g, foreground.b, foreground.a * self.opacity(index)), behind.color)
        ratio = contrast(drawn, behind.color)
        node = self.nodes[index]
        return Result(
            kind=kind,
            selector=self.selector(index),
            text=_short(text),
            fg=to_hex(foreground),
            bg=to_hex(behind.color),
            ratio=floor2(ratio),
            required=required,
            size=node.font_size,
            weight=node.font_weight,
            estimate=behind.estimate,
            passed=ratio >= required,
        )

    def gradient_check(self, index: int, painter: int, text: str) -> Result | Skip:
        """Text painted by a gradient (the italic word of the home and 404 pages): the colors of
        its stops, and of 64 steps between each two, each against what lies behind the painting
        element. The lowest ratio counts. The steps are interpolated as Chromium paints them:
        premultiplied by alpha, in the space that the gradient names, or else in sRGB when
        each stop is a legacy color and in OKLab when one is not, as CSS Color 4 asks. A Skip
        for a picture, whose colors are unknown, and for a space other than those two."""
        image = self.nodes[painter].background_image
        if re.search(r"url\(", image, re.IGNORECASE):
            return Skip(self.selector(index), _short(text), "background-clip: text with a picture")
        found = _GRADIENT_STOP.findall(image)
        stops = [color for color in map(parse_color, found) if color is not None]
        if not stops or len(stops) != len(found):
            return Skip(self.selector(index), _short(text), f"gradient with a color not read: {image[:80]}")
        interpolation = _INTERPOLATION.search(image)
        if interpolation:
            space = interpolation[1].lower()
        else:
            space = "srgb" if all(_LEGACY_STOP.match(stop) for stop in found) else "oklab"
        if space not in MIX_SPACES:
            return Skip(self.selector(index), _short(text), f"gradient interpolated in {space}, not measured")
        parent = self.nodes[painter].parent
        behind = self.backdrop(parent if parent is not None else painter).color
        samples = [stops[0]] + [
            mix(stops[i - 1], stops[i], step / _GRADIENT_STEPS, space)
            for i in range(1, len(stops))
            for step in range(1, _GRADIENT_STEPS + 1)
        ]
        ratio, worst = min(
            ((contrast(over(sample, behind), behind), sample) for sample in samples), key=lambda pair: pair[0]
        )
        node = self.nodes[index]
        required = 3.0 if node.large else 4.5
        return Result(
            kind="gradient",
            selector=self.selector(index),
            text=_short(text),
            fg=to_hex(worst),
            bg=to_hex(behind),
            ratio=floor2(ratio),
            required=required,
            size=node.font_size,
            weight=node.font_weight,
            estimate=None,
            passed=ratio >= required,
        )

    def audit_text(self) -> tuple[list[Result], list[Skip]]:
        """Every element with visible text of its own, against WCAG 2.x AA."""
        own: dict[int, str] = {}
        for run in self.runs:
            if self.unpainted(run.element) or not self.shown(run.element, run.boxes):
                continue
            own[run.element] = own.get(run.element, "") + run.data
        results: list[Result] = []
        skipped: list[Skip] = []
        for index, text in own.items():
            painter = self.painter(index)
            if painter is not None:
                gradient = self.gradient_check(index, painter, text)
                (results if isinstance(gradient, Result) else skipped).append(gradient)
                continue
            node = self.nodes[index]
            fill = parse_color(node.text_fill or node.color) or parse_color(node.color)
            if fill is None:
                skipped.append(Skip(self.selector(index), _short(text), f"unknown color {node.color}"))
                continue
            results.append(self.check(index, fill, "text", 3.0 if node.large else 4.5, text))
        return results, skipped

    def audit_icons(self) -> list[Result]:
        """The drawings in links and buttons (the feed and theme symbols) are what identifies
        the control: WCAG 1.4.11 asks 3:1 of them, drawn in their first painted shape's color."""
        results = []
        for drawing in self.drawings:
            if not self.shown(drawing.svg, drawing.boxes):
                continue
            paints = (parse_color(fill if fill != "none" else stroke) for fill, stroke in drawing.paints)
            shape = next((color for color in paints if color is not None and color.a > 0), None)
            if shape is not None:
                results.append(self.check(drawing.control, shape, "icon", 3.0, drawing.label))
        return results


@dataclass(frozen=True)
class FocusStop:
    """One Tab stop: its ring and the text it shows while it has focus."""

    id: int
    selector: str
    focus_visible: bool
    ring: str
    ratio: float | None
    fg: str | None
    bg: str | None
    passed: bool
    problem: str | None
    text: tuple[Result, ...]


def focus_stop(raw: dict) -> FocusStop:
    """The focused element's ring must show, and reach 3:1 against what lies behind it, which
    is the parent's background when the ring is outside the element."""
    snapshot = Snapshot(raw["snapshot"])
    element = snapshot.root
    outline = raw["outline"]
    width, offset = _pixels(outline["width"]), _pixels(outline["offset"])
    common = {
        "id": raw["id"],
        "selector": snapshot.selector(element),
        "focus_visible": raw["focusVisible"],
        "ring": f"{outline['style']} {width:g}px {outline['color']}",
        "text": tuple(snapshot.audit_text()[0]),
    }
    if outline["style"] == "none" or width <= 0:
        return FocusStop(**common, ratio=None, fg=None, bg=None, passed=False, problem="no outline")
    if outline["style"] == "auto":
        return FocusStop(
            **common,
            ratio=None,
            fg=None,
            bg=None,
            passed=True,
            problem="browser ring (outline-style: auto), not measured",
        )
    color = parse_color(outline["color"])
    if color is None:
        return FocusStop(
            **common, ratio=None, fg=None, bg=None, passed=False, problem=f"unknown outline color {outline['color']}"
        )
    parent = snapshot.nodes[element].parent
    behind = snapshot.backdrop(parent if offset >= 0 and parent is not None else element).color
    ratio = contrast(over(color, behind), behind)
    return FocusStop(
        **common,
        ratio=floor2(ratio),
        fg=to_hex(color),
        bg=to_hex(behind),
        passed=ratio >= 3,
        problem=None if ratio >= 3 else "ring below 3:1",
    )


# The checks of a page in the browser.


def snapshot(target: Page | Locator) -> Snapshot:
    """The elements of the page's body, or of the one element that a locator finds."""
    if isinstance(target, Locator):
        return Snapshot(target.evaluate(SNAPSHOT_JS))
    return Snapshot(target.evaluate(SNAPSHOT_JS, None))


def unique(results: list[Result]) -> list[Result]:
    seen: set[str] = set()
    out = []
    for result in results:
        if result.key not in seen:
            seen.add(result.key)
            out.append(result)
    return out


@dataclass(frozen=True)
class PageAudit:
    results: list[Result]
    skipped: list[Skip]

    @property
    def failing(self) -> list[Result]:
        return [result for result in self.results if not result.passed]

    @property
    def estimates(self) -> list[Result]:
        return [result for result in self.results if result.estimate is not None]


def audit_page(page: Page) -> PageAudit:
    """The text and the drawings of the page as it rests; then each closed menu that shows,
    opened, as its content is hidden until then."""
    rest = snapshot(page)
    text, skipped = rest.audit_text()
    results = text + rest.audit_icons()
    for raw in page.evaluate(OPEN_MENUS_JS):
        menu = Snapshot(raw)
        results += menu.audit_text()[0] + menu.audit_icons()
    return PageAudit(unique(results), skipped)


def walk_focus(page: Page, limit: int = 200) -> list[FocusStop]:
    """Each stop that Tab reaches from the top of the page, until the focus leaves the page
    or comes back to an element it was on. Each is read once the transitions that the focus
    started have ended: the 404 page's cards fade to another background, and a reader sees
    the colors they end on."""
    stops: list[FocusStop] = []
    seen: set[int] = set()
    for _ in range(limit):
        page.keyboard.press("Tab")
        page.evaluate(SETTLE_JS)
        raw = page.evaluate(FOCUS_JS)
        if raw is None or raw["id"] in seen:
            break
        seen.add(raw["id"])
        stops.append(focus_stop(raw))
    return stops


def hovered(page: Page, control: Locator) -> Snapshot:
    """A control under the pointer, once the transitions that the hover started have ended."""
    control.hover()
    page.evaluate(SETTLE_JS)
    return snapshot(control)


# Reports.


def format_results(title: str, results: list[Result]) -> str:
    """A failure report: one line for each element, with its ratio and the ratio it needs."""
    lines = [title]
    for r in results:
        what = (
            "icon" if r.kind == "icon" else ("gradient text " if r.kind == "gradient" else "") + f"{r.size}/{r.weight}"
        )
        note = f"  (estimate: background image on {r.estimate.selector})" if r.estimate else ""
        lines.append(
            f'  {r.ratio:.2f} < {r.required:g}  fg {r.fg} on bg {r.bg}  {what}  {r.selector}  "{r.text}"{note}'
        )
    return "\n".join(lines)


def format_rings(title: str, stops: list[FocusStop]) -> str:
    lines = [title]
    for stop in stops:
        ratio = "-" if stop.ratio is None else f"{stop.ratio:.2f}"
        behind = f" on {stop.bg}" if stop.bg else ""
        lines.append(f"  {ratio} < 3  {stop.problem}  {stop.ring}{behind}  {stop.selector}")
    return "\n".join(lines)


def save_report(folder: str, name: str, **data) -> Path:
    """The measurements of a failed check, as JSON beside its trace."""
    path = Path(folder) / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, default=lambda value: asdict(value)))
    return path
