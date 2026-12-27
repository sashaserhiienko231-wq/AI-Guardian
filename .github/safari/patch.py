import pathlib
page = pathlib.Path("backend/web/flutter_bootstrap.js")
code = page.read_text(encoding="utf-8")
assert code.count("_flutter.loader.load();") == 1
page.write_text(code.replace("_flutter.loader.load();", """
for (const event of ['pointerdown', 'pointerup', 'click']) addEventListener(event, (e) => {
  const box = document.querySelector('flt-semantics-placeholder')?.getBoundingClientRect();
  log(`touch ${event} ${e.target?.localName} client ${e.clientX},${e.clientY} offset ${e.offsetX},${e.offsetY} box ${box && [box.left, box.top, box.right, box.bottom]} described ${document.querySelectorAll('flt-semantics').length}`);
}, true);
_flutter.loader.load();"""), encoding="utf-8")
for packed in page.parent.glob("flutter_bootstrap.js.*"):
    packed.unlink()
