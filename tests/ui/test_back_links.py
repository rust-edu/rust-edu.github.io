"""The ways back: the 404 page's "Go back" button, which only a visitor from another page of the
site sees, and the links from each news post to the news list. They do not depend on the
theme: the light variants cover them."""

import re

import pytest
from playwright.sync_api import Page, expect

from pages import NOT_FOUND, NOT_FOUND_FROM_NEWS, open_page

pytestmark = pytest.mark.light_only


def go_back(page: Page):
    return page.get_by_role("button", name="Go back", include_hidden=True)


def test_the_404_page_opened_directly_has_no_go_back_button(page: Page) -> None:
    open_page(page, NOT_FOUND)
    # In the page, hidden: the band's first link leads home instead.
    expect(go_back(page)).to_be_attached()
    expect(go_back(page)).to_be_hidden()
    expect(page.get_by_role("link", name="Back to home")).to_be_visible()


def test_the_404_page_reached_from_the_news_goes_back_to_them(page: Page) -> None:
    open_page(page, NOT_FOUND_FROM_NEWS)
    button = go_back(page)
    expect(button).to_be_visible()
    button.click()
    expect(page).to_have_url(re.compile(r"/news/$"))
    expect(page.get_by_role("heading", level=1)).to_have_text("News")


def test_each_news_post_links_back_to_the_news(page: Page) -> None:
    page.goto("/news/")
    posts = page.locator(".news-list").get_by_role("link")
    expect(posts.first).to_be_visible()
    paths = [href for href in (post.get_attribute("href") for post in posts.all()) if href]
    assert paths, "posts listed on /news/"
    for path in paths:
        response = page.goto(path)
        assert response is not None and response.status == 200, f"status of {path}"
        for name in ("All news", "Back to all news"):
            link = page.get_by_role("link", name=name, exact=True)
            expect(link, f"{name} on {path}").to_be_visible()
            expect(link, f"{name} on {path}").to_have_attribute("href", "/news/")
    # And the first of them leads there.
    page.get_by_role("link", name="All news", exact=True).click()
    expect(page).to_have_url(re.compile(r"/news/$"))
