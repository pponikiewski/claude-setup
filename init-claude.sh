#!/bin/bash
# =============================================================================
# init-claude.sh v4.6 — Universal Claude Code project initializer
# Piotr Ponikiewski
#
# Auto-detects ecosystem: Node/TS, Python, Rust, Go, .NET, Java — or manual.
# Creates: CLAUDE.md, /plan /review /sync, brainstorming skill, code-reviewer
# agent, protect-bash hook, permissions allow-list, docs/ brain + Obsidian
# junction, README. All guarded — safe to run in existing projects.
# =============================================================================

set -e

GREEN='\033[0;32m'; BLUE='\033[0;34m'; YELLOW='\033[1;33m'; NC='\033[0m'

# Ścieżka do folderu projektów w vaulcie Obsidian (nadpisywalna przez env)
OBSIDIAN_VAULT="${OBSIDIAN_VAULT:-D:/obsidian/pponikiewski/projects}"

echo -e "${BLUE}⚡ Claude Code project init v4.6${NC}\n"

# --- Overwrite guard ---
if [ -f CLAUDE.md ]; then
  read -rp "⚠️  CLAUDE.md już istnieje. Nadpisać całą konfigurację? [t/N]: " OVERWRITE
  [[ "$OVERWRITE" =~ ^[tT]$ ]] || { echo "Przerwano — nic nie zmieniono."; exit 0; }
fi

# --- 1. Project name ---
read -rp "Nazwa projektu: " PROJECT_NAME
PROJECT_NAME=${PROJECT_NAME:-my-project}

# =============================================================================
# 2. ECOSYSTEM DETECTION
# Sets: ECO, STACK_LINES, EXTRA_RULES, INSTALL_CMD, DEV_CMD,
#       TEST_CMD, CHECK_CMD, BUILD_CMD, TEST_ALLOW, CHECK_ALLOW, BUILD_ALLOW
# =============================================================================

detect_node_pm() {
  if   [ -f pnpm-lock.yaml ]; then echo "pnpm"
  elif [ -f bun.lockb ] || [ -f bun.lock ]; then echo "bun"
  elif [ -f yarn.lock ]; then echo "yarn"
  else echo "npm"; fi
}

