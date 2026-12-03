---
paths:
  - "**/*.py"
---

# Python rules

## Code

- Constants at module level; no inline literals.
- `except (SpecificError,) as exc:` — never bare `except:` or silent pass.
- Raise with `from exc`. Log at the boundary where context is lost.
- Compose: `self.x = XService()` not `class Foo(XMixin)`. Compose via `__init__` injection; no new mixins.
- Boolean params → split into two functions or enum.
- Guard clauses. Return/raise early on invalid input.
- Define interface (protocol/ABC, signatures, docstring) before implementation.
- `logger.warning("msg", extra={"key": val})` — no f-strings. No `print()`. `logger.exception()` in except blocks.
- Verify import chains load (`python -c "from module import X"`) after touching imports.
- Dirs with >5 files → `__init__.py` with `__all__`; external imports through the facade only.

## Types · Imports

- All public functions fully typed. `X | None` not `Optional[X]`. `list[str]` not `List[str]`. No unannotated `Any`.
- Public APIs return dataclasses, TypedDict, or Pydantic — not raw `dict`.
- Imports: stdlib → third-party → first-party. Absolute only. No star imports.

## Docstrings

Every public function, class, module. One-liner OK for trivial. Embed in module docstring — never a separate `.md` file. Google-style: `Args:` / `Returns:` / `Raises:`. Types in signature only. Class/service `##` headings: `Responsibilities` · `Dependencies` · `Key Scenarios` · `Contract` · `Concurrency` · `Side effects` · `Errors` · `Invariants` · `Shapes`. Non-obvious "why" inline or in module docstring.

## Quality

Before commit: `ruff check --fix . && ruff format . && pyright`. All warnings are errors. Override thresholds in `.claude/standards.json`; sync `ruff.toml`/`pyrightconfig.json` when changing them.
