"""The theme button of layouts/layout.html, and the light-dark() tokens of static/style.css."""

import re

import pytest
from playwright.sync_api import Locator, Page, expect

from lib.colors import luminance, parse_color
from lib.variants import Variant

# The button's name says what a click does: the theme that the page does not show.
BUTTON_NAME = re.compile(r"^Switch to the (light|dark) theme$")
ANY_VALUE = re.compile(r".*")

# Each --color-* token of :root, resolved in the theme that the page shows.
_TOKENS_JS = """() => {
    const names = new Set();
    for (const sheet of document.styleSheets) {
        for (const rule of sheet.cssRules) {
            if (rule.selectorText === ":root") {
                for (const name of rule.style) {
                    if (name.startsWith("--color-")) {
                        names.add(name);
                    }
                }
            }
        }
    }
    const probe = document.createElement("span");
    document.body.append(probe);
    const values = {};
    for (const name of names) {
        probe.style.color = "var(" + name + ")";
        values[name] = getComputedStyle(probe).color;
    }
    probe.remove();
    return values;
}"""


def other(theme: str) -> str:
    return "light" if theme == "dark" else "dark"


def theme_button(page: Page) -> Locator:
    return page.get_by_role("button", name=BUTTON_NAME)


def tokens(page: Page) -> dict[str, str]:
    return page.evaluate(_TOKENS_JS)


def expect_shown(page: Page, theme: str) -> None:
    """The theme that the page shows: its logo, its button's drawing, and its paper. The two
    logos differ only in their address, which no role tells apart."""
    light_logo = page.locator('.site-logo img:not([src$="#dark"])')
    dark_logo = page.locator('.site-logo img[src$="#dark"]')
    sun = page.locator(".theme-toggle .sun")
    moon = page.locator(".theme-toggle .moon")
    shown, hidden = (dark_logo, light_logo) if theme == "dark" else (light_logo, dark_logo)
    expect(shown).to_be_visible()
    expect(hidden).to_be_hidden()
    expect(moon if theme == "dark" else sun).to_be_visible()
    expect(sun if theme == "dark" else moon).to_be_hidden()
    paper = parse_color(page.evaluate("() => getComputedStyle(document.body).backgroundColor"))
    assert paper is not None
    if theme == "dark":
        assert luminance(paper) < 0.1, f"luminance of the dark paper: {luminance(paper):.3f}"
    else:
        assert luminance(paper) > 0.7, f"luminance of the light paper: {luminance(paper):.3f}"


def expect_label(page: Page, shown: str) -> None:
    button = theme_button(page)
    label = f"Switch to the {other(shown)} theme"
    expect(button).to_have_attribute("aria-label", label)
    expect(button).to_have_attribute("title", label)


def stored_theme(page: Page) -> str | None:
    return page.evaluate("() => localStorage.getItem('theme')")


def test_the_button_switches_the_theme_names_the_next_and_keeps_the_choice(page: Page, variant: Variant) -> None:
    system = variant.theme
    html = page.locator("html")
    button = theme_button(page)

    page.goto("/")
    expect(button).to_be_visible()
    expect(html).not_to_have_attribute("data-theme", ANY_VALUE)
    expect_label(page, system)
    expect_shown(page, system)

    button.click()
    expect(html).to_have_attribute("data-theme", other(system))
    assert stored_theme(page) == other(system)
    expect_label(page, other(system))
    expect_shown(page, other(system))

    # The choice holds on the next page, set before the page paints.
    page.goto("/news/")
    expect(html).to_have_attribute("data-theme", other(system))
    expect_label(page, other(system))
    expect_shown(page, other(system))

    # And back: the choice is now the system's theme, still kept, across a reload too.
    button.click()
    expect(html).to_have_attribute("data-theme", system)
    assert stored_theme(page) == system
    expect_label(page, system)
    expect_shown(page, system)
    page.reload()
    expect(html).to_have_attribute("data-theme", system)
    expect_shown(page, system)


def test_the_button_works_from_the_keyboard(page: Page, variant: Variant) -> None:
    system = variant.theme
    html = page.locator("html")
    page.goto("/")
    theme_button(page).focus()
    page.keyboard.press("Enter")
    expect(html).to_have_attribute("data-theme", other(system))
    page.keyboard.press("Space")
    expect(html).to_have_attribute("data-theme", system)


def test_the_systems_dark_theme_gives_the_dark_tokens_and_data_theme_wins(page: Page) -> None:
    html = page.locator("html")
    page.goto("/")

    page.emulate_media(color_scheme="light")
    light = tokens(page)
    assert len(light) > 5, f"tokens found in :root: {sorted(light)}"
    expect_shown(page, "light")

    page.emulate_media(color_scheme="dark")
    expect(html).not_to_have_attribute("data-theme", ANY_VALUE)
    system_dark = tokens(page)
    expect_shown(page, "dark")
    expect_label(page, "dark")
    assert system_dark["--color-bg"] != light["--color-bg"]
    assert system_dark["--color-text"] != light["--color-text"]

    # data-theme="dark" on a light system: the same tokens as the dark system.
    page.emulate_media(color_scheme="light")
    expect_label(page, "light")
    page.evaluate("() => document.documentElement.setAttribute('data-theme', 'dark')")
    assert tokens(page) == system_dark
    expect_shown(page, "dark")

    # data-theme="light" on a dark system: the light tokens.
    page.emulate_media(color_scheme="dark")
    page.evaluate("() => document.documentElement.setAttribute('data-theme', 'light')")
    assert tokens(page) == light
    expect_shown(page, "light")


@pytest.mark.browser_context_args(java_script_enabled=False)
def test_without_javascript_the_button_stays_hidden_and_the_page_follows_the_system(
    page: Page, variant: Variant
) -> None:
    page.goto("/")
    # The button is in the page, hidden until its script shows it.
    button = page.get_by_role("button", name=BUTTON_NAME, include_hidden=True)
    expect(button).to_be_attached()
    expect(button).to_be_hidden()
    expect(page.locator("html")).not_to_have_attribute("data-theme", ANY_VALUE)
    logo = '.site-logo img[src$="#dark"]' if variant.theme == "dark" else '.site-logo img:not([src$="#dark"])'
    expect(page.locator(logo)).to_be_visible()
