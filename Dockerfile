FROM python:3.12-slim
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY backend .
# A server that starts without its files has these lists of phishing sites at once and
# downloads newer ones later. A source that does not answer only leaves its list out.
RUN AI_GUARDIAN_SKIP_DOTENV=1 python -c "from app.services.threat_lists import refresh; refresh(force=True)"
RUN useradd --create-home --uid 10001 appuser && chown -R appuser:appuser /app
USER appuser
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:' + os.getenv('PORT', '8000') + '/health', timeout=3)"]
# Hosting services choose the port. "exec" passes their stop signal to the server.
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
