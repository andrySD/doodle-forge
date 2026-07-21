# What to use

## Packages

| Context | Package |
| --- | --- |
| Flutter shared state | `flutter_bloc` |
| Flame + BLoC | `flame_bloc` |
| Simple / hot local value | `ValueNotifier` (Flutter foundation) |

## flame_bloc APIs

| Intent | API |
| --- | --- |
| Provide one bloc | `FlameBlocProvider` |
| Provide several | `FlameMultiBlocProvider` |
| Listen as child component | `FlameBlocListener` |
| Listen via mixin | `FlameBlocListenable` (`onNewState`) |
| Read / dispatch only | `FlameBlocReader` (one bloc per mixin) |

## flutter_bloc APIs (non-Flame UI)

| Intent | API |
| --- | --- |
| Provide | `BlocProvider` / `MultiBlocProvider` |
| Rebuild | `BlocBuilder` / `BlocSelector` |
| Side effects | `BlocListener` / `BlocConsumer` |

## Docs

- https://docs.flame-engine.org/latest/bridge_packages/flame_bloc/bloc.html
