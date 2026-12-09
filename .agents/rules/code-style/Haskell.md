# Haskell conventions

- Use two-space indentation and avoid tabs and trailing whitespace.
- Use explicit top-level signatures and library export lists. Keep module roles clear.
- Small APIs, validated domain constructors and typed failures using Either or Maybe.
- Avoid partial functions on untrusted inputs. Preserve contracts unless explicitly changing them.
- Separate pure algorithms and domain logic from model calls, effects, storage and credentials.
- Specify units, shapes, numerical domains and assumptions where applicable.
- Do not assert floating-point algebraic laws without addressing rounding and nonfinite values.
- Add deterministic regression and negative cases. Use property tests for meaningful laws.
- Introduce dependencies and abstractions only for a concrete research or engineering need.
- Edit `package.yaml` and regenerate the Cabal file with Hpack.
- Preserve formatting and avoid unrelated refactoring. Keep Brick event handling separate from the testable exchange logic.