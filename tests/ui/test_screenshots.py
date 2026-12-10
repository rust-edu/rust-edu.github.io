"""Full-page screenshots of the key pages, on a desktop and a phone, in both themes, into
screenshots/<SHOTS_LABEL>/ (default: current), to compare a change by eye: say,
`make screenshots SHOTS_LABEL=before`, then the change, then `SHOTS_LABEL=after`. Each file is
<page>-<desktop|mobile>-<light|dark>.png. No assertion compares pixels. Only `-m screenshots`
runs them. The folder is conftest.py's shots_folder, whose label it checks before a run starts."""

from pathlib import Path

import pytest
from playwright.sync_api import Page

from lib.variants import Variant
from pages import PAGES, Target, open_page, page_id

pytestmark = pytest.mark.screenshots


# Still pictures: no motion, and the phone at twice the pixels of its width, which is enough to
# judge it and keeps the files small.
@pytest.fixture(scope="session")
def browser_context_args(browser_context_args: dict, variant: Variant) -> dict:
    still = {"reduced_motion": "reduce"}
    if variant.device == "mobile":
        still["device_scale_factor"] = 2
    return {**browser_context_args, **still}


@pytest.mark.parametrize("target", PAGES, ids=page_id)
def test_screenshot(page: Page, target: Target, variant: Variant, shots_folder: Path) -> None:
    open_page(page, target)
    path = shots_folder / f"{target.name}-{variant.device}-{variant.theme}.png"
    page.screenshot(path=path, full_page=True, animations="disabled", caret="hide")
    print(f"screenshot: {path}")
