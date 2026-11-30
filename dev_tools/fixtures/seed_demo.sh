#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2026, NVIDIA CORPORATION & AFFILIATES.
# All rights reserved.
# SPDX-License-Identifier: Apache-2.0
#
# One-shot compose service: seed the `pagila` demo database into the compose
# Postgres. Idempotent — re-running skips a database that already has the
# `film` sentinel table (pagila.sql is pg_dump output, not re-runnable).
set -euo pipefail

export PGPASSWORD="${POSTGRES_PASSWORD}"
PSQL=(psql -h postgres -U "${POSTGRES_USER}")

if ! "${PSQL[@]}" -d postgres -tc \
	"SELECT 1 FROM pg_database WHERE datname='pagila'" | grep -q 1; then
	"${PSQL[@]}" -d postgres -c "CREATE DATABASE pagila"
fi

if "${PSQL[@]}" -d pagila -tc \
	"SELECT 1 FROM information_schema.tables WHERE table_name='film' LIMIT 1" |
	grep -q 1; then
	echo "pagila already seeded; skipping"
else
	"${PSQL[@]}" -d pagila -q -f /seed/sql/pagila.sql
	"${PSQL[@]}" -d pagila -q -f /seed/sql/pagila_analytics.sql
fi

echo "pagila demo database ready"

# Demo convenience: enable semantic compilation so the ontology builds on
# first boot without a visit to Settings → Semantic Compilation. DO NOTHING
# keeps an admin's later "off" decision from being overwritten on re-run.
"${PSQL[@]}" -d auto_ontology -c \
	"INSERT INTO frontend.configurations (key, value, updated_at)
	 VALUES ('semantic_compilation_enabled', 'true', now())
	 ON CONFLICT (key) DO NOTHING"

echo "semantic compilation enabled"
