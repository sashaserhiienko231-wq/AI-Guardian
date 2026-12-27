"""Uses the browser version like a person, in real browsers and with a running server:

    python -m pip install pytest playwright segno
    python -m playwright install firefox webkit
    bash scripts/build_web.sh
    TEST_SERVER=http://127.0.0.1:8000 TEST_TOKEN=<API_AUTH_TOKEN of that test server> \
        python -m pytest apps/mobile/integration_test/browser_test.py

Chrome and Edge are the installed ones. TEST_BROWSERS=chrome,firefox leaves the others out,
and TEST_PICTURES=<folder> keeps pictures.
"""
import base64
import io
import json
import os
import re
from pathlib import Path

import pytest

segno = pytest.importorskip("segno")
sync_api = pytest.importorskip("playwright.sync_api")
expect = sync_api.expect

SERVER = os.getenv("TEST_SERVER", "").rstrip("/")
TOKEN = os.getenv("TEST_TOKEN", "")
PICTURES = os.getenv("TEST_PICTURES")
BROWSERS = os.getenv("TEST_BROWSERS", "chrome,msedge,firefox,webkit").split(",")
QR_SITE = "xn--80ak6aa92e.com"
QR_ADDRESS = f"https://{QR_SITE}/login"
PAGES = {
    "dashboard": "Огляд", "link": "Сканер посилань", "qr": "QR-сканер", "email": "Захист пошти",
    "password": "Центр паролів", "assistant": "AI-помічник", "learning": "Навчальний центр",
    "history": "Історія загроз", "settings": "Налаштування",
}
# The places that a page may ask besides its own server.
OUTSIDE = {"api.pwnedpasswords.com"}

pytestmark = pytest.mark.skipif(not SERVER, reason="TEST_SERVER is not set")
expect.set_options(timeout=15_000)


def _code(address):
    return segno.make(address, error="m", micro=False)


