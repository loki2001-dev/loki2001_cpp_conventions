# Changelog

Breaking changes are marked with **Breaking**. The version must match the three plugin manifests.

## Unreleased

- New skills: `sensor-fusion` (frames, time alignment, calibration, ROS nodes), `media-pipeline` (video and high-rate streams), `gui` (ImGui screens)
- `architecture` skill: remote commands, periodic deadlines, timer resolution, rate measurement and the `PeriodicSchedule` pattern
- `cpp` skill: UTF-8 strings and paths, wide Windows API functions
- `cmake` skill: ways to provide third party libraries with one version list, `.gitattributes` and line endings
- `testing` skill: replay tests against approved results, repository tests on the real DB engine

## 0.4.0

- `verification` skill: `verify.sh` runs clang-format, CMake policy, commit message, convention, clang-tidy and P1, P2, P3, P5 checks and prints `file:line: [RULE] reason. fix: direction`
- Agents apply the verification skill and resolve every failure before reporting completion
- New skills: `storage` (data on disk), `packaging` (installers, services, containers), `embedded` (firmware and C), `library` (shared libraries and SDKs)
- `architecture` skill: execution models, message delivery, timestamp meaning, stream fragments, device writes with read-back, firmware update, stop requests, and the layers `ui`, `pipeline`, `source`, `storage`
- `testing` skill: contracts shared between languages and new fault scenarios. Skipped tests are not passes
- `cpp` skill: the CI template also builds and tests on Windows
- Principles: P3 covers addresses and floating point values, P4 covers unknown states, P5 covers the stop policy of queues. Run `/cpp-conventions:setup` again to update the global instructions
- `verification` skill: new checks `secrets` and `docs`, `do not merge` commits, and `.commit-pattern` for repositories with their own subject format
- **Breaking**: a verification check without input files reports `skipped` and exits with 3 instead of `pass` and 0. `verify.sh` still exits with 0
- **Breaking**: `VERIFY_LOOP_DIRS` includes `src/ui` by default. Existing GUI code may report new P1 and P2 findings
- Fix: P1 and P2 checks did not recognize `submit<T>(...)`, so worker captures in it passed
- Fix: the documented test command used `ctest --test-dir`, which needs CMake 3.20 while the minimum is 3.16
- Fix: the CMake reference form pins `VSLANG`, so that MSVC with Ninja records header dependencies in every console language
- Fix: `.clang-format` used `BreakTemplateDeclarations`, which clang-format 18 (Ubuntu 24.04, the CI template) rejects. It now uses `AlwaysBreakTemplateDeclarations`
- Fix: the test helper example in `cpp` patterns was not clang-formatted

## 0.3.0

- Agent decision and clarification rules: ask instead of guessing safety, protocol and timing values
- Deadlock, crash, SIGSEGV and zombie prevention rules, sanitizer builds and zero-tolerance test criteria
- Convention enforcement: `scripts/check`, CI workflow template, `clang-analyzer-*` in `.clang-tidy`
- Fuzz testing for codecs and parsers with libFuzzer
- Timing and performance contract in the component spec and design record
- Principle exception tracking with `EX-P{n}-{nnn}` markers
- Security rules: TLS, command authentication, secrets, privileges
- Interface evolution and versioning rules, build info header
- Fix: `BlockingWorker::stop()` changed the wait predicate without the mutex and could hang `join()`
- **Breaking**: `.clang-tidy` now enforces method and function naming. Existing projects may need renames

## 0.2.0

- Skills: `cbd`, `architecture`, `cpp`, `testing`, `cmake`, `setup`
