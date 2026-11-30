# How to Run — End to End

Zero-to-chat runbook for this fork (local models via Ollama + optional one-time GPT build). See `README-LOCALMODELS.md` for architecture and config details.

## Step 0 — Prerequisites (one-time)

```bash
# Docker running (Docker Desktop on Mac/Win, engine on Linux)

# Ollama on the host
brew install ollama            # or https://ollama.com
ollama serve &                 # if not already running

# The two models (~3.1GB, one-time download)
ollama pull nemotron-3-nano:4b     # chat + SQL generation (2.8GB)
ollama pull nomic-embed-text       # embeddings (274MB, 768 dims)
```

## Step 1 — Get the repo

```bash
git clone https://github.com/rilov/auto-ontology
cd auto-ontology
```

## Step 2 — Build the ontology (one-time heavy LLM work)

Pick one:

**Option A — fast build with GPT (~1 min, recommended)**

```bash
./build.sh --openai-key sk-proj-your-key
```

Generates `.env`, writes OpenAI build config to `.env.models`, starts the
stack, triggers the ontology build, waits for it — then swaps the query-time
models back to local Ollama and removes the key. Add `--keep-openai` to keep
OpenAI for queries too.

**Option B — fully local build (no key, ~30–60 min)**

```bash
./build.sh
```

Watch progress either way:

```bash
docker compose logs -f ingestion-service
# done when you see: "Semantic calculation finished successfully ... 26 table(s)"
```

## Step 3 — Consume (start/restart anytime)

```bash
./run.sh
```

Idempotent — safe to re-run. Creates `.env.models` with local defaults if
missing and starts every service.

## Step 4 — Use it

| Thing | Where | Login |
|---|---|---|
| Chat UI | http://localhost:3000 | `admin@example.com` / `autoontology-local-admin` |
| Ontology graph | http://localhost:3000/exploration | same |
| pgAdmin (raw tables) | http://localhost:5050 | `admin@nvidia.com` / `change-me` |

Try: *"top 10 films by rental count"*, *"total payments by store"*

## Step 5 — Verify the local split

```bash
docker compose logs auto-ontology | grep "chat/completions" | tail -3
# expect host.docker.internal:11434 — NOT api.openai.com
```

## Ongoing operations

| Task | Command |
|---|---|
| Rebuild ontology | `./build.sh --openai-key sk-...` (or `./build.sh` for local) |
| Add a database | edit `CONNECTION_STRINGS` in `.env`, `./run.sh`, then rebuild |
| Stop | `docker compose down` |
| Nuclear reset (wipes ontology + vectors) | `docker compose down -v` |
| Switch query model | edit `.env.models`, `docker compose up -d` |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Model-call errors | `curl http://localhost:11434/api/version` on host — Ollama must be running |
| Nothing on :3000 | `docker compose ps` — first build takes minutes; check `docker compose logs` |
| Dimension mismatch in ingest | `VDB_VECTOR_SIZE` ≠ `EMBED_MODEL` dims; `docker compose exec postgres psql -U postgres -d auto_ontology -c "DROP SCHEMA vdb CASCADE;"` then restart `ingestion-service` |
| Chat timeouts | 4B thinking model is slow — expected; retries are built in |
| Forgot admin password | `AUTO_ONTOLOGY_ADMIN_*` in `.env` |
