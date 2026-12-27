"""Uses the browser version like a person, in real browsers and with a running server:

    python -m pip install pytest playwright segno
    python -m playwright install chromium firefox webkit
    bash scripts/build_web.sh
    TEST_SERVER=http://127.0.0.1:8000 TEST_TOKEN=<API_AUTH_TOKEN of that test server> \
        python -m pytest apps/mobile/integration_test/browser_test.py

TEST_BROWSERS=chrome uses the installed Chrome. TEST_PICTURES=<folder> keeps pictures.
"""
import os
import re
from pathlib import Path

import pytest

sync_api = pytest.importorskip("playwright.sync_api")
expect = sync_api.expect

SERVER = os.getenv("TEST_SERVER", "").rstrip("/")
TOKEN = os.getenv("TEST_TOKEN", "")
PICTURES = os.getenv("TEST_PICTURES")
BROWSERS = os.getenv("TEST_BROWSERS", "chromium,firefox,webkit").split(",")
QR_ADDRESS = "https://xn--80ak6aa92e.com/login"
# The places that a page may ask besides its own server.
OUTSIDE = {"api.pwnedpasswords.com"}

pytestmark = pytest.mark.skipif(not SERVER, reason="TEST_SERVER is not set")
expect.set_options(timeout=15_000)


@pytest.fixture(scope="session", params=BROWSERS)
def browser(request, tmp_path_factory):
    with sync_api.sync_playwright() as playwright:
        name = request.param
        if name in ("chromium", "chrome"):
            film = tmp_path_factory.mktemp("camera") / "code.y4m"
            film.write_bytes(_film_of_a_code())
            started = playwright.chromium.launch(
                channel="chrome" if name == "chrome" else None,
                args=["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream",
                      f"--use-file-for-fake-video-capture={film}"])
        else:
            started = getattr(playwright, name).launch()
        yield started
        started.close()


class Page:
    """One person with one device."""

    def __init__(self, browser, **options):
        self.name = browser.browser_type.name
        self.context = browser.new_context(**{"viewport": {"width": 1366, "height": 860}, "locale": "uk-UA"} | options)
        self.page = self.context.new_page()
        self.problems, self.outside = [], set()
        self.page.on("pageerror", lambda error: self.problems.append(str(error)))
        self.page.on("console", lambda message: self.problems.append(message.text) if message.type == "error" else None)
        self.page.on("request", self._remember)
        self.page.add_init_script(
            "addEventListener('securitypolicyviolation',"
            " (event) => console.error(`Refused by the policy: ${event.violatedDirective} ${event.blockedURI}`))")

    def _remember(self, request):
        host = re.match(r"https?://([^/]+)", request.url)
        if host and host[1] != SERVER.split("//")[1]:
            self.outside.add(host[1])

    def open(self, path="/dashboard"):
        self.page.goto(f"{SERVER}/#{path}")
        self.page.locator("#start").wait_for(state="detached", timeout=60_000)

    def press(self, name, **options):
        self.page.get_by_role("button", name=name, **options).first.click()

    def shows(self, text):
        expect(self.page.get_by_text(text).first).to_be_attached()

    def write(self, field, text):
        """Types like a person: Flutter looks at the keys and not at the value."""
        field.click()
        self.page.keyboard.press("ControlOrMeta+A")
        self.page.keyboard.insert_text(text)

    def connect(self, token=TOKEN):
        self.open("/settings")
        self.write(self.page.get_by_label("Токен доступу").first, token)
        self.press("Зберегти й перевірити")

    def picture(self, name):
        if PICTURES:
            Path(PICTURES).mkdir(parents=True, exist_ok=True)
            self.page.wait_for_timeout(1200)
            self.page.screenshot(path=f"{PICTURES}/web-{self.name}-{name}.png")


@pytest.fixture
def person(browser):
    people = []

    def create(**options):
        people.append(Page(browser, **options))
        return people[-1]

    yield create
    for page in people:
        page.context.close()


def test_the_page_opens_without_errors_and_asks_nobody_else(person):
    me = person()
    me.open()
    me.shows("Почніть із першої перевірки")
    me.picture("overview")
    assert me.problems == [] and me.outside == set()
    assert me.page.title() == "AI Guardian"


def test_a_check_survives_a_new_start_and_a_second_tab(person):
    me = person()
    me.open("/link")
    me.write(me.page.get_by_role("textbox").first, "https://paypa1-secure.com/login?token=secret")
    me.page.keyboard.press("Enter")
    me.shows("Підозріло")
    me.picture("link")
    me.page.reload()
    me.open("/history")
    me.shows("paypa1-secure.com")
    stored = me.page.evaluate("JSON.stringify(localStorage)")
    assert "paypa1-secure.com" in stored and "token=secret" not in stored
    # Somebody else at another device sees nothing of it.
    other = person()
    other.open("/history")
    other.shows("Історія загроз")
    assert other.page.get_by_text("paypa1-secure.com").count() == 0