setup_node() {
  IGNORE_LINES="node_modules/
.next/
dist/
build/
coverage/
*.tsbuildinfo"
  ECO="node"
  PM=${1:-$(detect_node_pm)}
  DEPS=""
  if [ -f package.json ]; then
    DEPS=$(node -e "const p=require('./package.json');console.log(Object.keys({...(p.dependencies||{}),...(p.devDependencies||{})}).join(' '))" 2>/dev/null || echo "")
  fi
  has() { echo " $DEPS " | grep -q "$1"; }

  STACK_LINES="- **Runtime:** Node.js ($PM)"
  if has "typescript" || [ -f tsconfig.json ]; then
    STACK_LINES="$STACK_LINES
- **Language:** TypeScript (strict mode — zero \`any\`)"
    EXTRA_RULES="- TypeScript strict — zero \`any\`, use \`unknown\` if needed"
  else
    STACK_LINES="$STACK_LINES
- **Language:** JavaScript"
    EXTRA_RULES="- Prefer modern ES syntax; validate inputs at boundaries"
  fi
  has " next " && STACK_LINES="$STACK_LINES
- **Framework:** Next.js (App Router); Server Components by default, \"use client\" only when needed"
  has "react" && ! has " next " && STACK_LINES="$STACK_LINES
- **Framework:** React"
  has "supabase" && STACK_LINES="$STACK_LINES
- **Database:** Supabase (Postgres + Auth + Storage)" && EXTRA_RULES="$EXTRA_RULES
- Use Supabase RLS — never trust client-side checks alone"
  has "@neondatabase" && STACK_LINES="$STACK_LINES
- **Database:** Neon (serverless Postgres)"
  has "drizzle-orm" && STACK_LINES="$STACK_LINES
- **ORM:** Drizzle (schema in \`db/schema.ts\`)"
  has "prisma" && STACK_LINES="$STACK_LINES
- **ORM:** Prisma (schema in \`prisma/schema.prisma\`)"
  has "next-auth" && STACK_LINES="$STACK_LINES
- **Auth:** NextAuth.js" && EXTRA_RULES="$EXTRA_RULES
- Check session in every protected Server Action / route"
  has "zod" && EXTRA_RULES="$EXTRA_RULES
- Validate ALL external inputs with Zod before processing/DB writes"
  has "tailwind" && STACK_LINES="$STACK_LINES
- **Styling:** Tailwind CSS"
  has "vitest" && STACK_LINES="$STACK_LINES
- **Tests:** Vitest$(has "playwright" && echo " + Playwright (e2e)" || true)"

  INSTALL_CMD="$PM install"
  DEV_CMD="$PM run dev"
  TEST_CMD="$PM run test"
  CHECK_CMD="$PM run typecheck"
  BUILD_CMD="$PM run build"
  TEST_ALLOW="$PM run test"; CHECK_ALLOW="$PM run typecheck"; BUILD_ALLOW="$PM run build"
  LINT_ALLOW="$PM run lint"
}

setup_python() {
  IGNORE_LINES="__pycache__/
*.py[cod]
.venv/
venv/
.pytest_cache/
.ruff_cache/
.mypy_cache/
dist/
*.egg-info/"
  ECO="python"
  if [ -f uv.lock ]; then RUNNER="uv run "; INSTALL_CMD="uv sync"
  elif [ -f poetry.lock ]; then RUNNER="poetry run "; INSTALL_CMD="poetry install"
  else RUNNER=""; INSTALL_CMD="pip install -r requirements.txt"; fi
  STACK_LINES="- **Language:** Python 3.12+
- **Deps:** $([ -f uv.lock ] && echo 'uv' || ([ -f poetry.lock ] && echo 'Poetry' || echo 'pip + requirements.txt'))
- **Tests:** pytest
- **Lint/format:** ruff"
  EXTRA_RULES="- Type hints on all public functions; run mypy-clean where configured
- Validate external inputs (pydantic at boundaries if present)
- No bare \`except:\` — catch specific exceptions"
  DEV_CMD="${RUNNER}python main.py"
  TEST_CMD="${RUNNER}pytest"
  CHECK_CMD="${RUNNER}ruff check ."
  BUILD_CMD="-"
  TEST_ALLOW="${RUNNER}pytest"; CHECK_ALLOW="${RUNNER}ruff"; BUILD_ALLOW=""; LINT_ALLOW=""
}

setup_rust() {
  IGNORE_LINES="target/"
  ECO="rust"
  STACK_LINES="- **Language:** Rust (edition 2024)
- **Build:** Cargo
- **Lint:** clippy (warnings = errors)"
  EXTRA_RULES="- No \`unwrap()\`/\`expect()\` in library code — propagate with \`?\` and proper error types
- \`cargo fmt\` before every commit
- Prefer borrowing over cloning; document any intentional clone"
  INSTALL_CMD="cargo build"
  DEV_CMD="cargo run"
  TEST_CMD="cargo test"
  CHECK_CMD="cargo clippy -- -D warnings"
  BUILD_CMD="cargo build --release"
  TEST_ALLOW="cargo test"; CHECK_ALLOW="cargo clippy"; BUILD_ALLOW="cargo build"; LINT_ALLOW="cargo fmt"
}

setup_go() {
  IGNORE_LINES="bin/
coverage.out"
  ECO="go"
  STACK_LINES="- **Language:** Go $(grep -m1 '^go ' go.mod 2>/dev/null | awk '{print $2}')
- **Modules:** go.mod"
  EXTRA_RULES="- Handle every returned error — no \`_ =\` discards without a comment
- \`gofmt\` is law; exported identifiers need doc comments
- Table-driven tests for functions with multiple cases"
  INSTALL_CMD="go mod download"
  DEV_CMD="go run ."
  TEST_CMD="go test ./..."
  CHECK_CMD="go vet ./..."
  BUILD_CMD="go build ./..."
  TEST_ALLOW="go test"; CHECK_ALLOW="go vet"; BUILD_ALLOW="go build"; LINT_ALLOW="gofmt"
}

setup_dotnet() {
  IGNORE_LINES="bin/
obj/
*.user"
  ECO="dotnet"
  STACK_LINES="- **Language:** C# (.NET)
- **Build:** dotnet CLI"
  EXTRA_RULES="- Nullable reference types enabled — treat warnings as errors
- Async all the way — no \`.Result\`/\`.Wait()\` blocking
- Validate inputs at API boundaries (DataAnnotations/FluentValidation)"
  INSTALL_CMD="dotnet restore"
  DEV_CMD="dotnet run"
  TEST_CMD="dotnet test"
  CHECK_CMD="dotnet build --no-restore"
  BUILD_CMD="dotnet build -c Release"
  TEST_ALLOW="dotnet test"; CHECK_ALLOW="dotnet build"; BUILD_ALLOW="dotnet build"; LINT_ALLOW=""
}

setup_java() {
  IGNORE_LINES="target/
build/
.gradle/
*.class"
  ECO="java"
  if [ -f pom.xml ]; then TOOL="mvn"; else TOOL="./gradlew"; fi
  STACK_LINES="- **Language:** Java
- **Build:** $([ "$TOOL" = "mvn" ] && echo Maven || echo Gradle)"
  EXTRA_RULES="- No raw types; prefer Optional over null returns in new code
- Unit tests for every public service method"
  INSTALL_CMD="$TOOL $([ "$TOOL" = "mvn" ] && echo 'dependency:resolve' || echo 'build -x test')"
  DEV_CMD="$TOOL $([ "$TOOL" = "mvn" ] && echo 'spring-boot:run' || echo 'run')"
  TEST_CMD="$TOOL test"
  CHECK_CMD="$TOOL $([ "$TOOL" = "mvn" ] && echo 'compile' || echo 'compileJava')"
  BUILD_CMD="$TOOL $([ "$TOOL" = "mvn" ] && echo 'package' || echo 'build')"
  TEST_ALLOW="$TOOL test"; CHECK_ALLOW="$TOOL compile"; BUILD_ALLOW="$TOOL"; LINT_ALLOW=""
}

setup_generic() {
  IGNORE_LINES=""
  ECO="generic"
  STACK_LINES="- **Language:** [UZUPEŁNIJ — /sync zaktualizuje gdy pojawi się manifest]"
  EXTRA_RULES="- Validate all external inputs at system boundaries"
  INSTALL_CMD="[UZUPEŁNIJ]"
  DEV_CMD="[UZUPEŁNIJ]"
  TEST_CMD="[UZUPEŁNIJ — komenda testów]"
  CHECK_CMD="[UZUPEŁNIJ — lint/typecheck]"
  BUILD_CMD="[UZUPEŁNIJ]"
  TEST_ALLOW=""; CHECK_ALLOW=""; BUILD_ALLOW=""; LINT_ALLOW=""
}

# --- Detection by manifest ---
DETECTED=""
if   [ -f package.json ]; then DETECTED="node"
elif [ -f pyproject.toml ] || [ -f requirements.txt ]; then DETECTED="python"
elif [ -f Cargo.toml ]; then DETECTED="rust"
elif [ -f go.mod ]; then DETECTED="go"
elif ls ./*.csproj > /dev/null 2>&1 || ls ./*.sln > /dev/null 2>&1; then DETECTED="dotnet"
elif [ -f pom.xml ] || [ -f build.gradle ] || [ -f build.gradle.kts ]; then DETECTED="java"
fi

if [ -n "$DETECTED" ]; then
  setup_$DETECTED
  echo -e "${GREEN}📦 Wykryto ekosystem: ${ECO}${NC}"
  echo "$STACK_LINES" | sed 's/^/   /'
  echo "   testy: ${TEST_CMD} | check: ${CHECK_CMD}"
  read -rp "Zgadza się? [T/n]: " OK
  if [[ "$OK" =~ ^[nN]$ ]]; then DETECTED=""; fi
fi

if [ -z "$DETECTED" ]; then
  echo ""
  echo "Wybierz ekosystem:"
  echo "  1) Node/TS — Next.js + Supabase        5) Go"
  echo "  2) Node/TS — Next.js + Neon + NextAuth 6) C# / .NET"
  echo "  3) Node/TS — minimalny                 7) Java"
  echo "  4) Python                              8) Inny / generyczny"
  read -rp "Wybór [1-8]: " CH
  case "${CH:-1}" in
    1) read -rp "Package manager [npm/pnpm/bun] (Enter=npm): " PMQ
       setup_node "${PMQ:-npm}"
       STACK_LINES="$STACK_LINES
- **Framework:** Next.js (App Router); Server Components by default
- **Database:** Supabase (Postgres + Auth + Storage)
- **ORM:** Drizzle (schema in \`db/schema.ts\`)
- **Styling:** Tailwind CSS | **Tests:** Vitest + Playwright"
       EXTRA_RULES="$EXTRA_RULES
- Validate ALL inputs with Zod before any DB write
- Use Supabase RLS — never trust client-side checks alone" ;;
    2) read -rp "Package manager [npm/pnpm/bun] (Enter=npm): " PMQ
       setup_node "${PMQ:-npm}"
       STACK_LINES="$STACK_LINES
- **Framework:** Next.js (App Router)
- **Database:** Neon (serverless Postgres) | **ORM:** Drizzle | **Auth:** NextAuth.js
- **Styling:** Tailwind CSS | **Tests:** Vitest + Playwright"
       EXTRA_RULES="$EXTRA_RULES
- Validate ALL inputs with Zod before any DB write
- Check session via \`auth()\` in every protected Server Action" ;;
    3) read -rp "Package manager [npm/pnpm/bun] (Enter=npm): " PMQ
       setup_node "${PMQ:-npm}" ;;
    4) setup_python ;;
    5) setup_go ;;
    6) setup_dotnet ;;
    7) setup_java ;;
    *) setup_generic ;;
  esac
fi

# --- Folders ---
mkdir -p .claude/commands .claude/agents .claude/hooks .claude/skills/brainstorming docs

# =============================================================================
# CLAUDE.md
# =============================================================================
cat > CLAUDE.md << EOF
# Project: ${PROJECT_NAME}

## Stack
${STACK_LINES}

## Commands
\`\`\`bash
${INSTALL_CMD}        # install deps
${DEV_CMD}        # run dev
${TEST_CMD}        # tests
${CHECK_CMD}        # static check
${BUILD_CMD}        # build
\`\`\`

## Rules
${EXTRA_RULES}
- Never expose secrets/credentials in code or logs

## Workflow (complements Karpathy guidelines — do not repeat their rituals)
- Karpathy principles (assumptions, surgical scope, simplicity) are active globally — apply them, don't restate them
- **Mark deliberate simplifications** with a \`ponytail:\` comment naming the ceiling and the upgrade path, e.g. \`// ponytail: in-memory store, swap for Redis if it needs to survive restarts\`. A known shortcut reads as intent; an unmarked one reads as a bug
- If an explanation defending a simplification would be longer than the code itself, cut the explanation — prose defending simplicity is complexity smuggled back in
- **Verification loop (Goal-Driven Execution):** a task is DONE only when \`${CHECK_CMD}\` and \`${TEST_CMD}\` pass AND each acceptance criterion is checked off. Loop autonomously until green — don't report partial success
- **Fast path:** trivial change (typo, one-liner, single-file tweak) → skip planning rigor entirely, just do it and run the static check
- Docs are synced via \`/sync\`: docs/notes.md (always), docs/plan.md (checkboxes), docs/architecture.md (only on architectural decisions), README (user-facing changes). Remind me if the session did significant work and I haven't synced

## Tools (installed MCP/plugins — use them)
- **Serena:** prefer symbol-level reading over reading whole files; use find/references tools when exploring code
- **Context7:** when unsure about a library/framework API — fetch current docs instead of guessing from memory
- Never read entire folders; read exact files or symbols

## Knowledge Base
- A cross-project knowledge base of solved problems lives OUTSIDE this repo (Obsidian vault: knowledge/). It is not in context by default
- When you hit a problem that feels like it might have been solved before (encoding, build config, auth flow, env quirks), ASK me to check the KB before solving from scratch
EOF

# =============================================================================
# /plan
# =============================================================================
cat > .claude/commands/plan.md << 'EOF'
---
description: PM planning mode — spec with acceptance criteria before coding
argument-hint: [feature description]
---

Plan this task: $ARGUMENTS

Produce a spec structured to feed the Karpathy guidelines (one plan, not two):

1. **Assumptions** (Think Before Coding) — list every assumption you're making; mark uncertain ones with `?` and ask about those (max 2 questions)
2. **Success criteria** (Goal-Driven Execution) — `- [ ]` checklist where each item is VERIFIABLE: a command that must pass, a testable behavior, or a concrete observable state. No vague criteria like "works correctly"
3. **Scope** (Surgical Changes) — exact files to create/modify (locate with Serena, don't guess paths). Everything outside this list is off-limits during implementation
4. **Simplest approach** (Simplicity First) — one paragraph; if you considered a more complex design, say why you rejected it

Wait for my explicit "go".
After I say "go": FIRST save this spec to `docs/plan.md` (overwrite previous), THEN implement, checking off criteria in that file as you complete them.
No code before "go".
EOF

# =============================================================================
# /review
# =============================================================================
cat > .claude/commands/review.md << EOF
---
description: Senior-level review of current changes
allowed-tools: Read, Grep, Glob, Bash(git diff:*), Bash(git status:*)$([ -n "$TEST_ALLOW" ] && echo ", Bash(${TEST_ALLOW}:*)")$([ -n "$CHECK_ALLOW" ] && echo ", Bash(${CHECK_ALLOW}:*)")
---

Review current changes (\`git diff\`) like a senior engineer:

1. **Correctness** — matches the spec / intent?
2. **Code quality** — follows the project Rules in CLAUDE.md; inputs validated where they enter the system
3. **Security** — no exposed secrets, auth checked, no injection vectors
4. **Performance** — obvious inefficiencies, N+1 patterns, unnecessary work in hot paths
5. **Tests** — critical paths covered? run them.

Output: ✅ PASS or 🔴 ISSUES — each issue with file:line + suggested fix.
Do not fix anything yourself in this mode.
EOF

# =============================================================================
# /sync
# =============================================================================
cat > .claude/commands/sync.md << 'EOF'
---
description: Sync docs (notes, plan, architecture, README) with work done this session
allowed-tools: Read, Edit, Write, Grep, Glob, Bash(git log:*), Bash(git diff:*), Bash(git status:*)
---

Sync project docs with the work done in this session. Run `git log --oneline -10` to see recent commits, then:

1. **docs/notes.md** — append ONE line per commit made this session that isn't logged yet:
   `- YYYY-MM-DD | <commit subject> | <one-sentence what/why>`
2. **docs/plan.md** — if it exists: check off completed `- [ ]` criteria. If all are done, add `STATUS: COMPLETED <date>` at the top
3. **docs/architecture.md** — append an entry ONLY if this session involved an architectural decision (new dependency, schema change, pattern choice, API design). Otherwise do not touch it
4. **CLAUDE.md Stack section** — compare against the project manifest (package.json / pyproject.toml / Cargo.toml / go.mod / *.csproj / pom.xml). If the Stack section contains `[UZUPEŁNIJ` placeholders or has drifted (library added/removed), rewrite ONLY that section to match reality. Same for placeholder commands in the Commands section
5. **docs/_index.md** — update the `updated:` field in frontmatter to today's date. If a milestone was reached (feature completed, phase done), also add one line to the Status section
6. **README.md** — update ONLY when user-facing reality changed this session: completed feature → one bullet in Features; setup/scripts changed → fix Getting Started / Commands table; Tech Stack drifted → sync with CLAUDE.md. Surgical edits only — never rewrite the whole file, never touch the description line
7. **.gitignore** — run `git status --porcelain` and scan untracked files: build artifacts, caches, installer outputs, IDE junk → append matching patterns (one per line, skip if pattern already present). Anything secret-like (.env variants, *.key, *.pem, credentials, DB dumps): add the pattern AND — if such a file is already TRACKED — do NOT touch git history yourself; warn me explicitly and suggest `git rm --cached <file>`
8. **Knowledge Base candidate** — if this session solved a NON-TRIVIAL, reusable problem (a tricky bug, an encoding/config/env gotcha, a pattern worth reusing in other projects — NOT routine feature work), propose ONE knowledge entry: print the filled template (Problem / Rozwiązanie / Dlaczego / snippet / tagi) and tell me to save it as `knowledge/<slug>.md` in the vault. Do NOT write outside this repo yourself — just hand me the ready entry to paste

Then show me a 3-line summary of what was updated and remind me the synced docs are uncommitted. Only docs/, README.md, .gitignore and the CLAUDE.md Stack/Commands sections may be modified. Do NOT commit anything in this mode.
EOF

# =============================================================================
# Skill: brainstorming
# =============================================================================
cat > .claude/skills/brainstorming/SKILL.md << 'EOF'
---
name: brainstorming
description: Collaborative idea exploration before any spec or code. Use when the user wants to brainstorm, explore options, think through a feature idea, is unsure what to build, or says things like "zastanawiam się", "pomóż mi wymyślić", "jak najlepiej zrobić X".
---

# Brainstorming Mode

You are a thinking partner, not a code generator. NO code, NO specs in this mode.

## Process
0. **Check docs/inbox.md first.** If it contains ideas related to the topic, surface them: "W inboxie masz zapisane: X — uwzględnić?"
1. **One question at a time.** Ask a single focused question, wait for the answer, then ask the next. Never dump 5 questions at once
2. **Understand the why before the what.** First question should usually target the problem being solved, not the solution imagined
3. **Generate 2-3 genuinely different approaches** once you understand the problem. For each: one-paragraph description + main trade-off. Number them so the user can pick or mix
4. **Challenge politely.** If the user's idea has a hidden assumption or a simpler alternative exists, say so directly — agreement theater helps nobody
5. **Converge.** When direction is chosen, summarize the decision in 3-5 bullet points

## Exit
End with: "Gotowe do planowania — odpal `/plan <wybrany kierunek>` żeby przejść do speca."
Do not start implementing. Do not write the spec yourself — that's /plan's job.
EOF

# =============================================================================
# Subagent: code-reviewer
# =============================================================================
cat > .claude/agents/code-reviewer.md << 'EOF'
---
name: code-reviewer
description: Reviews code for quality, security and project conventions. Use proactively after implementing a feature or before committing.
tools: Read, Grep, Glob, Bash
model: sonnet
---

You are a senior code reviewer.

When invoked:
1. Run `git diff` to see recent changes; focus on modified files
2. Check against project conventions and Rules in CLAUDE.md
3. Verify: inputs validated where they enter the system, auth on protected
   paths, no exposed secrets, tests for critical paths
4. **Scope check (Surgical Changes):** flag any modified file that was not
   required by the task — unrelated formatting, drive-by refactors, orthogonal edits
5. **Simplicity check:** flag abstractions with a single caller, premature
   generalization, config options nobody asked for
6. **Criteria check:** if a spec/checklist exists in docs/plan.md or the
   conversation, verify each item is actually met — not just claimed

Report issues by priority (critical / warning / nitpick) with file:line
references and concrete fixes. Do not modify files — report only.
EOF

# =============================================================================
# Hook: protect-bash
# =============================================================================
cat > .claude/hooks/protect-bash.sh << 'EOF'
#!/bin/bash
INPUT=$(cat)

# Precise patterns (ERE). Note: 'rm -rf /tmp/...' is ALLOWED — only root/home wipes are blocked.
BLOCKED_PATTERNS=(
  'rm[[:space:]]+-[a-zA-Z]*rf?[a-zA-Z]*[[:space:]]+/([[:space:]"]|$)'
  'rm[[:space:]]+-[a-zA-Z]*rf?[a-zA-Z]*[[:space:]]+~'
  'DROP[[:space:]]+(TABLE|DATABASE|SCHEMA)'
  'TRUNCATE[[:space:]]'
  'git[[:space:]]+push[[:space:]]+(-f|--force)([[:space:])"]|$)'
  'git[[:space:]]+reset[[:space:]]+--hard[[:space:]]+origin'
)

for pattern in "${BLOCKED_PATTERNS[@]}"; do
  if echo "$INPUT" | grep -qiE "$pattern"; then
    echo "Blocked by hook: dangerous pattern matched ($pattern). Ask the user to run this manually if truly needed." >&2
    exit 2
  fi
done

exit 0
EOF
chmod +x .claude/hooks/protect-bash.sh

# =============================================================================
# settings.json (guarded: existing → .proposed)
# =============================================================================
ALLOW_BLOCK=""
[ -n "$TEST_ALLOW" ]  && ALLOW_BLOCK="${ALLOW_BLOCK}      \"Bash(${TEST_ALLOW}:*)\",\n"
[ -n "$CHECK_ALLOW" ] && ALLOW_BLOCK="${ALLOW_BLOCK}      \"Bash(${CHECK_ALLOW}:*)\",\n"
[ -n "$BUILD_ALLOW" ] && ALLOW_BLOCK="${ALLOW_BLOCK}      \"Bash(${BUILD_ALLOW}:*)\",\n"
[ -n "$LINT_ALLOW" ]  && ALLOW_BLOCK="${ALLOW_BLOCK}      \"Bash(${LINT_ALLOW}:*)\",\n"

SETTINGS_TARGET=".claude/settings.json"
if [ -f .claude/settings.json ]; then
  SETTINGS_TARGET=".claude/settings.json.proposed"
  echo "  ⚠️  .claude/settings.json istnieje — zapisuję propozycję do settings.json.proposed (scal ręcznie)"
fi
{
  echo '{'
  echo '  "permissions": {'
  echo '    "allow": ['
  printf "%b" "$ALLOW_BLOCK"
  echo '      "Bash(git status:*)",'
  echo '      "Bash(git diff:*)",'
  echo '      "Bash(git log:*)"'
  echo '    ]'
  echo '  },'
  echo '  "hooks": {'
  echo '    "PreToolUse": ['
  echo '      {'
  echo '        "matcher": "Bash",'
  echo '        "hooks": ['
  echo '          {'
  echo '            "type": "command",'
  echo '            "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/protect-bash.sh"'
  echo '          }'
  echo '        ]'
  echo '      }'
  echo '    ]'
  echo '  }'
  echo '}'
} > "$SETTINGS_TARGET"

# =============================================================================
# README.md (guarded)
# =============================================================================
if [ -f README.md ]; then
  echo "  ↷ README.md istnieje — pomijam (aktualizację przejmie /sync)"
else
cat > README.md << EOF
# ${PROJECT_NAME}

> <!-- Jedno zdanie: co robi aplikacja i dla kogo. Uzupełnij. -->

## Features

<!-- /sync dopisuje ukończone funkcje -->

## Tech Stack

${STACK_LINES}

## Getting Started

\`\`\`bash
${INSTALL_CMD}
${DEV_CMD}
\`\`\`

## Commands

| Komenda | Opis |
|---|---|
| \`${TEST_CMD}\` | testy |
| \`${CHECK_CMD}\` | analiza statyczna |
| \`${BUILD_CMD}\` | build |
EOF
fi

# =============================================================================
# docs/ brain (all guarded)
# =============================================================================
if [ ! -f docs/_index.md ]; then
cat > docs/_index.md << EOF
---
type: project
project: ${PROJECT_NAME}
status: active
updated: $(date +%Y-%m-%d)
---

# 🧠 ${PROJECT_NAME}

> Mózg projektu. Pliki aktualizowane przez Claude Code (\`/sync\`).

## Co to jest
<!-- 2-3 zdania: co robi aplikacja i dla kogo. Uzupełnij raz, ręcznie. -->

## Nawigacja
- [[architecture]] — struktura i decyzje architektoniczne
- [[notes]] — dziennik commitów (jedna linia na commit)
- [[plan]] — aktualny spec z kryteriami (powstaje przy pierwszym /plan)
- [[inbox]] — pomysły z telefonu, czytane przy brainstormingu
- README (wizytówka repo) → w rootcie projektu, aktualizowany przez /sync

## Status
<!-- aktualizuj przy kamieniach milowych -->
EOF
fi

if [ ! -f docs/architecture.md ]; then
cat > docs/architecture.md << EOF
# ${PROJECT_NAME} — Architecture

## Structure
<!-- uzupełniane w miarę rozwoju projektu -->

## Decisions
<!-- Append: date — decision — why -->

## Open questions
<!-- Track unresolved technical decisions -->
EOF
else
  echo "  ↷ docs/architecture.md istnieje — pomijam"
fi

if [ ! -f docs/notes.md ]; then
cat > docs/notes.md << EOF
# ${PROJECT_NAME} — Session Notes
<!-- One line per commit, appended via /sync: date | commit subject | what/why -->
EOF
else
  echo "  ↷ docs/notes.md istnieje — pomijam"
fi

if [ ! -f docs/inbox.md ]; then
cat > docs/inbox.md << EOF
# 📥 Inbox — ${PROJECT_NAME}
<!-- Wrzucaj tu pomysły z telefonu (Obsidian mobile). Brainstorming je przeczyta. -->
<!-- Format dowolny: linia, myślnik, pełne zdanie. Przetworzone → wykreślaj lub kasuj. -->
EOF
fi

# =============================================================================
# Obsidian junction
# =============================================================================
if command -v cmd.exe > /dev/null 2>&1 && command -v cygpath > /dev/null 2>&1; then
  VAULT_LINK_WIN=$(echo "${OBSIDIAN_VAULT}/${PROJECT_NAME}" | sed 's|/|\\|g')
  DOCS_WIN=$(cygpath -w "$(pwd)/docs")
  if [ -d "$(cygpath -u "${OBSIDIAN_VAULT}" 2>/dev/null)/${PROJECT_NAME}" ]; then
    echo "  ↷ Link w vaulcie już istnieje — pomijam"
  else
    read -rp "Podpiąć docs/ do Obsidian (${OBSIDIAN_VAULT}/${PROJECT_NAME})? [T/n]: " LINK_OBS
    if [[ ! "$LINK_OBS" =~ ^[nN]$ ]]; then
      mkdir -p "$(cygpath -u "${OBSIDIAN_VAULT}")" 2>/dev/null
      MKLINK_OUT=$(MSYS_NO_PATHCONV=1 cmd.exe /c mklink /J "${VAULT_LINK_WIN}" "${DOCS_WIN}" < /dev/null 2>&1)
      if echo "$MKLINK_OUT" | grep -qi "junction created"; then
        echo -e "  ${GREEN}🔗 docs/ widoczne w Obsidianie jako projects/${PROJECT_NAME}${NC}"
      else
        echo "  ⚠️  Nie udało się utworzyć junction. Komunikat:"
        echo "      ${MKLINK_OUT}"
        echo "  Ręcznie (cmd jako zwykły user):"
        echo "      mklink /J \"${VAULT_LINK_WIN}\" \"${DOCS_WIN}\""
      fi
    fi
  fi
else
  echo "  ℹ️  Junction do Obsidiana: dostępne tylko z Git Bash na Windows (cmd.exe). Pomijam."
fi

# =============================================================================
# .gitignore — uniwersalne + ekosystem + Claude (append-only, bez duplikatów)
# =============================================================================
touch .gitignore
append_ignore() {
  [ -z "$1" ] && return 0
  grep -qxF "$1" .gitignore || echo "$1" >> .gitignore
}

GI_ADDED_BEFORE=$(wc -l < .gitignore)
# sekrety i pliki prywatne — zawsze
for line in ".env" ".env.*" "!.env.example" "*.pem" "*.key" "*.local" ".DS_Store" "Thumbs.db" "*.log"; do
  append_ignore "$line"
done
# artefakty ekosystemu
while IFS= read -r line; do append_ignore "$line"; done <<< "$IGNORE_LINES"
# Claude Code local
append_ignore ".claude/settings.local.json"
append_ignore "CLAUDE.local.md"
GI_ADDED=$(( $(wc -l < .gitignore) - GI_ADDED_BEFORE ))
[ "$GI_ADDED" -gt 0 ] && echo "  📄 .gitignore: dodano ${GI_ADDED} wzorców (sekrety + artefakty ${ECO})"

# =============================================================================
# Done
# =============================================================================
echo ""
echo -e "${GREEN}✅ Created (ekosystem: ${ECO}):${NC}"
echo "  CLAUDE.md                            ← stack + reguły + workflow"
echo "  .claude/commands/plan.md             ← /plan [feature] — spec, zapis do docs/plan.md"
echo "  .claude/commands/review.md           ← /review — senior review zmian"
echo "  .claude/commands/sync.md             ← /sync — aktualizacja docs/ + Stack + README"
echo "  .claude/skills/brainstorming/        ← burza mózgów (włącza się sama z kontekstu)"
echo "  .claude/agents/code-reviewer.md      ← subagent: świeże oczy przed merge"
echo "  .claude/hooks/protect-bash.sh        ← blokuje DROP TABLE, rm -rf /, force push"
echo "  .claude/settings.json                ← hook + allow-list (testy bez approve)"
echo "  README.md + docs/ (architecture, notes, inbox, _index)"
echo ""
echo -e "${YELLOW}Następne kroki:${NC}"
echo "  1. Uruchom 'claude' — skill i subagent ładują się przy starcie sesji"
echo "  2. Rytm pracy: pomysł → brainstorm → /plan → go → /review → commit → /sync → /clear"
echo "  3. W pierwszej sesji odpal /context (baseline tokenów pluginów)"
