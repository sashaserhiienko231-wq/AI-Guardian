"""Uses the browser version in the Safari of a Mac, or in the Safari of a simulator:

    python .github/start_safari.py <address of the server> <picture> [<number of the simulator>]

Playwright drives only WebKit, the engine of Safari, so this speaks to Apple's own driver.
"""
import base64
import json
import subprocess
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

DRIVER = "http://127.0.0.1:4444"
ELEMENT = "element-6066-11e4-a52e-4f735466cecf"
ENTER = "\ue007"


def call(method, path, **body):
    data = json.dumps(body).encode() if method == "POST" else None
    request = Request(DRIVER + path, data, {"Content-Type": "application/json"}, method=method)
    try:
        with urlopen(request, timeout=300) as answer:
            return json.load(answer)["value"]
    except HTTPError as error:
        raise RuntimeError(error.read().decode()) from error


def until(what, seconds, condition):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if answer := condition():
            return answer
        time.sleep(1)
    raise TimeoutError(what)


def driver_answers():
    try:
        return call("GET", "/status")
    except (URLError, ConnectionError):
        return None


def main(server, picture, simulator=None):
    wanted = {"browserName": "safari"}
    if simulator:
        wanted |= {"platformName": "iOS", "safari:useSimulator": True, "safari:deviceUDID": simulator}
    driver = subprocess.Popen(["safaridriver", "-p", "4444"])
    session = None
    try:
        until("The driver does not answer", 30, driver_answers)
        started = call("POST", "/session", capabilities={"alwaysMatch": wanted})
        session = f"/session/{started['sessionId']}"
        about = started["capabilities"]
        print(about["browserName"], about["browserVersion"], about["platformName"], flush=True)

        def script(text):
            return call("POST", f"{session}/execute/sync", script=text, args=[])

        def shows(text):
            return script("return !document.getElementById('start') && "
                          f"document.body.innerHTML.includes({json.dumps(text)})")

        def keep_picture():
            with open(picture, "wb") as file:
                file.write(base64.b64decode(call("GET", f"{session}/screenshot")))

        try:
            call("POST", f"{session}/url", url=f"{server}/#/link")
            until("The page of the links does not open", 120, lambda: shows("Сканер посилань"))
            field = until("No field for an address", 20, lambda: call(
                "POST", f"{session}/elements", using="css selector", value="flt-semantics input, flt-semantics textarea"))
            element = f"{session}/element/{field[0][ELEMENT]}"
            call("POST", f"{element}/click")
            time.sleep(1)
            call("POST", f"{element}/value", text="https://paypa1-secure.com/login" + ENTER)
            until("No warning about the imitated address", 30, lambda: shows("Підозріло"))
            history = json.loads(script("return JSON.parse(localStorage.getItem('flutter.history'))"))
            assert [check["target"] for check in history["scans"]] == ["paypa1-secure.com"], history
        finally:
            keep_picture()
        print("Started, checked an address, and kept it in the history.")
    finally:
        if session:
            call("DELETE", session)
        driver.terminate()


if __name__ == "__main__":
    main(*sys.argv[1:])
