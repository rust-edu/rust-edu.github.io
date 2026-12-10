"""The audit's arithmetic on pages described by hand, as the browser would describe them, with no
browser: backgrounds blended down to an opaque one, the text a reader sees, gradients, drawings
and focus rings."""

from lib.audit import Skip, Snapshot, css_escape, focus_stop
from lib.colors import contrast, mix, over, parse_color

WHITE = "rgb(255, 255, 255)"
CLEAR = "rgba(0, 0, 0, 0)"


def node(tag: str, parent: int | None = None, **style) -> dict:
    """An element as the browser's collect() gives it, with the defaults of an unstyled one."""
    return {
        "tag": tag,
        "id": "",
        "classes": [],
        "nth": 0,
        "parent": parent,
        "visible": True,
        "color": "rgb(0, 0, 0)",
        "textFill": "rgb(0, 0, 0)",
        "backgroundColor": CLEAR,
        "backgroundImage": "none",
        "backgroundClip": "border-box",
        "webkitBackgroundClip": "border-box",
        "opacity": "1",
        "fontSize": "16px",
        "fontWeight": "400",
    } | style


def run(element: int, data: str, *rects: tuple) -> dict:
    """A text node; its box is 50x20 on the screen unless given."""
    return {"element": element, "data": data, "rects": [list(rect) for rect in rects] or [[50, 20, 100, 40]]}


def snapshot(nodes: list, texts=(), icons=(), canvas=WHITE, scroll=(0, 0), root=0) -> Snapshot:
    return Snapshot(
        {
            "root": root,
            "hovered": False,
            "canvas": canvas,
            "scroll": list(scroll),
            "nodes": nodes,
            "texts": list(texts),
            "icons": list(icons),
        }
    )


def test_backgrounds_blend_down_to_the_first_opaque_one() -> None:
    page = snapshot(
        [
            node("body", backgroundColor="rgb(0, 0, 255)"),
            node("div", 0, backgroundColor=WHITE),
            node("p", 1, backgroundColor="rgba(0, 0, 0, 0.5)"),
            node("span", 2),
        ]
    )
    behind = page.backdrop(3)
    # Half black over white, and the blue below the white never shows.
    assert behind.color == (127.5, 127.5, 127.5, 1)
    assert behind.estimate is None


def test_with_no_opaque_background_the_canvas_is_behind() -> None:
    page = snapshot([node("body"), node("p", 0, backgroundColor="rgba(255, 0, 0, 0.5)")], canvas="rgb(0, 0, 0)")
    assert page.backdrop(1).color == (127.5, 0, 0, 1)


def test_a_background_image_on_the_way_makes_an_estimate() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node("div", 0, classes=["hero"], backgroundImage="linear-gradient(rgb(0, 0, 0), rgb(255, 255, 255))"),
            node("p", 1),
        ]
    )
    behind = page.backdrop(2)
    assert behind.color == (255, 255, 255, 1)
    assert behind.estimate is not None and behind.estimate.selector == "body > div.hero"


def test_selectors_stop_at_an_id_or_a_landmark() -> None:
    page = snapshot(
        [
            node("html"),
            node("body", 0),
            node("main", 1, id="main"),
            node("ul", 2, classes=["news-list", "wide", "third"]),
            node("li", 3, nth=2),
            node("a", 4),
            node("footer", 1, classes=["site-footer"]),
            node("a", 6),
        ]
    )
    assert page.selector(5) == "#main > ul.news-list.wide > li:nth-of-type(2) > a"
    assert page.selector(7) == "footer.site-footer > a"
    assert page.selector(0) == "html"


def test_ids_and_classes_are_escaped_as_css_does() -> None:
    assert css_escape("main") == "main"
    assert css_escape("2col") == "\\32 col"
    assert css_escape("-") == "\\-"
    assert css_escape("a:b") == "a\\:b"
    assert css_escape("café") == "café"


def test_large_text_is_24px_or_bold_from_18_66px() -> None:
    page = snapshot(
        [
            node("p", fontSize="24px"),
            node("p", fontSize="18.6667px", fontWeight="700"),
            node("p", fontSize="18.6667px", fontWeight="600"),
            node("p", fontSize="18px", fontWeight="700"),
        ]
    )
    assert [n.large for n in page.nodes] == [True, True, False, False]


