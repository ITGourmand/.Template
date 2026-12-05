# MyProject

A C++26 project built for Linux, Windows and macOS, and exported to Python and WebAssembly.

## Start

```sh
nix develop                # or: direnv allow
make rename NAME=NewName   # once, right after creating the repository from the template
make                       # everything this machine can build
make test                  # builds, then runs every test suite
make benchmark             # builds, then runs the programs of tests/bench
```

These are all the commands, with `make linux`, `make windows` and `make macos` to build the programs for one system only; the top of the `Makefile` lists them with their options. The editor's compilation database (`.build/compile_commands.json`, with the absolute path of the compiler of the Nix shell) is written by direnv on entering the folder and by every build for this system. `make rename` replaces `MyProject`, `myproject` and `MYPROJECT` in the files and their names.

## Layout

```
src/                         the program: main.cpp drives the library
include/MyProject/           the library (.hpp and .cpp)
include/<Dependency>/<os>/   prebuilt dependencies, see below
export/PYTHON/               Bindings.cpp (nanobind), myproject/ (the package), tests/
export/WEB/                  Bindings.cpp (embind), package.json, tests/
tests/                       *.cpp (C++ tests), tools/ (test runner), bench/ (one program per file), data/
assets/                      app.rc (Windows version information)
.build/{Native,Python,Web}/{linux,windows,macos}/{bin,obj}
.github/                     CI, releases (and quick-start.md, the examples of their pages), Dependabot
pyproject.toml               the pip package (export/PYTHON/CMakeLists.txt builds the module)
```

## What to fill

- Library code in `include/MyProject/`, program in `src/main.cpp`.
- C++ tests: any `tests/*.cpp` with `TEST_CASE(name) { Testing::expectEqual(actual, expected); }`.
- Python: add `module.def(...)` lines in `export/PYTHON/Bindings.cpp`; tests in `export/PYTHON/tests/test_*.py` (unittest).
- WebAssembly: add `emscripten::function(...)` lines in `export/WEB/Bindings.cpp`; tests in `export/WEB/tests/*.test.mjs` (node:test).
- Benchmarks: any `tests/bench/*.cpp` with its own `main`.
- Releases: the examples of `.github/quick-start.md`, which end the page of each one.

## Dependencies

A folder of `include/` holding `linux/`, `windows/`, `macos/` or `web/` is a dependency; the other folder is the project.

```
include/<Dependency>/<os>/include   added with -isystem
include/<Dependency>/<os>/lib       every library linked (.a, plus .so / .dylib / .lib depending on the system)
include/<Dependency>/<os>/bin       copied next to the programs (DLLs, shared libraries)
```

Put one flavor of each library (static or shared). Static libraries linked into the Python module must be built with `-fPIC`. The WebAssembly build only uses `include/<Dependency>/web/`.

## Builds

`make` builds these parts, and `make test` tests them:

| Part | Output | Tests |
|---|---|---|
| `linux` or `macos`, this system | `.build/Native/<system>/bin`: the program, `libMyProject.a`, the test runner, the benchmarks | `tests/*.cpp` |
| `windows` | the same in `.build/Native/windows/bin`, cross-compiled with MinGW | `tests/*.cpp`, through Wine |
| `python` | `.build/Python/<host>/bin/myproject` (with type stubs) | `export/PYTHON/tests` |
| `web` | `.build/Web/<host>/bin/myproject.mjs` (the WebAssembly inside) and `package.json` | `export/WEB/tests`, under Node |

A part whose tool this machine lacks is skipped with a message; `nix develop` on x86-64 Linux has every tool.

| Option | Effect |
|---|---|
| `DEBUG=1` | `-O0 -g3` with sanitizers, in `.build/Native/<system>-debug` |
| `ONLY="linux python"` | `make` and `make test` cover only the parts named, and a tool they lack is an error instead of a skipped part (what the CI uses) |
| `FILTER=text` | `make test` runs only the C++ tests whose name holds the text |
| `STATIC=1` | Linux programs that hold the C library too and run on any Linux, in `.build/Native/linux-static`; what the releases use. Not for a program that loads libraries itself (OpenGL, Vulkan, plugins) |
| `V=1` | shows the commands |

`rm -rf .build` starts again from nothing. `nix build` and `nix flake check` give the program and the library, after the C++ tests.

Compiler flags: `-std=gnu++26 -O3 -Wall -Wextra -Wpedantic -Werror` (`gnu++2c` with Clang and Emscripten). The tools can be chosen with `LINUX_CXX`, `MACOS_CXX`, `WINDOWS_CXX`, `PYTHON`, `EMXX` and `NODE`, for example `make LINUX_CXX=clang++`. `VERSION`, written by the release workflow, sets `PROJECT_VERSION`.

## CI and releases

- **CI** (`.github/workflows/ci.yml`), on every push and pull request: native builds and tests on Linux x86-64 and
  ARM64 (also with sanitizers), macOS ARM64 and Windows (MSYS2), Python built by the Makefile and installed by pip,
  WebAssembly under Node, the whole Nix toolchain (`make`, `make test` with Wine, `nix flake check`), and lint.
- **Release** (`.github/workflows/release.yml`): Actions > Release > Run workflow. `bump: auto` reads the commits
  since the last tag as Conventional Commits (`feat!:` or `BREAKING CHANGE:` → major, `feat:` → minor, anything else
  → patch), writes `VERSION`, tags, builds, tests, and publishes a GitHub release: native archives (Linux x86-64 and
  ARM64, fully static, macOS ARM64, Windows), Python wheels for these systems, Alpine and Pyodide, the source
  distribution, and the WebAssembly module (zip and npm package).
- **The page of a release** lists the files by system, with the commands that install them and their checksums, then the
  commits grouped by type, then the examples of `.github/quick-start.md`. A release waits for Linux, Windows x86-64 and
  WebAssembly; it goes out without the macOS program or the wheels of macOS, Windows and Pyodide if their builds fail,
  and its page says so.
- **PyPI and npm**: once they trust this workflow, set `PUBLISH_PYPI` and `PUBLISH_NPM` to `"true"` at the top of
  `release.yml`, which says how.
- **Dependabot** updates the pinned actions once a month, in one grouped pull request.

`pip install .` builds the Python package from source with CMake (scikit-build-core).
