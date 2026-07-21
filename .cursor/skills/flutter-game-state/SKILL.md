---
name: flutter-game-state
description: "Trigger: Flutter state, Flame, flame_bloc, BLoC, Cubit, ValueNotifier, setState. Choose the right state tool for Flutter/Flame games."
license: Apache-2.0
metadata:
  author: doodle-forge
  version: "1.2"
---

## Activation Contract

Use when choosing or applying state management for Flutter UI or Flame games.

Do not use for non-Flutter code.

## Hard Rules

- **No `setState`** unless the user explicitly asks for it.
- **Default = `Bloc` / `Cubit`** for app and game state that drives UI or gameplay rules.
- Inside a **FlameGame**, expose blocs with **`flame_bloc`** (`FlameBlocProvider`, `FlameMultiBlocProvider`, `FlameBlocListener`, `FlameBlocListenable`, `FlameBlocReader`) — not Flutter-only providers for the component tree.
- **`ValueNotifier`** only for very simple local values or high-frequency data that must not go through the BLoC event bus.
- Widgets/components render and dispatch; they do not own business rules.

## Decision Gates

| Need | Choose |
| --- | --- |
| Shared / rule-driven state | `Bloc` / `Cubit` |
| Flame component tree | `flame_bloc` |
| Trivial local value | `ValueNotifier` |
| High-frequency updates | `ValueNotifier` (not BLoC events) |
| Frame loop / physics | Flame engine; rules still via bloc + `flame_bloc` |
| `setState` | Only if the user asks |

## Execution Steps

1. Pick the tool from Decision Gates.
2. If Flame: wire state with `flame_bloc` providers/listeners/readers.
3. If Flutter-only UI: use `flutter_bloc` for shared state; `ValueNotifier` only when the case is trivial or high-frequency.
4. Do not introduce `setState` unless requested.

## Output Contract

- State tool matches the decision table.
- Flame games use `flame_bloc` for bloc access in components.
- No `setState` unless the user asked for it.

## References

- `references/patterns.md` — package/API names to reach for.
