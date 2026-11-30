#!/usr/bin/env bash
# Consume: run the stack against the already-built ontology on local models.
# The ontology persists in the postgres_data volume — rebuilding is only
# needed for new databases or a fresh pass (see build.sh).
#
#   ./run.sh        # start everything (idempotent)
set -euo pipefail
cd "$(dirname "$0")"

if [[ ! -f .env ]]; then
  echo ">> .env not found — run ./build.sh first (it generates .env and builds the ontology)"
  exit 1
fi

# Default query-time config: fully local via Ollama. Only written if missing,
# so a deliberate .env.models (e.g. --keep-openai from build.sh) survives.
if [[ ! -f .env.models ]]; then
  echo ">> .env.models not found — defaulting to local Ollama models"
  cat > .env.models <<'EOF'
DEFAULT_MODELS_API_KEY=ollama
DEFAULT_MODELS_ENDPOINT=http://host.docker.internal:11434/v1
DEFAULT_MODELS_MODEL=nemotron-3-nano:4b
REASONING_MODEL=nemotron-3-nano:4b
NON_REASONING_MODEL=nemotron-3-nano:4b
EMBED_MODEL=nomic-embed-text
VDB_VECTOR_SIZE=768
EOF
fi

docker compose up -d

echo ""
echo "Chat UI:        http://localhost:3000  (admin@example.com / autoontology-local-admin)"
echo "Ontology graph: http://localhost:3000/exploration"
echo "Logs:           docker compose logs -f ingestion-service"
