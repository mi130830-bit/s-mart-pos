# Jenny: LXC 104 runtime overlay

This directory is the maintained source for the changed Jenny modules. The
production entry point stays `/opt/smartpos_ai/telegram_ai_bot.py`. Existing
invoice, paint, quotation, face recognition, notifier, credentials and data
files are not replaced by this overlay.

## Module ownership

| Path under runtime | Responsibility |
| --- | --- |
| ai_engine/intent_router.py | Intent validation, direct local report routing |
| ai_engine/conversation.py | Per-chat context with a six-hour expiry, six stored turns |
| ai_engine/llm_client.py | Existing providers and Mem0; bounded local inference |
| ai_engine/sql_cloud.py | Bounded Gemini text/SQL requests, key in header, usage metrics |
| ai_engine/privacy.py | Conservative private-text routing; explicit M1 stays local |
| ai_engine/live_context.py | Date and infrastructure helpers |
| sql_engine/report_planner.py | Exact date intervals and common report plans |
| sql_engine/schema_context.py | Live column metadata cache and relevant examples |
| sql_engine/query_guard.py | SQL AST validation, EXPLAIN, bounded read-only execution |
| sql_engine/sql_formatter.py | Compatibility API and query orchestration |
| sql_engine/answer_templates.py | Ordered answer dispatcher |
| sql_engine/answers_*.py | Inventory, finance, people/delivery answer functions |
| sql_engine/commands.py | Existing explicit expense and PO writes |
| sql_engine/heuristic_sql.py | Legacy quick-query rules; includes existing fuel-update command |

New report features belong in the planner or domain answer modules, not in the
Telegram handler. Do not move live JSON drafts, `.env`, memory_db or cron scripts
without updating their callers and arranging a separate data migration.

## Behaviour

- Existing `ai_engine` and `sql_engine` public imports remain compatible.
- Report SQL retains predicates including `isActive`; CTEs are preserved.
- SQL is parsed with pinned sqlglot 30.22.0 and checked against MySQL via EXPLAIN.
- Actual report execution uses a read-only transaction, 8-second query timeout
  and a maximum of 100 returned rows. Write commands remain a separate flow.
- Exact monthly/yearly boundaries, Thai Buddhist years, yesterday and debt
  rankings have deterministic plans. Follow-up dates can reuse the prior subject.
- Cloud is primary for general text and SQL planning (Gemini 3.8 Flash).
  `JENNIE_SQL_MODEL` can pin a different tested model. Requests time out after
  45 seconds; SQL gets at most two validation attempts. Billing must be managed
  in the provider project; this code does not enable billing or enforce a money cap.
- SQL planning receives relevant columns and user questions, never result rows.
  Cloud does not receive store-taught SQL examples, raw answer history or Mem0 facts.
- Known private text is routed locally even with M2 selected. The detector is
  conservative but cannot identify every unmarked name or private fact. Use M1
  for anything that must remain local. Existing invoice/photo cloud processing
  is unchanged and is not covered by this text-only detector.
- Local-only requests never fall back to cloud. Other pre-existing cloud flows,
  including images/general intent handling, remain available.
- Known report shapes use domain templates. Unknown shapes display exact values
  with Thai labels where known, instead of invented numeric interpretations.
- Context lives in `state/conversation.sqlite3`, created lazily. Context expiry
  prevents a much older conversation from steering a new question.

## Verification and deployment

On LXC 104, stage this directory outside the live application. Install
`requirements.txt` into the staging dependency directory, then run:

```sh
PYTHONPATH=./deps /opt/smartpos_ai/venv/bin/python -m unittest discover -s tests -v
PYTHONPATH=./deps /opt/smartpos_ai/venv/bin/python smoke_import.py
PYTHONPATH=./deps /opt/smartpos_ai/venv/bin/python evaluate_live.py
```

`evaluate_live.py` runs EXPLAIN, not report data queries. `--model` additionally
benchmarks two synthetic Local requests, with deterministic shortcuts bypassed.
Use `--cloud` instead to test the cloud planner with synthetic questions.
SQL compilation success alone does not establish correct business meaning.

`deploy.py` is the guarded deployment for the 2026-10-10 snapshot. It refuses
files changed since that snapshot, stops only the Telegram AI service, replaces
the overlay and rolls back on startup failure. For later deployments create a
new backup and update the baseline; do not bypass the drift check.

The one-time `refactor_modules.py` and `split_templates.py` record how functions
were extracted. Do not rerun them on the already extracted source.

Recovery backup: `/root/jennie_before_20261010_refactor.tar.gz`, also copied to
`C:/pos_desktop/backup_archive/2026-10-10/jennie_before_20261010.bak.tar.gz`.
Keep `.env` and backups out of Git. Do not start a second Telegram poller in tests.
