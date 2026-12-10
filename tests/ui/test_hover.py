"""The colors that the pointer brings: each link and button that the stylesheet recolors on
hover, under the pointer, meets WCAG 2.x AA, its text 4.5:1 (3:1 when large) and its drawing
3:1, against what then lies behind it."""

import pytest
from playwright.sync_api import Page, expect

from lib.audit import Result, Skip, format_results, hovered, save_report, unique
from lib.variants import Variant
from pages import CHECKED, NOT_FOUND, Target, open_page, page_id

# The controls whose hover the stylesheet styles, by the selectors it styles them with. In the
# content: the next steps of the home and 404 pages, the ways back of a post and of the 404
# page, the rows of the news, and the 404 page's cards.
IN_CONTENT = (
    ".site-hero > p:last-child a",
    ".back-link :is(a, button)",
    ".news-list a",
    ".not-found-links a",
)
# Around it: the menu's links, the feeds' buttons or their menu's, the theme button, and the
# footer's links.
AROUND = (
    ".site-nav > ul a",
    ".site-nav > .feed-badge",
    ".feed-menu summary",
    ".theme-toggle",
    ".site-footer a",
)
# And the other links of the content, which take the hover color of every link: those of
# /news/ to the feeds, of the 404 page's note, and of the text of a page or a post. The
# controls of the content above are left out, as they are hovered already.
LINKS = f"main a:not({', '.join(IN_CONTENT)})"
HOVERED = (*AROUND, *IN_CONTENT, LINKS)
# The feeds' buttons in their menu, which a narrow screen opens from the bar.
IN_MENU = ".feed-menu[open] div a"
# The pages whose colors are checked, but the 404 page only as a visitor from /news/ sees it,
# which shows all that the page opened directly shows, and the "Go back" button too.
HOVER_PAGES = tuple(target for target in CHECKED if target != NOT_FOUND)

# The controls that each page must show, so that a template or a class that changes its name
# cannot take them out of this check unseen. Each group needs one or more of its selectors'
# controls: the feeds are buttons on a desktop and a menu on a phone.
EVERY_PAGE = (
    (".site-nav > ul a",),
    (".site-nav > .feed-badge", ".feed-menu summary"),
    (".theme-toggle",),
    (".site-footer a",),
)
ON_PAGE = {
    "home": ((".site-hero > p:last-child a",),),
    "news": ((".news-list a",), (LINKS,)),
    "news-campus-tour": ((".back-link :is(a, button)",),),
    "resources": ((LINKS,),),
    "workshop": ((LINKS,),),
    "not-found-from-news": (
        (".site-hero > p:last-child a",),
        (".not-found-links a",),
        (".back-link :is(a, button)",),
    ),
}


@pytest.mark.parametrize("target", HOVER_PAGES, ids=page_id)
def test_hovered_links_and_buttons_meet_aa(page: Page, target: Target, variant: Variant, output_path: str) -> None:
    open_page(page, target)
    results: list[Result] = []
    skipped: list[Skip] = []
    not_hovered: list[str] = []
    not_measured: list[str] = []
    count: dict[str, int] = {}

    def hover_each(selector: str) -> None:
        for control in page.locator(selector).filter(visible=True).all():
            shown = hovered(page, control)
            count[selector] = count.get(selector, 0) + 1
            where = shown.selector(shown.root)
            if not shown.hovered:
                not_hovered.append(where)
            text, skips = shown.audit_text()
            measured = text + shown.audit_icons()
            if not measured:
                not_measured.append(where)
            results.extend(measured)
            skipped.extend(skips)

    for selector in HOVERED:
        hover_each(selector)
    # Last, as an open menu covers the page until it closes: its buttons, under the pointer.
    for summary in page.locator(".feed-menu summary").filter(visible=True).all():
        summary.click()
        expect(page.locator(IN_MENU).first).to_be_visible()
        hover_each(IN_MENU)

    missing = [
        " or ".join(group) for group in EVERY_PAGE + ON_PAGE[target.name] if not any(count.get(s) for s in group)
    ]
    assert not missing, f"controls not found on {target.path}: " + "; ".join(missing)
    assert not not_hovered, "not under the pointer after a hover: " + ", ".join(not_hovered)
    assert not not_measured, "hovered, but no text or drawing measured: " + ", ".join(not_measured)
    assert not skipped, "hovered, but not measured: " + "; ".join(
        f'{s.selector} "{s.text}": {s.reason}' for s in skipped
    )
    results = unique(results)
    failing = [result for result in results if not result.passed]
    if failing:
        save_report(output_path, "hover.json", results=results)
    assert not failing, format_results(
        f"{len(failing)} below AA when hovered on {target.path} ({variant.id}):", failing
    )
