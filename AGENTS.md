# AGENTS.md

## Communication & Teaching Style

- **Use simple, plain language**: Explain concepts, questions, and assembly code clearly without unnecessary jargon, while keeping full technical accuracy.

## Development & Session Protocol

Follow the mandatory incremental workflow in Section 8 of `docs/MiniLang_Technical_Design_v1.2.docx`:

1. **Define the contract first**: Before writing code, state the procedure/change, inputs, outputs, operand sizes, register preservation, stack convention, memory bounds, and failure status.
2. **Small chunks only**: Aim for at most **50–100 new or changed lines of `.asm` per session** (less when possible). Never generate a whole compiler or complete `.asm` module in one go; keep interfaces consistent with `common.inc`.
3. **Explain every line**: Explain instructions, directives, and labels in plain English (registers, flags, stack effects, memory offsets, error signaling, and why each operation is needed).
4. **Trace a concrete example**: Walk through a normal input step-by-step and at least one invalid/boundary input with expected failure behavior.
5. **Assemble, test, and integrate**: Build with MASM on Windows and run tests before moving on; mark tests as pending until actually executed.
6. **Record for viva**: Update `docs/viva-notes.md` with the session ID, procedure, contract, changed lines, walkthrough, trace, test results, and a 2–3 sentence viva summary.

## Agent skills

### Issue tracker

Issues and specs are tracked in GitHub Issues (`Fe4rlessCloak/MiniLang`) via `gh`. See `docs/agents/issue-tracker.md`.

### Triage labels

Uses the five default triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` and `docs/adr/` at repo root). See `docs/agents/domain.md`.
