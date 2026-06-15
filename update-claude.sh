#!/bin/bash
# =============================================================================
# update-claude.sh v1.0 — aktualizuje MECHANIZMY initu w istniejącym projekcie
# Piotr Ponikiewski
#
# Podmienia TYLKO pliki będące czystym mechanizmem (commands, skill, agent,
# hook). NIE rusza Twojej wiedzy: CLAUDE.md, docs/*, settings.json, junction.
# Bezpieczny — robi snapshot w gicie przed zmianami i pokazuje diff na końcu.
#
# Usage:  bash update-claude.sh   (uruchom w rootcie projektu)
# =============================================================================

set -e

GREEN='\033[0;32m'; BLUE='\033[0;34m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'

echo -e "${BLUE}🔄 update-claude — odświeżanie mechanizmów initu${NC}\n"

# --- Sanity: czy to projekt z initem? ---
if [ ! -d .claude ]; then
  echo -e "${RED}✗ Brak katalogu .claude/ — to nie jest projekt zainicjowany initem.${NC}"
  echo "  Użyj init-claude.sh dla nowego projektu."
  exit 1
fi

# --- Detekcja ekosystemu (dla allowed-tools w /review) ---
TEST_ALLOW=""; CHECK_ALLOW=""
if   [ -f package.json ]; then
  if   [ -f pnpm-lock.yaml ]; then PM="pnpm"
  elif [ -f bun.lockb ] || [ -f bun.lock ]; then PM="bun"
  elif [ -f yarn.lock ]; then PM="yarn"
  else PM="npm"; fi
  TEST_ALLOW="$PM run test"; CHECK_ALLOW="$PM run typecheck"
elif [ -f pyproject.toml ] || [ -f requirements.txt ]; then
  if [ -f uv.lock ]; then R="uv run "; elif [ -f poetry.lock ]; then R="poetry run "; else R=""; fi
  TEST_ALLOW="${R}pytest"; CHECK_ALLOW="${R}ruff"
elif [ -f Cargo.toml ]; then TEST_ALLOW="cargo test"; CHECK_ALLOW="cargo clippy"
elif [ -f go.mod ]; then TEST_ALLOW="go test"; CHECK_ALLOW="go vet"
elif ls ./*.csproj > /dev/null 2>&1 || ls ./*.sln > /dev/null 2>&1; then TEST_ALLOW="dotnet test"; CHECK_ALLOW="dotnet build"
elif [ -f pom.xml ]; then TEST_ALLOW="mvn test"; CHECK_ALLOW="mvn compile"
elif [ -f build.gradle ] || [ -f build.gradle.kts ]; then TEST_ALLOW="./gradlew test"; CHECK_ALLOW="./gradlew compileJava"
fi
[ -n "$TEST_ALLOW" ] && echo "  Wykryto: ${TEST_ALLOW} / ${CHECK_ALLOW}" || echo "  Ekosystem nierozpoznany — /review bez allow-tools komend"

# --- Snapshot w gicie (jeśli repo i są zmiany) ---
if git rev-parse --git-dir > /dev/null 2>&1; then
  if ! git diff --quiet || ! git diff --cached --quiet; then
    echo -e "${YELLOW}  📸 Niezacommitowane zmiany — robię snapshot...${NC}"
    if git add -A && git commit -q -m "snapshot przed update-claude"; then
      echo "  ✓ snapshot zapisany"
    else
      echo -e "${RED}  ✗ Snapshot nie powiódł się (git nieskonfigurowany?).${NC}"
      echo "    Ustaw: git config user.email \"...\" && git config user.name \"...\""
      echo "    Albo zacommituj ręcznie, potem uruchom ponownie."
      exit 1
    fi
  fi
  IN_GIT=1
else
  echo -e "${YELLOW}  ⚠️  To nie jest repo git — brak snapshotu. Pliki zostaną podmienione bez sieci bezpieczeństwa.${NC}"
  read -rp "  Kontynuować mimo to? [t/N]: " GO
  [[ "$GO" =~ ^[tT]$ ]] || { echo "Przerwano."; exit 0; }
  IN_GIT=0
fi

echo ""
echo -e "${YELLOW}Podmieniane (mechanizm): plan, review, sync, brainstorming, code-reviewer, protect-bash${NC}"
echo -e "${GREEN}Nietknięte (Twoja wiedza): CLAUDE.md, docs/*, settings.json, junction${NC}"
echo ""

mkdir -p .claude/commands .claude/agents .claude/hooks .claude/skills/brainstorming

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
0. **Self-cancel if trivial.** This mode fires on a wide net of phrasings. If the task is actually trivial (a clear one-liner, an obvious fix, something with one correct answer), say so in one line and skip straight to doing it — don't run the ritual. A false brainstorm costs a few ignored tokens; a missed one costs nothing here, so erring toward proceeding is cheap
0.5. **Check docs/inbox.md.** If it contains ideas related to the topic, surface them: "W inboxie masz zapisane: X — uwzględnić?"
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
# Podsumowanie + diff
# =============================================================================
echo -e "${GREEN}✅ Mechanizmy zaktualizowane do v4.6${NC}"
echo ""
echo "Sprawdź ręcznie te pliki (mogą zawierać Twoje dopiski — NIE zostały ruszone):"
echo "  • CLAUDE.md           — porównaj sekcje Workflow/Rules z nowym initem, dopisz brakujące ręcznie"
echo "  • .claude/settings.json — jeśli dodawałeś własne allow-rules, są nadal tam"
echo ""

if [ "$IN_GIT" = "1" ]; then
  echo -e "${BLUE}Co się zmieniło (git diff --stat):${NC}"
  git diff --stat
  echo ""
  echo "  Pełny diff:   git diff"
  echo "  Cofnij wszystko:  git checkout -- .claude/"
  echo "  Zatwierdź:    git add -A && git commit -m \"chore: update claude mechanisms to v4.6\""
fi
