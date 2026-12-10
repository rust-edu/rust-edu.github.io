"""Fixtures of the browser checks: the preview they run against, and the four variants of the
browser that each check runs in.

The checks run in Chromium, on a desktop and a phone, each in the light and the dark theme of
the system. A check that asks for a page runs in each variant, named in its id: light-desktop,
dark-desktop, light-mobile, dark-mobile. The checks of colors alone need no browser and no
preview.
"""

import os
import re
import signal
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

import pytest

from lib.variants import VARIANTS, Variant

# This folder, and the repository, whose tests/ui it is.
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
# The checks' own preview, which `make serve-ui` starts at UI_PORT, apart from `make serve`.
PORT = os.environ.get("UI_PORT", "1112")
# The folder of the screenshots in screenshots/, which `make screenshots SHOTS_LABEL=…` names.
SHOTS_LABEL = os.environ.get("SHOTS_LABEL") or "current"
_LABEL = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")
# The first start may pull the pinned image of edu-cms.
START_TIMEOUT = 180.0
POLL_INTERVAL = 0.5
STOP_TIMEOUT = 30.0
# The signals that stop a run as Ctrl-C does: an editor's stop button, `timeout`, a cancelled
# job, a closed terminal. Python's own handling of them ends the process at once, past the
# teardown that stops the preview, which would go on running, and the next run would use it.
_STOP_SIGNALS = (signal.SIGTERM, signal.SIGHUP)
# The preview is on this machine: no proxy of the environment or the system may answer for it.
_DIRECT = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def pytest_configure(config: pytest.Config) -> None:
    # The settings of the environment, checked before any preview or browser starts: a mistake
    # is one message and pytest's exit status for a usage error, not an error in each check.
    if not PORT.isdigit():
        raise pytest.UsageError(f"UI_PORT must be a port number, not {PORT!r}")
    if not _LABEL.fullmatch(SHOTS_LABEL):
        raise pytest.UsageError(f"SHOTS_LABEL must be letters, digits, '.', '_' or '-': {SHOTS_LABEL!r}")
    # pytest-playwright empties its output folder at each start, and keeps traces there: by
    # default this folder's test-results/, wherever pytest runs from, never another one.
    if getattr(config.option, "output", None) == "test-results":
        config.option.output = str(HERE / "test-results")


def _answers(url: str) -> bool:
    try:
        with _DIRECT.open(url, timeout=2):
            return True
    except urllib.error.HTTPError:
        # An error page is still a server that answers.
        return True
    except (urllib.error.URLError, OSError):
        return False


def _tail(log) -> str:
    log.seek(0)
    return log.read().decode(errors="replace")[-4000:]


def _alive(group: int) -> bool:
    try:
        os.killpg(group, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


def _stop(process: subprocess.Popen) -> None:
    """Stop the preview: SIGTERM to its whole process group, make and docker alike. make passes
    it to its child and waits for it; `docker run` passes it to the container, which
    `--init` hands to edu-cms, and waits until `--rm` has removed it. So the group is gone once
    the container is. SIGKILL only if it is not gone in time, as it would leave the container."""
    group = process.pid
    if _alive(group):
        os.killpg(group, signal.SIGTERM)
    deadline = time.monotonic() + STOP_TIMEOUT
    try:
        process.wait(timeout=STOP_TIMEOUT)
    except subprocess.TimeoutExpired:
        pass
    # make is gone; the docker client in the group may still be waiting on the container.
    while _alive(group) and time.monotonic() < deadline:
        time.sleep(POLL_INTERVAL)
    if _alive(group):
        os.killpg(group, signal.SIGKILL)
        process.wait()


@pytest.fixture(scope="session")
def ui_server():
    """The preview with drafts at UI_PORT. One that already answers there is used as is; one
    that this starts, `make serve-ui` in a process group of its own, it stops at the end, also
    when the run is stopped by a signal."""
    url = f"http://127.0.0.1:{PORT}"
    if _answers(url):
        yield url
        return
    # While the preview is this run's, a stop signal ends the run as Ctrl-C does, through the
    # teardown below. pytest runs fixtures in its main thread, where Python takes signals. A
    # signal that the run was told to ignore, as `nohup` does, stays ignored.
    previous = {number: signal.getsignal(number) for number in _STOP_SIGNALS}
    for number, handler in previous.items():
        if handler == signal.SIG_DFL:
            signal.signal(number, signal.default_int_handler)
    try:
        with tempfile.TemporaryFile() as log:
            yield from _serve(url, log)
    finally:
        for number, handler in previous.items():
            signal.signal(number, signal.SIG_DFL if handler is None else handler)


def _serve(url: str, log):
    process = subprocess.Popen(
        ["make", "-C", str(ROOT), "serve-ui", f"UI_PORT={PORT}"],
        stdin=subprocess.DEVNULL,
        stdout=log,
        stderr=subprocess.STDOUT,
        start_new_session=True,
    )
    try:
        deadline = time.monotonic() + START_TIMEOUT
        while not _answers(url):
            # The wait for make is the interval between two polls, and notices it stop.
            try:
                status = process.wait(timeout=POLL_INTERVAL)
            except subprocess.TimeoutExpired:
                if time.monotonic() > deadline:
                    raise RuntimeError(
                        f"`make serve-ui` did not answer at {url} in {START_TIMEOUT:g}s:\n{_tail(log)}"
                    ) from None
                continue
            raise RuntimeError(
                f"`make serve-ui` stopped with status {status} before it answered at {url}:\n{_tail(log)}"
            )
        yield url
    finally:
        # A second stop signal must not cut this short, as it would leave the container.
        for number in _STOP_SIGNALS:
            signal.signal(number, signal.SIG_IGN)
        _stop(process)


@pytest.fixture(scope="session")
def base_url(pytestconfig: pytest.Config, request: pytest.FixtureRequest) -> str:
    """The site under test: the one that --base-url, PYTEST_BASE_URL or the base_url setting
    names, as pytest-playwright reads them; else the preview at UI_PORT, which starts only then."""
    given = pytestconfig.getoption("--base-url") or pytestconfig.getini("base_url")
    return given or request.getfixturevalue("ui_server")


@pytest.fixture(scope="session")
def shots_folder() -> Path:
    """screenshots/<SHOTS_LABEL>/ in this folder, for test_screenshots.py."""
    folder = HERE / "screenshots" / SHOTS_LABEL
    folder.mkdir(parents=True, exist_ok=True)
    return folder


@pytest.fixture(scope="session", params=VARIANTS, ids=lambda variant: variant.id)
def variant(request: pytest.FixtureRequest) -> Variant:
    return request.param


@pytest.fixture(scope="session")
def browser_context_args(browser_context_args: dict, playwright, variant: Variant) -> dict:
    return {**browser_context_args, **variant.context_args(playwright.devices)}


def pytest_collection_modifyitems(items: list[pytest.Item]) -> None:
    # Checks marked light_only or desktop_only are skipped in the other variants, so that a
    # report still shows them, as the same check in another theme or on another screen.
    for item in items:
        callspec = getattr(item, "callspec", None)
        variant = callspec.params.get("variant") if callspec else None
        if variant is None:
            continue
        if item.get_closest_marker("light_only") and variant.theme != "light":
            item.add_marker(pytest.mark.skip(reason="the same in both themes: the light variants cover it"))
        if item.get_closest_marker("desktop_only") and variant.device != "desktop":
            item.add_marker(pytest.mark.skip(reason="checked on the desktop only"))
