"""The four variants of the browser that each check of a page runs in: the light and the dark
theme of the system, on a desktop and on a phone."""

from dataclasses import dataclass


@dataclass(frozen=True)
class Variant:
    theme: str  # the system's color scheme: light or dark
    device: str  # desktop (1280x800) or mobile (a Pixel 7 at 390x844)

    @property
    def id(self) -> str:
        return f"{self.theme}-{self.device}"

    def context_args(self, devices: dict) -> dict:
        """The options of a browser context for this variant, from Playwright's devices."""
        # A device's own browser type cannot change the browser: only its options count.
        name, (width, height) = ("Desktop Chrome", (1280, 800)) if self.device == "desktop" else ("Pixel 7", (390, 844))
        options = {key: value for key, value in devices[name].items() if key != "default_browser_type"}
        return {**options, "viewport": {"width": width, "height": height}, "color_scheme": self.theme}


VARIANTS = tuple(Variant(theme, device) for device in ("desktop", "mobile") for theme in ("light", "dark"))
