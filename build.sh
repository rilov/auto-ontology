#!/usr/bin/env bash
# Build the ontology (one-time heavy LLM work), then leave the stack running
# on local Ollama models for querying.
#
#   ./build.sh                      # fully local build via Ollama (slow: ~30-60min)
#   ./build.sh --openai-key sk-...  # build with gpt-4.1 (~1min), then swap to local
#   ./build.sh --openai-key sk-... --keep-openai
#                                   # build AND keep OpenAI for queries
#
# Model config goes to .env.models (gitignored, overrides .env — see
# docker-compose.yml). Your .env stays untouched.
set -euo pipefail
cd "$(dirname "$0")"

OPENAI_KEY=""
KEEP_OPENAI=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --openai-key) OPENAI_KEY="$2"; shift 2 ;;
    --keep-openai) KEEP_OPENAI=1; shift ;;
    *) echo "usage: $0 [--openai-key sk-...] [--keep-openai]" >&2; exit 2 ;;
  esac
done

OLLAMA_MODELS=$'DEFAULT_MODELS_API_KEY=ollama\nDEFAULT_MODELS_ENDPOINT=http://host.docker.internal:11434/v1\nDEFAULT_MODELS_MODEL=nemotron-3-nano:4b\nREASONING_MODEL=nemotron-3-nano:4b\nNON_REASONING_MODEL=nemotron-3-nano:4b\nEMBED_MODEL=nomic-embed-text\nVDB_VECTOR_SIZE=768'

OPENAI_MODELS=$'REASONING_ENDPOINT=https://api.openai.com/v1\nREASONING_API_KEY=KEYHERE\nREASONING_MODEL=openai/gpt-4.1\nNON_REASONING_ENDPOINT=https://api.openai.com/v1\nNON_REASONING_API_KEY=KEYHERE\nNON_REASONING_MODEL=openai/gpt-4.1-mini\nEMBED_MODEL=nomic-embed-text\nVDB_VECTOR_SIZE=768'

# First run: generate .env with sane local defaults (secrets stay gitignored).
if [[ ! -f .env ]]; then
  echo ">> .env not found — generating defaults"
  AUTH=$(openssl rand -hex 24 2>/dev/null || cat /dev/urandom | LC_ALL=C tr -dc 'a-f0-9' | head -c 48)
  cat > .env <<EOF
POSTGRES_HOST=localhost
POSTGRES_PORT=5432
POSTGRES_USER=postgres
POSTGRES_PASSWORD=change-me
POSTGRES_DATABASE=auto_ontology
CONNECTION_STRINGS=postgresql://postgres:change-me@postgres:5432/pagila
PGADMIN_EMAIL=admin@nvidia.com
PGADMIN_PASSWORD=change-me
APP_URL=http://localhost:3000
AUTO_ONTOLOGY_ADMIN_EMAIL=admin@example.com
AUTO_ONTOLOGY_ADMIN_PASSWORD=autoontology-local-admin
AUTH_SECRET=$AUTH
EOF
fi

if [[ -n "$OPENAI_KEY" ]]; then
  echo ">> Build mode: OpenAI (gpt-4.1) for the ontology build"
  echo "${OPENAI_MODELS//KEYHERE/$OPENAI_KEY}" > .env.models
else
  echo ">> Build mode: fully local via Ollama (slower — a few min per table stage)"
  command -v ollama >/dev/null || { echo "!! ollama not installed — get it at https://ollama.com, then: ollama pull nemotron-3-nano:4b && ollama pull nomic-embed-text" >&2; exit 1; }
  ollama list 2>/dev/null | grep -q nemotron-3-nano || echo "!! nemotron-3-nano:4b not pulled — run: ollama pull nemotron-3-nano:4b" >&2
  ollama list 2>/dev/null | grep -q nomic-embed-text || echo "!! nomic-embed-text not pulled — run: ollama pull nomic-embed-text" >&2
  echo "$OLLAMA_MODELS" > .env.models
fi

echo ">> Starting stack"
docker compose up -d

echo ">> Waiting for ingestion service"
for _ in $(seq 1 60); do
  curl -sf http://localhost:3002/health/live >/dev/null 2>&1 && break
  sleep 5
done

echo ">> Triggering ontology build (semantic reset)"
curl -sf -X POST http://localhost:3002/semantic/reset || { echo "!! reset failed — check: docker compose logs ingestion-service" >&2; exit 1; }

echo ">> Building… (watch: docker compose logs -f ingestion-service)"
START=$(date +%s)
for _ in $(seq 1 240); do   # up to 60 min — local builds are slow
  if docker compose logs ingestion-service --since "$(( $(date +%s) - START ))s" 2>/dev/null | grep -q "semantic: finished"; then
    echo ">> Ontology build finished"
    break
  fi
  if docker compose logs ingestion-service --since 120s 2>/dev/null | grep -qi "error.*semantic\|traceback"; then
    echo "!! build hit an error — check: docker compose logs ingestion-service" >&2
    exit 1
  fi
  sleep 15
done

if [[ -n "$OPENAI_KEY" && "$KEEP_OPENAI" -eq 0 ]]; then
  echo ">> Swapping query-time models back to local Ollama (removing the key)"
  echo "$OLLAMA_MODELS" > .env.models
  docker compose up -d
fi

echo ""
echo "Done. Chat UI: http://localhost:3000  (admin@example.com / autoontology-local-admin)"
echo "Browse the ontology: http://localhost:3000/exploration"
