"""The pages that the checks and the screenshots visit, and how to open one."""

from dataclasses import dataclass
from urllib.parse import urlsplit

from playwright.sync_api import Page


@dataclass(frozen=True)
class Target:
    name: str  # names the screenshots, and the checks of the page in a report
    path: str
    status: int = 200
    # A page of the site that the visitor comes from, which some pages tell apart.
    came_from: str | None = None


# One page of each template, and a missing page for the 404 one.
PAGES = (
    Target("home", "/"),
    Target("news", "/news/"),
    Target("news-campus-tour", "/news/campus-tour/"),
    Target("resources", "/resources/"),
    Target("workshop", "/workshop/"),
    Target("not-found", "/no-such-page/", 404),
)
# The pages by name, for the checks of one of them.
PAGE = {target.name: target for target in PAGES}
NOT_FOUND = PAGE["not-found"]
# The 404 page as a visitor from another page of the site sees it: its script then shows the
# "Go back" button, on the band, which the page opened directly hides.
NOT_FOUND_FROM_NEWS = Target("not-found-from-news", NOT_FOUND.path, NOT_FOUND.status, came_from="/news/")
# The pages whose colors are checked, at rest, focused and under the pointer: the key pages,
# and the 404 page with its way back.
CHECKED = (*PAGES, NOT_FOUND_FROM_NEWS)

# Checks measure what the page paints: they wait for its fonts and its pictures.
_READY_JS = """async () => {
    await document.fonts.ready;
    await Promise.all([...document.images].map((image) => image.decode().catch(() => {})));
}"""


def page_id(target: Target) -> str:
    return target.name


def open_page(page: Page, target: Target) -> None:
    """Open a page, check that the preview served it, and wait for its fonts and pictures.

    For a target that the visitor comes to from another page, that page is opened first, and
    its own script goes on to the target, as a link of the site would: the target has that
    page as its referrer and in its history."""
    if target.came_from is None:
        response = page.goto(target.path)
    else:
        page.goto(target.came_from)
        with page.expect_response(
            lambda r: r.request.is_navigation_request() and urlsplit(r.url).path == target.path
        ) as navigation:
            page.evaluate("(path) => location.assign(path)", target.path)
        response = navigation.value
        page.wait_for_url(f"**{target.path}")
    assert response is not None, f"no response for {target.path}"
    assert response.status == target.status, f"status of {target.path}: {response.status}, not {target.status}"
    page.evaluate(_READY_JS)