def test_only_text_that_a_reader_sees_is_measured() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node("p", 0, color="rgb(118, 118, 118)", textFill="rgb(118, 118, 118)"),
            node("p", 0, visible=False),
            node("a", 0, classes=["skip-link"]),
            node("script", 0),
            node("svg", 0),
            node("title", 5),
            node("span", 0),
        ],
        texts=[
            run(1, "Two runs "),
            run(1, "of one paragraph"),
            run(2, "hidden"),
            # Above the page, where the skip link waits for focus.
            run(3, "Skip to content", (120, 30, 130, -40)),
            run(4, "var theme;"),
            run(6, "News feeds"),
            # No area: an empty inline box.
            run(7, "nothing", (0, 20, 10, 30)),
        ],
    )
    results, skipped = page.audit_text()
    assert [(r.text, r.fg, r.bg, r.ratio, r.required, r.passed) for r in results] == [
        ("Two runs of one paragraph", "#767676", "#ffffff", 4.54, 4.5, True)
    ]
    assert skipped == []


def test_the_skip_link_counts_once_it_is_scrolled_into_the_page() -> None:
    nodes = [node("body", backgroundColor=WHITE), node("a", 0)]
    above = snapshot(nodes, texts=[run(1, "Skip", (50, 20, 60, -10))])
    scrolled = snapshot(nodes, texts=[run(1, "Skip", (50, 20, 60, -10))], scroll=(0, 400))
    assert above.audit_text()[0] == []
    assert len(scrolled.audit_text()[0]) == 1


def test_large_text_needs_3_and_opacity_fades_it() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node("div", 0, opacity="0.5"),
            node("h1", 1, fontSize="32px", fontWeight="700"),
        ],
        texts=[run(2, "Title")],
    )
    [result] = page.audit_text()[0]
    # Black at half opacity on white draws a gray of 127.5: 3.97:1, enough for large text only.
    assert (result.required, result.ratio, result.passed) == (3.0, 3.97, True)
    assert result.fg == "#000000"


def test_gradient_text_counts_at_its_weakest_color() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node(
                "em",
                0,
                color=CLEAR,
                textFill=CLEAR,
                backgroundImage="linear-gradient(90deg, rgb(0, 0, 0), rgb(118, 118, 118))",
                backgroundClip="text",
            ),
            node("b", 1),
        ],
        texts=[run(1, "gradient"), run(2, "inner")],
    )
    results, _ = page.audit_text()
    assert [(r.kind, r.fg, r.bg, r.ratio, r.required, r.passed) for r in results] == [
        ("gradient", "#767676", "#ffffff", 4.54, 4.5, True),
        ("gradient", "#767676", "#ffffff", 4.54, 4.5, True),
    ]


def gradient_text(image: str, background: str = WHITE) -> Snapshot:
    """A page with one word painted by a gradient."""
    return snapshot(
        [
            node("body", backgroundColor=background),
            node("em", 0, color=CLEAR, textFill=CLEAR, backgroundImage=image, backgroundClip="text"),
        ],
        texts=[run(1, "gradient")],
    )


def test_a_gradient_of_legacy_colors_is_interpolated_in_srgb_and_any_other_in_oklab() -> None:
    # From red to blue on black: in sRGB, the purple between them is the weakest; in OKLab, the
    # default as soon as one stop is not a legacy color, no step is darker than the blue end.
    legacy = gradient_text("linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255))", "rgb(0, 0, 0)")
    modern = gradient_text("linear-gradient(90deg, color(srgb 1 0 0), color(srgb 0 0 1))", "rgb(0, 0, 0)")
    named = gradient_text("linear-gradient(90deg in oklab, rgb(255, 0, 0), rgb(0, 0, 255))", "rgb(0, 0, 0)")
    [srgb], [oklab], [also_oklab] = (page.audit_text()[0] for page in (legacy, modern, named))
    assert srgb.ratio < 2.2 and srgb.fg != "#0000ff"
    assert (oklab.fg, oklab.ratio) == ("#0000ff", 2.44)
    assert (also_oklab.fg, also_oklab.ratio) == ("#0000ff", 2.44)


def test_a_gradient_in_another_space_is_not_measured_but_said() -> None:
    page = gradient_text("linear-gradient(90deg in oklch longer hue, rgb(0, 0, 255), rgb(255, 0, 0))")
    results, skipped = page.audit_text()
    assert results == []
    assert [s.reason for s in skipped] == ["gradient interpolated in oklch, not measured"]


