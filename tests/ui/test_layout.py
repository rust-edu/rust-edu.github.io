"""The layout: no sideways scroll on a narrow screen or with large text, a menu that stays in
view, and the skip link and focus outlines that a keyboard needs. Layout does not depend on the
theme: the light variants, desktop and phone, cover it."""

import re

import pytest
from playwright.sync_api import Page, expect

from lib.colors import parse_color
from pages import PAGE, PAGES, Target, open_page, page_id

pytestmark = pytest.mark.light_only

# The page's widths, and each element of the body with its box's right edge, its parent, and
# whether it clips or scrolls what overflows it.
_OVERFLOW_JS = """() => {
    const root = document.scrollingElement;
    const numbers = new Map();
    const elements = [];
    for (const element of [document.body, ...document.body.querySelectorAll("*")]) {
        numbers.set(element, elements.length);
        const rect = element.getBoundingClientRect();
        elements.push({
            parent: numbers.has(element.parentElement) ? numbers.get(element.parentElement) : null,
            tag: element.localName,
            classes: [...element.classList],
            right: rect.right,
            width: rect.width,
            overflowX: getComputedStyle(element).overflowX,
        });
    }
    return { scrollWidth: root.scrollWidth, clientWidth: root.clientWidth, elements };
}"""

# The header after a scroll: its position, its menu's box, and whether the menu's first link is
# what a click at its middle would reach.
_HEADER_JS = """(header) => {
    const nav = header.querySelector(".site-nav").getBoundingClientRect();
    const link = header.querySelector(".site-nav a").getBoundingClientRect();
    const hit = document.elementFromPoint(link.left + link.width / 2, link.top + link.height / 2);
    return {
        position: getComputedStyle(header).position,
        navTop: nav.top,
        navBottom: nav.bottom,
        innerHeight: window.innerHeight,
        linkOnTop: !!hit && !!hit.closest(".site-nav a"),
    };
}"""

# The focused element: whether it is a link of the menu, and its outline.
_FOCUSED_JS = """() => {
    const element = document.activeElement;
    const style = getComputedStyle(element);
    return {
        menu: element.matches(".site-nav > ul a"),
        text: element.textContent.trim(),
        focusVisible: element.matches(":focus-visible"),
        style: style.outlineStyle,
        width: style.outlineWidth,
        color: style.outlineColor,
    };
}"""


def overflow(page: Page) -> tuple[int, int, list[str]]:
    """The page's scroll width and window width, and the elements that stick out past the
    window's right edge, outside any box that scrolls or clips them: the first 8."""
    found = page.evaluate(_OVERFLOW_JS)
    elements, width = found["elements"], found["clientWidth"]

    def clipped(index: int) -> bool:
        parent = elements[index]["parent"]
        # Up to the body, whose own overflow is the page's.
        while parent is not None and parent != 0:
            if elements[parent]["overflowX"] != "visible":
                return True
            parent = elements[parent]["parent"]
        return False

    culprits = [
        "".join([element["tag"], *("." + name for name in element["classes"])])
        + f" right={round(element['right'])} width={round(element['width'])}"
        for index, element in enumerate(elements)
        if index > 0 and element["width"] > 0 and element["right"] > width + 0.5 and not clipped(index)
    ]
    return found["scrollWidth"], width, culprits[:8]


@pytest.mark.parametrize("target", PAGES, ids=page_id)
def test_no_horizontal_scroll_at_320px_wide(page: Page, target: Target) -> None:
    page.set_viewport_size({"width": 320, "height": 640})
    open_page(page, target)
    scroll_width, client_width, culprits = overflow(page)
    assert scroll_width <= client_width, f"wider than 320px: {'; '.join(culprits)}"


# The browser's text size at 200% (32px instead of 16px), as a reader sets it: rem and the rem
# of media queries grow with it, unlike a font-size set on the root by a style.
@pytest.mark.parametrize("target", PAGES, ids=page_id)
def test_no_horizontal_scroll_with_text_at_200_percent(page: Page, target: Target) -> None:
    session = page.context.new_cdp_session(page)
    session.send("Page.setFontSizes", {"fontSizes": {"standard": 32, "fixed": 26}})
    open_page(page, target)
    expect(page.locator("html")).to_have_css("font-size", "32px")
    scroll_width, client_width, culprits = overflow(page)
    width = page.viewport_size["width"]
    assert scroll_width <= client_width, f"wider than {width}px at 200% text: {'; '.join(culprits)}"


def test_the_header_or_at_least_its_menu_stays_in_view_as_the_page_scrolls(page: Page) -> None:
    open_page(page, PAGE["news-campus-tour"])  # a long post
    page.evaluate("() => window.scrollTo(0, 1500)")
    page.wait_for_function("() => window.scrollY > 500")
    header = page.get_by_role("banner").evaluate(_HEADER_JS)
    assert header["position"] == "sticky"
    assert header["navTop"] >= 0, "menu below the top of the window"
    assert header["navBottom"] <= header["innerHeight"], "menu above the bottom of the window"
    assert header["linkOnTop"], "the menu's first link is on top of the page"


def test_the_skip_link_shows_on_focus_and_leads_to_the_content(page: Page) -> None:
    open_page(page, PAGE["resources"])
    skip = page.get_by_role("link", name="Skip to content")
    before = skip.bounding_box()
    assert before is not None and before["y"] + before["height"] <= 0, f"the skip link waits above the page: {before}"

    page.keyboard.press("Tab")
    expect(skip).to_be_focused()
    expect(skip).to_be_in_viewport(ratio=1)
    shown = skip.bounding_box()
    assert shown is not None and shown["y"] >= 0, f"the skip link shows in full: {shown}"

    page.keyboard.press("Enter")
    expect(page).to_have_url(re.compile(r"#main$"))
    main = page.get_by_role("main")
    expect(main).to_be_in_viewport()
    main_box, header_box = main.bounding_box(), page.get_by_role("banner").bounding_box()
    assert main_box is not None and header_box is not None
    assert main_box["y"] >= header_box["y"] + header_box["height"] - 1, "the content starts below the header"


def test_menu_links_show_a_focus_outline_from_the_keyboard(page: Page) -> None:
    open_page(page, PAGE["home"])
    links = page.get_by_role("navigation", name="Main").get_by_role("list").get_by_role("link")
    count = links.count()
    assert count > 0
    outlines = []
    for _ in range(30):
        if len(outlines) >= count:
            break
        page.keyboard.press("Tab")
        focused = page.evaluate(_FOCUSED_JS)
        if focused["menu"]:
            outlines.append(focused)
    assert len(outlines) == count, "menu links reached by Tab"
    for outline in outlines:
        color = parse_color(outline["color"])
        assert outline["focusVisible"], outline["text"]
        assert outline["style"] != "none", outline["text"]
        assert float(outline["width"].removesuffix("px")) >= 1, outline["text"]
        assert color is not None and color.a > 0, f"{outline['text']}: {outline['color']}"
