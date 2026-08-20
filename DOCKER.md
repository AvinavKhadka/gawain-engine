# Gawain — Docker Guide

Run the full Gawain stack (FastAPI backend + React frontend + local Ollama LLM)
in containers. **No SQL Server is required** — the app boots, serves the UI, and
stays fully usable for driver analysis without any data server connection.

---

## Architecture

The image is built in two stages inside a single `Dockerfile`:

| Stage      | Base image           | Purpose                                                    |
|------------|----------------------|------------------------------------------------------------|
| `frontend` | `node:22-alpine`     | Installs JS deps and runs `vite build` → static bundle     |
| `backend`  | `python:3.12-slim`   | Installs Python deps, copies source + the static bundle    |

The frontend bundle (`static/`) is copied into the backend stage, and FastAPI
serves it directly — one container, one port (`8000`), no separate web server.

```
┌──────────── Docker Compose ────────────┐
│                                        │
│  ┌─────────────┐      ┌─────────────┐  │
│  │    app      │─────▶│   ollama    │  │
│  │  :8000      │ HTTP │   :11434    │  │
│  │  FastAPI +  │      │ local LLM   │  │
│  │  static UI  │      │ (GPU opt.)  │  │
│  └─────────────┘      └─────────────┘  │
│        │                               │
│   ./storage volume (history, duckdb)   │
└────────────────────────────────────────┘
```

---

## Quick start

```bash
# 1. Build and start the stack
docker compose up --build

# 2. Pull a local model into Ollama (one-time)
docker compose exec ollama ollama pull llama3.1:latest

# 3. Open the app
#    http://localhost:8000
```

The default model is `llama3.1:latest`. Override it via environment:

```bash
OLLAMA_MODEL=qwen2.5:7b docker compose up
```

Check the health of both dependencies at `http://localhost:8000/api/health`:

```json
{ "ollama": true, "database": false }
```

`"database": false` is expected — the stack is designed to run with **no SQL
Server**. See [Enabling SQL Server](#enabling-sql-server-optional) below if you
later want to connect one.

---

## Local LLM — the "build your own model" path

Ollama runs your LLM locally. Two ways to point Gawain at it:

### 1. Use a stock model (simplest)

```bash
docker compose exec ollama ollama pull llama3.1:latest
```

### 2. Build a custom model from the bundled Modelfile

Gawain ships a training directory (`train/`) for baking your schema and SQL
few-shot examples into a dedicated model. Inside the containers:

```bash
# Pull the base model used by the Modelfile
docker compose exec ollama ollama pull llama3.1:latest

# Build a custom "gawain-sql" model from the repo's Modelfile
docker compose exec ollama ollama create gawain-sql -f /root/train/Modelfile
```

> The Modelfile lives in the repo, not in the Ollama image. To make it visible
> inside the `ollama` container, either mount it or copy it in:

```bash
# Copy the training dir into the running Ollama container
docker compose cp train ollama:/root/train

# Then create the model
docker compose exec ollama ollama create gawain-sql -f /root/train/Modelfile
```

Point the app at the new model:

```bash
OLLAMA_MODEL=gawain-sql docker compose up
```

### 3. LoRA fine-tuning (llama.cpp) → import the result

The full fine-tuning flow (see `train/README.md`) produces a GGUF file. Once you
have `train/models/gawain-finetuned.gguf`, import it into Ollama:

```bash
docker compose cp train ollama:/root/train
docker compose exec ollama ollama create gawain-finetuned -f /root/train/Modelfile.finetuned
OLLAMA_MODEL=gawain-finetuned docker compose up
```

> For GPU acceleration uncomment the `deploy.resources.reservations.devices`
> block in `docker-compose.yml` (requires `nvidia-container-toolkit`).

### Connecting to a host Ollama instead

If you prefer Ollama running on your host (not in a container), point the app
at it. On Linux/macOS, use `host.docker.internal` (Docker Desktop) or your
machine's IP:

```bash
OLLAMA_BASE_URL=http://host.docker.internal:11434 docker compose up
```

---

## Running without any data server (default)

This is the out-of-the-box behaviour:

- The app starts and serves the UI at `http://localhost:8000`.
- `/api/health` returns `"database": false`.
- Driver analysis (`/api/drivers/*`) works against the local DuckDB store once
  you build an extract — see below.
- Chat questions that need a live database return a clear "Cannot connect to
  database" message instead of crashing.

### Driver analysis without SQL Server

The driver engine (`period_attribution`, `key_influencers`, `changepoint_drivers`)
runs on a local DuckDB extract, so it can work even with no live SQL Server —
provided you have built an extract:

```bash
# Build the local analytics extract from a SQL Server (requires pyodbc + DB_*)
docker compose exec app python -m server.extract
```

Without an extract, the app still runs; driver endpoints report that the store
is not built.

---

## Enabling SQL Server (optional)

1. Install the optional dependency into the image. Either rebuild with it, or
   extend the image:

   ```dockerfile
   FROM gawain
   RUN pip install pyodbc && apt-get update && apt-get install -y gcc unixodbc unixodbc-dev
   ```

   > For a one-off local test: `pip install -r requirements-sqlserver.txt`.

2. Provide the connection settings (see `.env.example`):

   ```bash
   DB_SERVER='YOUR_PC\MSSQLSERVER2019'
   DB_DATABASE='AdventureWorksDW2019'
   DB_DRIVER='ODBC Driver 17 for SQL Server'
   # DB_USER / DB_PASSWORD for SQL auth, or leave blank for Windows auth
   ```

   Pass them to the container:

   ```bash
   DB_SERVER='YOUR_PC\MSSQLSERVER2019' DB_DATABASE='AdventureWorksDW2019' \
     docker compose up
   ```

3. Confirm the database is reachable: `/api/health` should now report
   `"database": true`.

---

## Configuration reference

| Variable            | Default                    | Purpose                                   |
|---------------------|----------------------------|-------------------------------------------|
| `OLLAMA_BASE_URL`   | `http://ollama:11434`      | LLM endpoint                              |
| `OLLAMA_MODEL`      | `llama3.1:latest`          | Model to use for SQL + analysis           |
| `DB_SERVER`         | *(unset)*                  | SQL Server host/instance (optional)       |
| `DB_DATABASE`       | *(unset)*                  | SQL Server database (optional)            |
| `DB_DRIVER`         | `ODBC Driver 17 for SQL Server` | ODBC driver name                     |
| `DB_USER` / `DB_PASSWORD` | *(unset)*             | SQL auth (optional; blank = Windows auth) |
| `DB_TABLE_FILTER`   | *(unset)*                  | Comma-separated table whitelist           |

See `config/settings.py` for the full list (LLM tuning, star-schema extract
settings, chart colours, etc.). All of it is overridable via environment vars.

---

## Useful commands

```bash
docker compose build                 # rebuild the image (cache-aware)
docker compose up -d                 # run detached
docker compose logs -f app           # tail backend logs
docker compose exec app python -m server.extract     # build the DuckDB extract
docker compose exec ollama ollama list                  # list local models
docker compose down                  # stop (keeps volumes)
docker compose down -v               # stop and wipe model + storage volumes
```

### Running a single container (no Compose)

```bash
docker build -t gawain .
docker run --rm -p 8000:8000 \
  -e OLLAMA_BASE_URL=http://host.docker.internal:11434 \
  -v "$(pwd)/storage:/app/storage" \
  gawain
```
