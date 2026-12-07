$ErrorActionPreference = "Stop"
Set-Location (Resolve-Path "$PSScriptRoot\..\backend")
python -c "from app.core.database import DATABASE_URL; from migration_runner import run_migrations; run_migrations(DATABASE_URL)"
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
