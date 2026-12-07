from pathlib import Path

from PyInstaller.utils.hooks import collect_submodules

root = Path(SPECPATH)
datas = [
    (str(root / "alembic.ini"), "."),
]
for path in (root / "alembic").rglob("*"):
    if path.is_file() and path.suffix in {".py", ".mako"}:
        destination = Path("alembic") / path.parent.relative_to(root / "alembic")
        datas.append((str(path), destination.as_posix()))

model_directory = root / "models" / "phishing-v1"
if model_directory.is_dir():
    for path in model_directory.rglob("*"):
        if path.is_file():
            destination = Path("models") / path.relative_to(root / "models")
            datas.append((str(path), destination.parent.as_posix()))

binaries = []
hiddenimports = collect_submodules("app")
hiddenimports += collect_submodules("uvicorn")

analysis = Analysis(
    [str(root / "launcher.py")],
    pathex=[str(root)],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=["pytest", "tests", "psycopg", "torch", "matplotlib"],
    noarchive=False,
)
pyz = PYZ(analysis.pure)
exe = EXE(
    pyz,
    analysis.scripts,
    [],
    exclude_binaries=True,
    name="ai_guardian_backend",
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=False,
    console=False,
)
collection = COLLECT(
    exe,
    analysis.binaries,
    analysis.datas,
    strip=False,
    upx=False,
    name="ai_guardian_backend",
)
