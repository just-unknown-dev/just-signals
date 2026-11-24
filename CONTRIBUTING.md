# Contributing to Just Signals

Thank you for your interest in contributing to **Just Signals**! We welcome all contributions — bug fixes, new features, documentation improvements, and more.

---

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Getting Started](#getting-started)
- [How to Contribute](#how-to-contribute)
  - [Reporting Bugs](#reporting-bugs)
  - [Suggesting Features](#suggesting-features)
  - [Submitting a Pull Request](#submitting-a-pull-request)
- [Development Setup](#development-setup)
- [Coding Guidelines](#coding-guidelines)
- [Commit Message Convention](#commit-message-convention)
- [License](#license)

---

## Code of Conduct

This project follows our [Code of Conduct](CODE_OF_CONDUCT.md). By participating you agree to abide by its terms. Please report unacceptable behaviour to the maintainers.

---

## Getting Started

1. **Fork** the repository on GitHub.
2. **Clone** your fork locally:
   ```bash
   git clone https://github.com/just-unknown-dev/just-signals.git
   cd just-signals
   ```
3. **Install dependencies:**
   ```bash
   flutter pub get
   ```
4. **Run the tests** to make sure everything is green before you start:
   ```bash
   flutter test
   ```

---

## How to Contribute

### Reporting Bugs

Before opening an issue please:
- Search [existing issues](../../issues) to avoid duplicates.
- Confirm the bug is reproducible on the latest version.

When opening a bug report, include:
- A clear, descriptive title.
- Steps to reproduce the problem.
- Expected vs. actual behaviour.
- Flutter/Dart SDK versions (`flutter --version`).
- A minimal code sample or link to a reproduction repo if possible.

### Suggesting Features

- Open a [GitHub Discussion](../../discussions) or issue labelled **`enhancement`**.
- Describe the problem your feature solves and how you'd like it to behave.
- Check that the feature aligns with the package's scope (reactive signal-driven state management for Flutter and just_game_engine).

### Submitting a Pull Request

1. Create a topic branch from `main`:
   ```bash
   git checkout -b feat/my-new-feature
   ```
2. Make your changes, following the [Coding Guidelines](#coding-guidelines).
3. Add or update tests for any changed behaviour.
4. Ensure all tests pass:
   ```bash
   flutter test
   flutter analyze
   ```
5. Commit with a [conventional commit message](#commit-message-convention).
6. Push to your fork and open a Pull Request against `main`.
7. Fill in the PR template — describe what changed and why.
8. Address any review feedback promptly.

> **Small PRs are easier to review.** If your change is large, consider opening an issue first to discuss the approach.

---

## Development Setup

| Tool | Minimum version | Recommended version |
|------|-----------------| --------------------|
| Flutter | 3.41.0 | 3.47.9 |
| Dart SDK | 3.11.0 | 3.13.x (with Flutter 3.47) |

`just_signals` is a standalone Flutter package. Clone it and work directly inside the package directory.

```bash
# Install dependencies
flutter pub get

# Run the tests (test/example_test.dart drives the example app)
flutter test

# Formatting and lints, as CI checks them
dart format --output=none --set-exit-if-changed lib test example
flutter analyze
```

The example (`example/example.dart`) is a single-file app. To try it by hand,
copy it into a new app made with `flutter create` that depends on this package
by path.

To test integration with `just_game_engine`, point the engine's `pubspec.yaml`
to your local fork:

```yaml
dependencies:
  just_signals:
    path: ../just_signals  # local path to your fork
```

---

## Coding Guidelines

- Follow the official [Dart style guide](https://dart.dev/guides/language/effective-dart/style).
- All public APIs must have **doc comments** (`///`).
- Prefer `const` constructors wherever possible.
- Do not introduce new dependencies without prior discussion in an issue.
- Keep subsystems decoupled — changes to core signals must not break the widgets or async signals, or `just_game_engine`'s reactive ECS classes built on them.
- Match the existing file and folder structure under `lib/src/` (`core/`, `widgets/`, `async/`). `core/` is one library (`reactive.dart`) split into parts, because signals, computed values and effects share private graph bookkeeping.
- New public APIs must include at least one test in `test/`.

---

## Commit Message Convention

We use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <short summary>
```

| Type | When to use |
|------|-------------|
| `feat` | New feature |
| `fix` | Bug fix |
| `docs` | Documentation only |
| `refactor` | Code change that neither fixes a bug nor adds a feature |
| `test` | Adding or updating tests |
| `chore` | Build process, tooling, dependencies |

**Examples:**
```
feat(physics): add mass-proportional collision resolution
fix(rendering): correct camera transform for non-square viewports
docs(contributing): add development setup section
```

---

## License

By contributing to **Just Signals** you agree that your contributions will be licensed under the [BSD 3-Clause License](LICENSE).