def _film_of_a_code(width=640, height=480, scale=8):
    """What the camera of the test sees: a dark code on white paper."""
    rows = [bytes(row) for row in _code(QR_ADDRESS).matrix]
    light = bytearray(b"\xeb" * (width * height))
    left, top = (width - len(rows) * scale) // 2, (height - len(rows) * scale) // 2
    for y in range(len(rows) * scale):
        for x in range(len(rows) * scale):
            if rows[y // scale][x // scale]:
                light[(top + y) * width + left + x] = 16
    frame = b"FRAME\n" + bytes(light) + b"\x80" * (width * height // 2)
    return f"YUV4MPEG2 W{width} H{height} F10:1 Ip A1:1 C420jpeg\n".encode() + frame * 10


@pytest.fixture(scope="session", params=BROWSERS)
def browser(request, tmp_path_factory):
    name = request.param
    with sync_api.sync_playwright() as playwright:
        if name in ("chrome", "msedge"):
            film = tmp_path_factory.mktemp("camera") / "code.y4m"
            film.write_bytes(_film_of_a_code())
            started = playwright.chromium.launch(channel=name, args=[
                "--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream",
                f"--use-file-for-fake-video-capture={film}"])
        else:
            started = getattr(playwright, name).launch()
        yield name, started, playwright.devices["iPhone 15" if name == "webkit" else "Pixel 7"]
        started.close()


class Page:
    """One person with one device."""

    def __init__(self, browser, **options):
        self.name, started, _ = browser
        self.press_on = "tap" if options.get("has_touch") else "click"
        self.context = started.new_context(**{"viewport": {"width": 1366, "height": 860}, "locale": "uk-UA"} | options)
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
        getattr(self.page.get_by_role("button", name=name, **options).first, self.press_on)()

    def find(self, text):
        """Some texts reach a screen reader as the name of an element."""
        return self.page.get_by_text(text).or_(self.page.locator(f'[aria-label*="{text}"]'))

    def shows(self, text):
        expect(self.find(text).first).to_be_attached()

    def write(self, field, text):
        """Types like a person. Flutter listens to a field a moment after the click
        and then puts its own text into it, so a lost word is typed again."""
        for _ in range(4):
            getattr(field, self.press_on)()
            self.page.wait_for_timeout(400)
            self.page.keyboard.press("ControlOrMeta+A")
            self.page.keyboard.insert_text(text)
            self.page.wait_for_timeout(200)
            if field.input_value() == text:
                return
        raise AssertionError(f"The field does not keep {text!r}")

    def check(self, address):
        self.open("/link")
        self.write(self.page.get_by_role("textbox").first, address)
        self.page.keyboard.press("Enter")

    def remembers(self, text):
        """Waits here and not in the page, which allows no code from outside."""
        for _ in range(100):
            if text in (self.page.evaluate("localStorage.getItem('flutter.history')") or ""):
                return
            self.page.wait_for_timeout(200)
        raise AssertionError(f"The history has no {text!r}")

    def connect(self, token=TOKEN):
        self.open("/settings")
        self.write(self.page.get_by_role("textbox", name="Токен доступу"), token)
        self.press("Зберегти й перевірити")

    def brightness(self):
        """0 is a black page and 255 a white one."""
        picture = base64.b64encode(self.page.screenshot()).decode()
        blank = self.context.new_page()
        value = blank.evaluate("""async (picture) => {
            const image = new Image();
            image.src = `data:image/png;base64,${picture}`;
            await image.decode();
            const canvas = document.createElement("canvas");
            canvas.width = canvas.height = 8;
            const context = canvas.getContext("2d");
            context.drawImage(image, 0, 0, 8, 8);
            const { data } = context.getImageData(0, 0, 8, 8);
            return data.filter((_, i) => i % 4 < 3).reduce((sum, value) => sum + value) / 192;
        }""", picture)
        blank.close()
        return value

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


def test_a_check_survives_a_new_start_and_belongs_to_one_browser(person):
    me = person()
    me.check("https://paypa1-secure.com/login?token=secret")
    me.shows("Підозріло")
    me.picture("link")
    me.page.reload()
    me.open("/history")
    me.shows("paypa1-secure.com")
    history = json.loads(me.page.evaluate("JSON.parse(localStorage.getItem('flutter.history'))"))
    assert [check["target"] for check in history["scans"]] == ["paypa1-secure.com"]
    assert "token=secret" not in me.page.evaluate("JSON.stringify(localStorage)")
    # Nothing was sent anywhere without a server.
    assert me.problems == [] and me.outside == set()

    other = person()
    other.open("/history")
    other.shows("Історія загроз")
    assert other.find("paypa1-secure.com").count() == 0


def test_a_phone_is_used_with_a_finger(person, browser):
    if browser[0] == "firefox":
        pytest.skip("Playwright knows no Firefox of a phone")
    # A screen reader presses the middle of a button that nobody sees. Then the page describes itself.
    reader = person(**browser[2])
    reader.open("/link")
    if browser[0] != "webkit":  # On Linux it does not pass for an iPhone, and a computer needs no button.
        reader.page.get_by_role("button", name="екранного диктора").tap(force=True)
    field = reader.page.get_by_role("textbox").first.bounding_box()
    reader.page.get_by_role("tab", name="Історія").tap()
    reader.shows("Історія загроз")

    # Everybody else touches what there is to see.
    me = person(**browser[2])
    me.open("/link")
    me.page.touchscreen.tap(field["x"] + field["width"] / 2, field["y"] + field["height"] / 2)
    me.write(me.page.locator("input:focus"), "https://paypa1-secure.com/login")
    me.page.keyboard.press("Enter")
    me.remembers("paypa1-secure.com")
    me.picture("phone")
    assert me.problems == [] and me.outside == set()


def test_the_page_survives_the_loss_of_its_graphics(person):
    """A phone takes them when it needs the memory. An empty page is a very small picture."""
    me = person()
    me.page.add_init_script("""
        globalThis.surfaces = [];
        globalThis.lose = (context) => context.getExtension('WEBGL_lose_context')?.loseContext();
        for (const canvas of [HTMLCanvasElement, globalThis.OffscreenCanvas].filter(Boolean)) {
            const getContext = canvas.prototype.getContext;
            canvas.prototype.getContext = function (kind, options) {
                const context = getContext.call(this, kind, options);
                if (context && kind.startsWith('webgl')) {
                    if (globalThis.none) lose(context);
                    surfaces.push(context);
                }
                return context;
            };
        }""")
    me.open("/link")
    if not me.page.evaluate("surfaces.length"):
        pytest.skip("This browser draws without WebGL here")
    me.page.wait_for_timeout(1000)
    whole = len(me.page.screenshot())

    # What was typed is still there: the page only gets a new surface.
    me.write(me.page.get_by_role("textbox").first, "https://example.com")
    me.page.evaluate("surfaces.forEach(lose)")
    me.open("/history")
    me.page.wait_for_timeout(1000)
    assert len(me.page.screenshot()) > whole / 2
    assert me.problems == []

    # There are no new graphics while the page is hidden, so it starts anew when somebody returns.
    me.page.evaluate("none = true; surfaces.forEach(lose)")
    me.page.wait_for_timeout(500)
    with me.page.expect_navigation():
        me.page.evaluate("document.dispatchEvent(new Event('visibilitychange'))")
    me.page.locator("#start").wait_for(state="detached", timeout=60_000)
    me.page.wait_for_timeout(1000)
    assert len(me.page.screenshot()) > whole / 2


def test_both_themes(person):
    me = person()
    me.open("/settings")
    dark = me.brightness()
    me.page.get_by_role("switch", name="Темна тема").click()
    me.page.wait_for_timeout(1000)
    assert dark < 60 and me.brightness() > 180
    me.picture("light")
    me.page.reload()
    me.open("/dashboard")
    me.page.wait_for_timeout(1000)
    assert me.brightness() > 180, "the choice is remembered"

    me.open("/settings")
    me.page.get_by_role("switch", name="Як у системі").click()
    for theme, right in ("dark", lambda light: light < 60), ("light", lambda light: light > 180):
        me.page.emulate_media(color_scheme=theme)
        me.page.wait_for_timeout(1000)
        assert right(me.brightness()), f"the system is {theme}"


@pytest.mark.parametrize("width, height", [(390, 844), (820, 1180), (1920, 1080)])
def test_every_page_fits(person, width, height):
    me = person(viewport={"width": width, "height": height})
    for path, title in PAGES.items():
        me.open(f"/{path}")
        expect(me.page.get_by_role("heading", name=title, exact=True)).to_be_attached()
        assert me.page.evaluate("document.documentElement.scrollWidth") <= width
        me.picture(f"{width}-{path}")
    assert me.problems == []


def test_a_leaked_password_is_found_by_the_real_service(person):
    me = person()
    asked = []
    me.page.on("request", lambda request: asked.append(request.url) if "pwnedpasswords" in request.url else None)
    me.open("/password")
    me.write(me.page.get_by_role("textbox").first, "password123")
    me.press("Перевірити на витоки")
    me.shows("Знайдено у витоках")
    # Five of the forty characters of the hash leave the browser.
    assert [re.sub(r".*/range/", "", url) for url in asked] == ["CBFDA"]
    assert me.outside == OUTSIDE and me.problems == []


def test_a_picture_with_a_code(person):
    me = person()
    picture = io.BytesIO()
    _code(QR_ADDRESS).save(picture, kind="png", scale=8, border=4)
    me.open("/qr")
    with me.page.expect_file_chooser() as chooser:
        me.press("Вибрати зображення")
    chooser.value.set_files({"name": "code.png", "mimeType": "image/png", "buffer": picture.getvalue()})
    me.shows("Високий ризик")
    me.shows(QR_SITE)
    me.picture("qr-picture")
    assert me.problems == [] and me.outside == set()


def test_the_camera_reads_a_code(person):
    me = person()
    if me.name in ("firefox", "webkit"):
        pytest.skip("Only Chrome and Edge can be given a film in place of a camera")
    me.open("/qr")
    me.press("Камера")
    me.shows("Високий ризик")
    me.shows(QR_SITE)
    me.picture("qr-camera")
    assert me.problems == [] and me.outside == set()


def test_the_server_takes_part_only_with_the_right_token(person):
    me = person()
    me.connect("not-the-token-of-this-server-at-all")
    me.shows("Сервер не прийняв токен доступу")
    me.connect()
    me.shows("Сервер прийняв підключення")
    me.check("https://paypa1-secure.com/login")
    me.shows("Перевірено сервером")
    me.picture("server")
    me.page.reload()
    me.open("/history")
    me.shows("paypa1-secure.com")

    # The next person with the same token sees nothing of it.
    other = person()
    other.connect()
    other.shows("Сервер прийняв підключення")
    other.open("/history")
    other.press("Сервер")
    other.shows("Історія загроз")
    other.page.wait_for_timeout(1500)
    assert other.find("paypa1-secure.com").count() == 0
    assert me.outside == other.outside == set()


@pytest.mark.parametrize("missing", ["main.dart.js", "canvaskit.wasm"])
def test_a_page_that_cannot_load_says_so(person, missing):
    me = person()
    me.context.route(f"**/{missing}", lambda route: route.abort())
    me.page.goto(SERVER)
    expect(me.page.locator("#start")).to_contain_text("Не вдалося")
