# syntax=docker/dockerfile:1
#
# Gawain — multi-stage build
#   Stage 1 "frontend": Node -> Vite build -> static assets
#   Stage 2 "backend":  Python -> FastAPI runtime (serves the static assets)
#
# The image supports SQL Server (pyodbc + ODBC Driver 18) but is decoupled from
# it: the app boots and serves the UI with no data server present — it only
# connects when DB_* is configured. See DOCKER.md.

# =============================================================================
# Stage 1 — Frontend (React + Vite) → static bundle
# =============================================================================
FROM node:22-alpine AS frontend

WORKDIR /app

# Copy only the frontend source (layers cache on package.json/lock changes)
COPY frontend/ ./frontend/
WORKDIR /app/frontend

RUN npm ci
RUN npm run build
# vite.config.ts sets outDir to ../static → output lands in /app/static


# =============================================================================
# Stage 2 — Backend (FastAPI) runtime
# =============================================================================
FROM python:3.12-slim AS backend

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# ── OS deps + Microsoft ODBC Driver 18 for SQL Server ─────────────────────────
# gcc + unixodbc-dev build pyodbc; unixodbc is its runtime lib; msodbcsql18
# provides "ODBC Driver 18 for SQL Server". SQL Server itself stays optional.
RUN apt-get update && apt-get install -y --no-install-recommends \
        gcc \
        curl \
        gnupg \
        unixodbc \
        unixodbc-dev \
    && curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
        | gpg --dearmor -o /usr/share/keyrings/microsoft-prod.gpg \
    && echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/microsoft-prod.gpg] https://packages.microsoft.com/debian/12/prod bookworm main" \
        > /etc/apt/sources.list.d/mssql-release.list \
    && apt-get update \
    && ACCEPT_EULA=Y apt-get install -y --no-install-recommends msodbcsql18 \
    && rm -rf /var/lib/apt/lists/*

# ── Python dependencies (core + optional SQL Server driver) ──────────────────
COPY requirements.txt requirements-sqlserver.txt ./
RUN pip install -r requirements.txt -r requirements-sqlserver.txt

# Copy application source (storage/ is mounted at runtime, see docker-compose.yml)
COPY . .

# Bring in the compiled frontend bundle from stage 1
COPY --from=frontend /app/static ./static

# Ensure the writable data dir exists (history.db, analytics.duckdb)
RUN mkdir -p /app/storage

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://localhost:8000/api/health', timeout=4).status == 200 else 1)"

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