def test_the_weakest_color_of_a_gradient_is_found_between_its_stops() -> None:
    # A gradient whose weakest color lies between two steps of eight: 8 steps found 3.21.
    first, second, behind = (parse_color(c) for c in ("rgb(226, 40, 20)", "rgb(12, 226, 116)", "rgb(34, 22, 77)"))
    weakest = min(contrast(over(mix(first, second, i / 4000), behind), behind) for i in range(4001))
    page = gradient_text("linear-gradient(90deg, rgb(226, 40, 20), rgb(12, 226, 116))", "rgb(34, 22, 77)")
    [result] = page.audit_text()[0]
    assert weakest <= result.ratio <= weakest + 0.001


def test_text_clipped_to_a_picture_is_not_measured_but_said() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node("em", 0, backgroundImage='url("paper.png")', webkitBackgroundClip="text"),
        ],
        texts=[run(1, "picture")],
    )
    results, skipped = page.audit_text()
    assert results == []
    assert skipped == [Skip("body > em", "picture", "background-clip: text with a picture")]


def test_a_drawing_counts_in_its_first_painted_shape() -> None:
    page = snapshot(
        [
            node("body", backgroundColor=WHITE),
            node("button", 0, backgroundColor="rgb(208, 62, 0)"),
            node("svg", 1),
            node("svg", 1, visible=False),
        ],
        icons=[
            {
                "svg": 2,
                "control": 1,
                "label": "Switch to the dark theme",
                "name": "sun",
                "rects": [[18, 18, 40, 40]],
                "paints": [["none", "none"], ["none", "rgb(255, 255, 255)"], ["rgb(0, 0, 0)", "none"]],
            },
            {
                "svg": 3,
                "control": 1,
                "label": None,
                "name": "moon",
                "rects": [[18, 18, 40, 40]],
                "paints": [["rgb(0, 0, 0)", "none"]],
            },
        ],
    )
    [result] = page.audit_icons()
    assert (result.kind, result.text, result.fg, result.bg, result.required) == (
        "icon",
        "Switch to the dark theme",
        "#ffffff",
        "#d03e00",
        3.0,
    )
    assert result.ratio == 4.8 and result.passed


def focus(outline: dict, nodes: list) -> dict:
    raw = snapshot(nodes, root=len(nodes) - 1)
    return {
        "id": 1,
        "focusVisible": True,
        "outline": outline,
        "snapshot": {
            "root": raw.root,
            "hovered": False,
            "canvas": WHITE,
            "scroll": [0, 0],
            "nodes": nodes,
            "texts": [],
            "icons": [],
        },
    }


def test_a_focus_ring_is_measured_against_its_parent() -> None:
    nodes = [node("nav", backgroundColor="rgb(251, 248, 243)"), node("a", 0, backgroundColor="rgb(0, 0, 0)")]
    stop = focus_stop(focus({"style": "solid", "width": "2px", "color": "rgb(167, 33, 69)", "offset": "2px"}, nodes))
    assert (stop.passed, stop.fg, stop.bg, stop.ring) == (True, "#a72145", "#fbf8f3", "solid 2px rgb(167, 33, 69)")
    assert stop.ratio is not None and stop.ratio >= 3


def test_a_focus_ring_inside_its_element_is_measured_on_it() -> None:
    nodes = [node("nav", backgroundColor=WHITE), node("a", 0, backgroundColor="rgb(0, 0, 0)")]
    stop = focus_stop(focus({"style": "solid", "width": "2px", "color": "rgb(20, 20, 20)", "offset": "-2px"}, nodes))
    assert (stop.passed, stop.bg, stop.problem) == (False, "#000000", "ring below 3:1")


def test_a_missing_ring_fails_and_the_browser_ring_is_noted() -> None:
    nodes = [node("body", backgroundColor=WHITE), node("a", 0)]
    missing = focus_stop(focus({"style": "none", "width": "0px", "color": "rgb(0, 0, 0)", "offset": "0px"}, nodes))
    auto = focus_stop(focus({"style": "auto", "width": "1px", "color": "rgb(16, 16, 16)", "offset": "0px"}, nodes))
    assert (missing.passed, missing.problem) == (False, "no outline")
    assert auto.passed and auto.problem == "browser ring (outline-style: auto), not measured"
