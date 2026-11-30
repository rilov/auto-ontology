# Auto-Ontology — Local Models Setup

This fork runs [Auto-Ontology](https://github.com/NVIDIA/auto-ontology) — natural-language chat over your database — **on local models via Ollama**, with an optional one-time GPT-assisted ontology build. No cloud API key is required for daily use.

## What it does

Auto-Ontology builds a *semantic layer* over a source database: it reads your schema, learns business terms and table relationships with an LLM, then uses that ontology to write and validate SQL when you ask questions in a chat UI.

```
You type            →  "top 10 films by rental count"
Embed question      →  nomic-embed-text → pgvector finds relevant tables
LLM writes SQL      →  nemotron-3-nano, guided by the ontology
Validate + execute  →  SQL checked against the ontology, then runs on the DB
You get             →  rows + chart in the chat UI
```

## Recommended setup: build once with GPT, query with local models

The heavy LLM work is **one-time**: naming terms, inferring joins, describing columns (~a minute on gpt-4.1). Queries then run forever on a small local model reading that ontology.

| Stage | Model | Key needed |
|---|---|---|
| Ontology build (one-time) | `gpt-4.1` + `gpt-4.1-mini` | OpenAI key, transiently |
| Query-time chat / SQL | `nemotron-3-nano:4b` via Ollama | none |
| Embeddings (all stages) | `nomic-embed-text` via Ollama | none |

## Prerequisites

- **Docker** + docker compose
- **Ollama** on the host machine (not in Docker — GPU access needs the host install on Mac; on Linux you may also run Ollama in Docker with `--gpus`)
- ~8GB free RAM for the models (M-series / x86 with GPU recommended; CPU-only works but is slow)

```bash
ollama pull nemotron-3-nano:4b    # 2.8GB — chat + SQL generation
ollama pull nomic-embed-text      # 274MB — embeddings (768 dims)
ollama serve                      # if not already running, serves :11434
```

## Quickstart — two scripts

The flow is **build** (one-time heavy LLM work) then **consume** (queries on cheap local models). Two scripts at the repo root run it step by step:

```bash
git clone <this-repo-url> && cd auto-ontology

# Step 1 — build the ontology. Pick one:
./build.sh                       # fully local on Ollama (slow, no key)
./build.sh --openai-key sk-...   # gpt-4.1 builds it (~1min), then swaps to local

# Step 2 — run/consume (idempotent, safe to re-run)
./run.sh
```

`build.sh` generates `.env` on first run (sane defaults, demo DB wired), writes model config to `.env.models`, brings the stack up, triggers the build, waits for it, and — with `--openai-key` — swaps the query-time models back to local and drops the key.

Open http://localhost:3000, sign in `admin@example.com` / `autoontology-local-admin`. Browse the built ontology at `/exploration`.

The compose stack starts Postgres+pgvector, runs migrations, seeds the **pagila** demo DB, ingests its catalog, compiles the ontology, and serves the frontend — all automatic.

## `.env` for local models

```dotenv
# Fallback triplet — unset fields of every role inherit these.
DEFAULT_MODELS_API_KEY=ollama    # Ollama ignores it, field must be non-empty
DEFAULT_MODELS_ENDPOINT=http://host.docker.internal:11434/v1
DEFAULT_MODELS_MODEL=nemotron-3-nano:4b

REASONING_MODEL=nemotron-3-nano:4b
NON_REASONING_MODEL=nemotron-3-nano:4b

EMBED_MODEL=nomic-embed-text
VDB_VECTOR_SIZE=768

CONNECTION_STRINGS=postgresql://postgres:change-me@postgres:5432/pagila
```

Notes:

- `host.docker.internal` reaches the Ollama daemon on your host from inside the containers. Works on Docker Desktop out of the box; this fork adds `extra_hosts: host-gateway` so it works on Linux too.
- `VDB_VECTOR_SIZE` must match your embedding model (`nomic-embed-text` = 768). Read when vector tables are **created** — changing it means wiping the `vdb` schema.
- Running Ollama on a different machine? Just point the endpoints at `http://<that-host>:11434/v1`.
- **Rerank**: leave `RERANK_*` unset — it 404s and degrades gracefully (only used for an optional compile step).

## Two build paths

**A. GPT-assisted build (recommended, ~1 min)** — `./build.sh --openai-key sk-...` does the whole swap: OpenAI for the compile, then automatically back to local models. Add `--keep-openai` to stay on OpenAI for queries too.

Manual equivalent: point `REASONING_*`/`NON_REASONING_*` in `.env.models` at api.openai.com (`openai/` prefix on model names), `docker compose up -d`, `curl -X POST localhost:3002/semantic/reset`, then restore the Ollama block.

**B. Fully local build** — `./build.sh` with no key. Works, but a 4B thinking model is slow (~2 min per table stage) and produces weaker term names/descriptions. Fine for trying mechanics, not for the best result.

The built ontology persists in Postgres (`postgres_data` volume) — queries after either path are fully local.

## Connecting your own database

Set `CONNECTION_STRINGS`, or add it in the UI under **Settings → Connections** (auto-triggers ingest):

```dotenv
CONNECTION_STRINGS=postgresql://user:password@host:5432/mydb
```

Supported in the UI: PostgreSQL, MySQL, Snowflake, Databricks, BigQuery, ClickHouse, Trino, Kyuubi, HeavyDB. Via env only: DuckDB, SQLite. For a DB on your host use `host.docker.internal`; for containers use the compose service name.

## Do you need the whole repo?

**Yes.** `docker-compose.yml` builds images from source — there are no published images. Clone the repo; you need `Dockerfile`, `auto_ontology/`, `frontend/`, `dev_tools/fixtures/`, `pyproject.toml`, `uv.lock`.

## What this fork changed

| File | Change |
|---|---|
| `auto_ontology/vdb/postgres.py` | `vector_size` reads `VDB_VECTOR_SIZE` env (default 2048) |
| `auto_ontology/utils/embedding.py` | NVIDIA-only `extra_body` fields skipped on api.openai.com |
| `auto_ontology/utils/llm_invoke.py` | `openai/` prefix stripped for api.openai.com; `function_calling` for OpenAI-bound clients (strict `json_schema` rejects optional fields; Ollama accepts either path) |
| `docker-compose.yml` | `seed-demo` one-shot job; `extra_hosts` for `host.docker.internal` on Linux |
| `dev_tools/fixtures/seed_demo.sh` | Idempotent seed: creates `pagila`, loads demo SQL, enables compile flag |
| `.env.example` | Documents `VDB_VECTOR_SIZE` |

## Architecture

```mermaid
flowchart LR
    Browser["Browser :3000"] --> FE["Frontend<br/>Next.js"]
    FE --> BE["Backend<br/>FastAPI :3001"]
    BE --> DB[("postgres + pgvector<br/>internal store")]
    ING["ingestion-service :3002"] --> DB
    ING -->|reads catalog| SRC[("source DB<br/>pagila demo")]
    SEED["seed-demo<br/>one-shot"] --> SRC
    BE -->|SQL exec| SRC
    ING & BE -->|embed / compile / SQL| OLL["Ollama (host) :11434<br/>nemotron-3-nano:4b<br/>nomic-embed-text"]
```

## Hardware guide

| Model | Size | Where it fits |
|---|---|---|
| `nemotron-3-nano:4b` | ~3GB | Any modern laptop; runs well on Apple Silicon |
| `nemotron-3-nano:30b` | ~23GB | Needs ≥48GB unified/RAM — not a 32GB Mac |
| `nomic-embed-text` | 370MB | Anywhere |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Backend 500s on model calls | `curl http://localhost:11434/api/version` on the host — Ollama not running; on Linux verify `host.docker.internal` resolves |
| Nothing on :3000 | `docker compose ps` — first build takes minutes; `docker compose logs` |
| Dimension mismatch on ingest | `VDB_VECTOR_SIZE` doesn't match `EMBED_MODEL`; wipe `vdb` schema (`DROP SCHEMA vdb CASCADE`) and restart `ingestion-service` |
| Chat timeouts | 4B thinking model burns reasoning tokens — expected; retries are built in |
| Rebuild the ontology | `curl -X POST localhost:3002/semantic/reset` (swap in OpenAI values first for GPT-quality build) |
