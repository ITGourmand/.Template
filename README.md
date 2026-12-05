# MyProject

A C++26 project built for Linux, Windows and macOS, and exported to Python and WebAssembly.

## Start

```sh
nix develop                # or: direnv allow
make rename NAME=NewName   # once, right after creating the repository from the template
make                       # everything this machine can build
make test                  # every suite this machine can run
```

`make help` lists every target. The editor's compilation database (`.build/compile_commands.json`, with the absolute path of the compiler of the Nix shell) is written by direnv on entering the folder and by every native build. `make rename` replaces `MyProject`, `myproject` and `MYPROJECT` in the files and their names.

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
.github/                     CI, releases, Dependabot
pyproject.toml               the pip package (export/PYTHON/CMakeLists.txt builds the module)
```

## What to fill

- Library code in `include/MyProject/`, program in `src/main.cpp`.
- C++ tests: any `tests/*.cpp` with `TEST_CASE(name) { Testing::expectEqual(actual, expected); }`.
- Python: add `module.def(...)` lines in `export/PYTHON/Bindings.cpp`; tests in `export/PYTHON/tests/test_*.py` (unittest).
- WebAssembly: add `emscripten::function(...)` lines in `export/WEB/Bindings.cpp`; tests in `export/WEB/tests/*.test.mjs` (node:test).
- Benchmarks: any `tests/bench/*.cpp` with its own `main`.

## Dependencies

A folder of `include/` holding `linux/`, `windows/`, `macos/` or `web/` is a dependency; the other folder is the project.

```
include/<Dependency>/<os>/include   added with -isystem
include/<Dependency>/<os>/lib       every library linked (.a, plus .so / .dylib / .lib depending on the system)
include/<Dependency>/<os>/bin       copied next to the programs (DLLs, shared libraries)
```

Put one flavor of each library (static or shared). Static libraries linked into the Python module must be built with `-fPIC`. The WebAssembly build only uses `include/<Dependency>/web/`.

## Builds

| Command | Output |
|---|---|
| `make native` (or `linux`, `macos`) | `.build/Native/<host>/bin`: the program, `libMyProject.a`, the test runner, the benchmarks |
| `make windows` | `.build/Native/windows/bin`, cross-compiled with MinGW; `make test-windows` runs the tests through Wine |
| `make python` | `.build/Python/<host>/bin/myproject` (with type stubs) |
| `make web` | `.build/Web/<host>/bin/myproject.mjs` (the WebAssembly inside) and `package.json` |
| `make DEBUG=1 ...` | `-O0 -g3` with sanitizers, in `.build/Native/<os>-debug` |
| `nix build` / `nix flake check` | the program and the library, after the C++ tests |

Compiler flags: `-std=gnu++26 -O3 -Wall -Wextra -Wpedantic -Werror` (`gnu++2c` with Clang and Emscripten). The tools can be chosen with `LINUX_CXX`, `MACOS_CXX`, `WINDOWS_CXX`, `PYTHON`, `EMXX` and `NODE`, for example `make LINUX_CXX=clang++`. `VERSION`, written by the release workflow, sets `PROJECT_VERSION`.

## CI and releases

- **CI** (`.github/workflows/ci.yml`), on every push and pull request: native builds and tests on Linux x86-64 and
  ARM64 (also with sanitizers), macOS ARM64 and Windows (MSYS2), Python built by the Makefile and installed by pip,
  WebAssembly under Node, the whole Nix toolchain (`make`, `make test` with Wine, `nix flake check`), and lint.
- **Release** (`.github/workflows/release.yml`): Actions > Release > Run workflow. `bump: auto` reads the commits
  since the last tag as Conventional Commits (`feat!:` or `BREAKING CHANGE:` → major, `feat:` → minor, anything else
  → patch), writes `VERSION`, tags, builds, tests, and publishes a GitHub release: native archives (Linux x86-64 and
  ARM64, macOS ARM64, Windows), the WebAssembly module (zip and npm package), Python wheels and the source
  distribution, with checksums and notes grouped by commit type.
- **PyPI and npm**: declare the trusted publisher (this repository, `release.yml`, environments `pypi` and `npm`) on
  pypi.org and npmjs.com, then set the repository variables `PUBLISH_PYPI` and `PUBLISH_NPM` to `true`.
- **Dependabot** updates the pinned actions once a month, in one grouped pull request.

`pip install .` builds the Python package from source with CMake (scikit-build-core).
