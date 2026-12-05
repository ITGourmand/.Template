# Native (linux, windows, macos), Python and WebAssembly builds of the project in include/<Project>/.
# Prebuilt dependencies: include/<Dependency>/<os>/{bin,include,lib}, <os> being linux, windows, macos or web.

INC_DIR           := include
SRC_DIR           := src
TEST_DIR          := tests
BENCH_DIR         := $(TEST_DIR)/bench
ASSETS_DIR        := assets
PYTHON_EXPORT_DIR := export/PYTHON
WEB_EXPORT_DIR    := export/WEB
OPERATING_SYSTEMS := linux windows macos
Q                 := $(if $(V),,@)

ifeq ($(OS),Windows_NT)
    HOST_OS := windows
else
    HOST_KERNEL := $(shell uname -s)
    HOST_OS := $(if $(filter Linux,$(HOST_KERNEL)),linux,$(if $(filter Darwin,$(HOST_KERNEL)),macos,unknown))
endif
TARGET_OS ?= $(HOST_OS)
ifeq ($(filter $(TARGET_OS),$(OPERATING_SYSTEMS)),)
    $(error TARGET_OS must be linux, windows or macos, not "$(TARGET_OS)")
endif

INCLUDE_FOLDERS := $(patsubst $(INC_DIR)/%/,%,$(wildcard $(INC_DIR)/*/))
DEPENDENCIES    := $(foreach folder,$(INCLUDE_FOLDERS),$(if $(wildcard $(addprefix $(INC_DIR)/$(folder)/,$(OPERATING_SYSTEMS) web)),$(folder)))
PROJECT         := $(filter-out $(DEPENDENCIES),$(INCLUDE_FOLDERS))
ifneq ($(words $(PROJECT)),1)
    $(error include/ must hold exactly one project folder, found "$(PROJECT)"; dependencies go in include/<Dependency>/<os>/)
endif
MODULE       := $(shell printf '%s' '$(PROJECT)' | tr '[:upper:]' '[:lower:]')
VERSION_FILE := $(wildcard VERSION)
VERSION      := $(if $(VERSION_FILE),$(shell cat VERSION),0.0.0)
DEFINES      := -DPROJECT_VERSION=\"$(VERSION)\"
WARNINGS     := -Wall -Wextra -Wpedantic -Werror

LIBRARY_SOURCES := $(shell find $(INC_DIR)/$(PROJECT) -name '*.cpp')
APP_SOURCES     := $(shell find $(SRC_DIR) -name '*.cpp')
TEST_SOURCES    := $(shell find $(TEST_DIR) -path $(BENCH_DIR) -prune -o -name '*.cpp' -print)
BENCH_SOURCES   := $(wildcard $(BENCH_DIR)/*.cpp)

dependency_roots     = $(wildcard $(addsuffix /$(1),$(addprefix $(INC_DIR)/,$(DEPENDENCIES))))
dependency_includes  = $(foreach root,$(1),$(if $(wildcard $(root)/include),-isystem $(root)/include))
dependency_libraries = $(foreach root,$(1),$(wildcard $(addprefix $(root)/lib/,$(2))))
dependency_runtime   = $(sort $(foreach root,$(1),$(wildcard $(root)/bin/*) $(wildcard $(addprefix $(root)/lib/,$(2)))))

# ─── Native ──────────────────────────────────────────────────────────────────

WINDOWS_CROSS_PREFIX := x86_64-w64-mingw32-

LINUX_CXX   ?= g++
MACOS_CXX   ?= clang++
WINDOWS_CXX ?= $(if $(filter windows,$(HOST_OS)),,$(WINDOWS_CROSS_PREFIX))g++

ifeq ($(TARGET_OS),linux)
    NATIVE_CXX       := $(LINUX_CXX)
    NATIVE_AR        := ar
    CXX_STANDARD     ?= gnu++26
    EXE              :=
    OS_CXXFLAGS      :=
    OS_LDFLAGS       := -Wl,-rpath,'$$ORIGIN' $(if $(DEBUG),,-static-libgcc -static-libstdc++)
    LINK_GROUP_START := -Wl,--start-group
    LINK_GROUP_END   := -Wl,--end-group
    LIBRARY_PATTERNS := *.a *.so
    RUNTIME_PATTERNS := *.so *.so.*
else ifeq ($(TARGET_OS),macos)
    NATIVE_CXX       := $(MACOS_CXX)
    NATIVE_AR        := ar
    CXX_STANDARD     ?= gnu++2c
    MACOS_MINIMUM    ?= 14.0
    EXE              :=
    OS_CXXFLAGS      := -mmacosx-version-min=$(MACOS_MINIMUM)
    OS_LDFLAGS       := -mmacosx-version-min=$(MACOS_MINIMUM) -Wl,-rpath,@executable_path
    LIBRARY_PATTERNS := *.a *.dylib
    RUNTIME_PATTERNS := *.dylib
else
    TOOL_PREFIX      := $(if $(filter windows,$(HOST_OS)),,$(WINDOWS_CROSS_PREFIX))
    NATIVE_CXX       := $(WINDOWS_CXX)
    NATIVE_AR        := $(TOOL_PREFIX)ar
    WINDRES          := $(TOOL_PREFIX)windres
    CXX_STANDARD     ?= gnu++26
    EXE              := .exe
    OS_CXXFLAGS      :=
    STDCXXEXP        := $(shell $(NATIVE_CXX) -print-file-name=libstdc++exp.a 2>/dev/null)
    OS_LDFLAGS       := -static -static-libgcc -static-libstdc++ $(if $(filter-out libstdc++exp.a,$(STDCXXEXP)),-lstdc++exp)
    LINK_GROUP_START := -Wl,--start-group
    LINK_GROUP_END   := -Wl,--end-group
    LIBRARY_PATTERNS := *.a *.lib
    RUNTIME_PATTERNS :=
endif

ifeq ($(DEBUG),)
    OPTIMIZATION := -O3
else
    OPTIMIZATION := -O0 -g3 $(if $(filter windows,$(TARGET_OS)),,-fno-omit-frame-pointer -fsanitize=address,undefined)
endif

NATIVE_DIR          := .build/Native/$(TARGET_OS)$(if $(DEBUG),-debug)
NATIVE_OBJ_DIR      := $(NATIVE_DIR)/obj
NATIVE_BIN_DIR      := $(NATIVE_DIR)/bin
NATIVE_DEPENDENCIES := $(call dependency_roots,$(TARGET_OS))
NATIVE_CXXFLAGS     := -std=$(CXX_STANDARD) $(OPTIMIZATION) $(WARNINGS) $(OS_CXXFLAGS) -I$(INC_DIR) $(call dependency_includes,$(NATIVE_DEPENDENCIES)) $(DEFINES)
NATIVE_LIBRARIES    := $(call dependency_libraries,$(NATIVE_DEPENDENCIES),$(LIBRARY_PATTERNS))
NATIVE_LDLIBS       := $(if $(NATIVE_LIBRARIES),$(LINK_GROUP_START) $(NATIVE_LIBRARIES) $(LINK_GROUP_END))
NATIVE_LDFLAGS      := $(if $(DEBUG),$(filter -fsanitize=%,$(OPTIMIZATION))) $(OS_LDFLAGS)
NATIVE_RUNTIME      := $(call dependency_runtime,$(NATIVE_DEPENDENCIES),$(RUNTIME_PATTERNS))

native_objects  = $(patsubst %.cpp,$(NATIVE_OBJ_DIR)/%.o,$(1))
LIBRARY_OBJECTS := $(call native_objects,$(LIBRARY_SOURCES))
APP_OBJECTS     := $(call native_objects,$(APP_SOURCES))
TEST_OBJECTS    := $(call native_objects,$(TEST_SOURCES))
BENCH_OBJECTS   := $(call native_objects,$(BENCH_SOURCES))
RESOURCE_OBJECT := $(if $(filter windows,$(TARGET_OS)),$(patsubst $(ASSETS_DIR)/%.rc,$(NATIVE_OBJ_DIR)/$(ASSETS_DIR)/%.o,$(wildcard $(ASSETS_DIR)/app.rc)))

LIBRARY       := $(NATIVE_BIN_DIR)/lib$(PROJECT).a
APP           := $(NATIVE_BIN_DIR)/$(PROJECT)$(EXE)
TEST_RUNNER   := $(NATIVE_BIN_DIR)/$(PROJECT)Tests$(EXE)
BENCHMARKS    := $(patsubst $(BENCH_DIR)/%.cpp,$(NATIVE_BIN_DIR)/%$(EXE),$(BENCH_SOURCES))
RUNTIME_FILES := $(addprefix $(NATIVE_BIN_DIR)/,$(notdir $(NATIVE_RUNTIME)))

ifeq ($(TARGET_OS),$(HOST_OS))
    RUN_NATIVE :=
else ifeq ($(TARGET_OS),windows)
    WINE       ?= $(firstword $(shell command -v wine wine64 2>/dev/null))
    RUN_NATIVE := WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" WINEPREFIX="$(abspath $(NATIVE_DIR))/wine" $(WINE)
    RUN_ERROR  := $(if $(WINE),,running Windows programs on $(HOST_OS) takes Wine: run inside "nix develop" on x86-64 Linux)
endif
CROSS_BUILD_ERROR := $(if $(filter $(TARGET_OS),$(HOST_OS) windows),,building for $(TARGET_OS) takes a $(TARGET_OS) machine)

# ─── Python (host only) ──────────────────────────────────────────────────────

PYTHON       ?= python3
PYTHON_QUERY := import nanobind, os, sys, sysconfig; \
    setting = sysconfig.get_config_var; \
    libs = os.path.join(sys.base_prefix, 'libs'); \
    library = (setting('LDLIBRARY') or '').removeprefix('lib').split('.dll')[0] or f'python{sys.version_info[0]}{sys.version_info[1]}'; \
    link = f'-L{libs if os.path.isdir(libs) else setting(\"LIBDIR\")} -l{library}' if os.name == 'nt' else ''; \
    print(os.path.dirname(nanobind.__file__), sysconfig.get_paths()['include'], setting('EXT_SUFFIX'), int(bool(setting('Py_GIL_DISABLED'))), link)
PYTHON_CONFIGURATION := $(if $(filter $(TARGET_OS),$(HOST_OS)),$(shell $(PYTHON) -c "$(PYTHON_QUERY)" 2>/dev/null))

NANOBIND_DIR       := $(word 1,$(PYTHON_CONFIGURATION))
PYTHON_INCLUDE     := $(word 2,$(PYTHON_CONFIGURATION))
PYTHON_EXT_SUFFIX  := $(word 3,$(PYTHON_CONFIGURATION))
PYTHON_ABI_FLAGS   := $(if $(filter 1,$(word 4,$(PYTHON_CONFIGURATION))),-DNB_FREE_THREADED)
PYTHON_LINK        := $(wordlist 5,6,$(PYTHON_CONFIGURATION))
PYTHON_DIR         := .build/Python/$(TARGET_OS)
PYTHON_OBJ_DIR     := $(PYTHON_DIR)/obj
PYTHON_BIN_DIR     := $(PYTHON_DIR)/bin
PYTHON_PACKAGE_DIR := $(PYTHON_BIN_DIR)/$(MODULE)
PYTHON_EXTENSION   := $(PYTHON_PACKAGE_DIR)/_$(MODULE)$(PYTHON_EXT_SUFFIX)
PYTHON_STUBS       := $(PYTHON_PACKAGE_DIR)/_$(MODULE).pyi
PYTHON_OBJECTS     := $(patsubst %.cpp,$(PYTHON_OBJ_DIR)/%.o,$(LIBRARY_SOURCES) $(wildcard $(PYTHON_EXPORT_DIR)/*.cpp))
NANOBIND_OBJECT    := $(PYTHON_OBJ_DIR)/nanobind/nb_combined.o
PYTHON_FILES       := $(patsubst $(PYTHON_EXPORT_DIR)/$(MODULE)/%,$(PYTHON_PACKAGE_DIR)/%,$(wildcard $(PYTHON_EXPORT_DIR)/$(MODULE)/*)) $(PYTHON_PACKAGE_DIR)/py.typed
PYTHON_RUNTIME     := $(addprefix $(PYTHON_PACKAGE_DIR)/,$(notdir $(NATIVE_RUNTIME)))
PYTHON_CXXFLAGS    := -std=$(CXX_STANDARD) -O3 $(WARNINGS) $(OS_CXXFLAGS) -fPIC -fvisibility=hidden $(PYTHON_ABI_FLAGS) -I$(INC_DIR) \
                      $(call dependency_includes,$(NATIVE_DEPENDENCIES)) -isystem $(NANOBIND_DIR)/include -isystem $(PYTHON_INCLUDE) $(DEFINES)
NANOBIND_CXXFLAGS  := -std=c++17 -O3 $(OS_CXXFLAGS) -fPIC -fvisibility=hidden -fno-strict-aliasing -DNB_BUILD -DNB_COMPACT_ASSERTIONS -DNDEBUG $(PYTHON_ABI_FLAGS) \
                      -I$(NANOBIND_DIR)/include -I$(NANOBIND_DIR)/ext/robin_map/include -isystem $(PYTHON_INCLUDE)
PYTHON_LDFLAGS.linux   := -shared -static-libgcc -static-libstdc++ -Wl,--exclude-libs,ALL -Wl,-rpath,'$$ORIGIN'
PYTHON_LDFLAGS.macos   := -shared -undefined dynamic_lookup $(OS_LDFLAGS:@executable_path=@loader_path)
PYTHON_LDFLAGS.windows := -shared -static -static-libgcc -static-libstdc++ $(PYTHON_LINK)

# ─── WebAssembly (built on the host, into the host folder) ───────────────────

EMXX             ?= em++
NODE             ?= node
WEB_CXX_STANDARD ?= gnu++2c
WEB_DIR          := .build/Web/$(TARGET_OS)
WEB_OBJ_DIR      := $(WEB_DIR)/obj
WEB_BIN_DIR      := $(WEB_DIR)/bin
WEB_DEPENDENCIES := $(call dependency_roots,web)
WEB_OBJECTS      := $(patsubst %.cpp,$(WEB_OBJ_DIR)/%.o,$(LIBRARY_SOURCES) $(wildcard $(WEB_EXPORT_DIR)/*.cpp))
WEB_MODULE       := $(WEB_BIN_DIR)/$(MODULE).mjs
WEB_PACKAGE      := $(WEB_BIN_DIR)/package.json
WEB_CXXFLAGS     := -std=$(WEB_CXX_STANDARD) -O3 -fwasm-exceptions $(WARNINGS) -I$(INC_DIR) $(call dependency_includes,$(WEB_DEPENDENCIES)) $(DEFINES)
WEB_LDFLAGS      := -O3 -fwasm-exceptions -lembind -sMODULARIZE=1 -sEXPORT_ES6=1 -sSINGLE_FILE=1 -sENVIRONMENT=web,worker,node -sALLOW_MEMORY_GROWTH=1
WEB_LDLIBS       := $(call dependency_libraries,$(WEB_DEPENDENCIES),*.a)

# ─── What this machine can build ─────────────────────────────────────────────

HAS_WINDOWS_CROSS := $(if $(filter windows,$(HOST_OS)),,$(shell command -v $(WINDOWS_CROSS_PREFIX)g++ 2>/dev/null))
HAS_WINE          := $(shell command -v wine wine64 2>/dev/null)
HAS_PYTHON        := $(NANOBIND_DIR)
HAS_WEB           := $(shell command -v $(EMXX) 2>/dev/null)
HAS_NODE          := $(shell command -v $(NODE) 2>/dev/null)
NEXT_MAKE         := $(MAKE) --no-print-directory
COMPILE_COMMANDS  := .build/compile_commands.json
editor_flags       = $(filter-out -Werror -DPROJECT_VERSION=%,$(1)) -DPROJECT_VERSION=\\\"$(VERSION)\\\"

.DEFAULT_GOAL := all

help:
	@echo "make                  everything this machine can build: native, windows, python, web"
	@echo "make native           app, library, tests and benchmarks for TARGET_OS (default: $(HOST_OS))"
	@echo "make linux|windows|macos"
	@echo "make python | web     the Python package and the WebAssembly module"
	@echo "make test             every suite this machine can run (FILTER=name for the C++ tests)"
	@echo "make test-native | test-windows | test-python | test-web"
	@echo "make run ARGS=...     build and run $(PROJECT)"
	@echo "make bench            build and run tests/bench/*.cpp"
	@echo "make DEBUG=1 ...      -O0 -g3 with sanitizers, in .build/Native/<os>-debug"
	@echo "tools: LINUX_CXX=$(LINUX_CXX) MACOS_CXX=$(MACOS_CXX) WINDOWS_CXX=$(WINDOWS_CXX) PYTHON=$(PYTHON) EMXX=$(EMXX) NODE=$(NODE)"
	@echo "make compile-commands the editor's compilation database (.build/compile_commands.json)"
	@echo "make rename NAME=New  rename $(PROJECT) everywhere"
	@echo "make clean"

all:
	+$(Q)$(NEXT_MAKE) TARGET_OS=$(HOST_OS) native
	+$(Q)$(if $(HAS_WINDOWS_CROSS),$(NEXT_MAKE) TARGET_OS=windows native,echo "⏭️  windows skipped: $(WINDOWS_CROSS_PREFIX)g++ not found (nix develop provides it)")
	+$(Q)$(if $(HAS_PYTHON),$(NEXT_MAKE) TARGET_OS=$(HOST_OS) python,echo "⏭️  python skipped: $(PYTHON) cannot import nanobind (nix develop provides it)")
	+$(Q)$(if $(HAS_WEB),$(NEXT_MAKE) TARGET_OS=$(HOST_OS) web,echo "⏭️  web skipped: $(EMXX) not found (nix develop provides it)")

test:
	+$(Q)$(NEXT_MAKE) TARGET_OS=$(HOST_OS) test-native
	+$(Q)$(if $(and $(HAS_WINDOWS_CROSS),$(HAS_WINE)),$(NEXT_MAKE) TARGET_OS=windows test-native,echo "⏭️  windows tests skipped: they take $(WINDOWS_CROSS_PREFIX)g++ and Wine")
	+$(Q)$(if $(HAS_PYTHON),$(NEXT_MAKE) TARGET_OS=$(HOST_OS) test-python,echo "⏭️  python tests skipped: $(PYTHON) cannot import nanobind")
	+$(Q)$(if $(and $(HAS_WEB),$(HAS_NODE)),$(NEXT_MAKE) TARGET_OS=$(HOST_OS) test-web,echo "⏭️  web tests skipped: they take $(EMXX) and $(NODE)")

linux windows macos:
	+$(Q)$(NEXT_MAKE) TARGET_OS=$@ native

test-windows:
	+$(Q)$(NEXT_MAKE) TARGET_OS=windows test-native

native: $(APP) $(LIBRARY) $(TEST_RUNNER) $(BENCHMARKS) $(if $(filter $(TARGET_OS),$(HOST_OS)),compile-commands)

test-native: native
	$(if $(RUN_ERROR),$(error $(RUN_ERROR)))
	@echo "🧪 Tests [$(TARGET_OS)$(if $(DEBUG),-debug)]"
	$(Q)$(RUN_NATIVE) $(TEST_RUNNER) $(FILTER)

run: native
	$(if $(RUN_ERROR),$(error $(RUN_ERROR)))
	$(Q)$(RUN_NATIVE) $(APP) $(ARGS)

bench: native
	$(if $(RUN_ERROR),$(error $(RUN_ERROR)))
	$(Q)for benchmark in $(BENCHMARKS); do echo "⏱️  $$benchmark"; $(RUN_NATIVE) $$benchmark || exit 1; done

$(APP) $(LIBRARY) $(TEST_RUNNER) $(BENCHMARKS) $(RUNTIME_FILES): | native-toolchain

native-toolchain:
	$(if $(CROSS_BUILD_ERROR),$(error $(CROSS_BUILD_ERROR)))
	$(if $(shell command -v $(NATIVE_CXX) 2>/dev/null),,$(error $(NATIVE_CXX) not found: run inside "nix develop"))

$(LIBRARY): $(LIBRARY_OBJECTS)
	@mkdir -p $(@D)
	@echo "📦 [$(TARGET_OS)] $@"
	$(Q)rm -f $@ && $(NATIVE_AR) rcs $@ $^

$(APP): $(APP_OBJECTS) $(RESOURCE_OBJECT) $(LIBRARY) | $(RUNTIME_FILES)
	@echo "🔗 [$(TARGET_OS)] $@"
	$(Q)$(NATIVE_CXX) $^ $(NATIVE_LDLIBS) -o $@ $(NATIVE_LDFLAGS)

$(TEST_RUNNER): $(TEST_OBJECTS) $(LIBRARY) | $(RUNTIME_FILES)
	@echo "🔗 [$(TARGET_OS)] $@"
	$(Q)$(NATIVE_CXX) $^ $(NATIVE_LDLIBS) -o $@ $(NATIVE_LDFLAGS)

$(BENCHMARKS): $(NATIVE_BIN_DIR)/%$(EXE): $(NATIVE_OBJ_DIR)/$(BENCH_DIR)/%.o $(LIBRARY) | $(RUNTIME_FILES)
	@echo "🔗 [$(TARGET_OS)] $@"
	$(Q)$(NATIVE_CXX) $^ $(NATIVE_LDLIBS) -o $@ $(NATIVE_LDFLAGS)

$(NATIVE_OBJ_DIR)/%.o: %.cpp $(VERSION_FILE) | native-toolchain
	@mkdir -p $(@D)
	@echo "🔨 [$(TARGET_OS)] $<"
	$(Q)$(NATIVE_CXX) $(NATIVE_CXXFLAGS) -MMD -MP -c $< -o $@

$(NATIVE_OBJ_DIR)/$(ASSETS_DIR)/%.o: $(ASSETS_DIR)/%.rc $(VERSION_FILE)
	@mkdir -p $(@D)
	@echo "🎨 [$(TARGET_OS)] $<"
	$(Q)$(WINDRES) $< -O coff -o $@

define copy_runtime_file
$(2)/$(notdir $(1)): $(1)
	@mkdir -p $$(@D)
	$(Q)rm -rf $$@ && cp -RP $$< $$@
endef
$(foreach file,$(NATIVE_RUNTIME),$(eval $(call copy_runtime_file,$(file),$(NATIVE_BIN_DIR))))
$(foreach file,$(NATIVE_RUNTIME),$(eval $(call copy_runtime_file,$(file),$(PYTHON_PACKAGE_DIR))))

ifeq ($(HAS_PYTHON),)
python test-python:
	$(error $(if $(filter $(TARGET_OS),$(HOST_OS)),$(PYTHON) cannot import nanobind: run inside "nix develop" or "pip install nanobind",the Python package is built for the host only))
else
python: $(PYTHON_EXTENSION) $(PYTHON_FILES) $(PYTHON_STUBS) $(PYTHON_RUNTIME)

test-python: python
	@echo "🐍 Python tests [$(PYTHON_PACKAGE_DIR)]"
	$(Q)PYTHONPATH=$(PYTHON_BIN_DIR) PYTHONPYCACHEPREFIX=$(abspath $(PYTHON_OBJ_DIR))/pycache $(PYTHON) -m unittest discover -s $(PYTHON_EXPORT_DIR)/tests
endif

$(PYTHON_EXTENSION): $(PYTHON_OBJECTS) $(NANOBIND_OBJECT)
	@mkdir -p $(@D)
	@echo "🐍 $@"
	$(Q)$(NATIVE_CXX) $^ $(NATIVE_LDLIBS) -o $@ $(PYTHON_LDFLAGS.$(TARGET_OS))

$(PYTHON_OBJ_DIR)/%.o: %.cpp $(VERSION_FILE)
	@mkdir -p $(@D)
	@echo "🔨 [python] $<"
	$(Q)$(NATIVE_CXX) $(PYTHON_CXXFLAGS) -MMD -MP -c $< -o $@

$(NANOBIND_OBJECT): $(NANOBIND_DIR)/src/nb_combined.cpp
	@mkdir -p $(@D)
	@echo "🔨 [python] nanobind"
	$(Q)$(NATIVE_CXX) $(NANOBIND_CXXFLAGS) -c $< -o $@

$(PYTHON_PACKAGE_DIR)/%: $(PYTHON_EXPORT_DIR)/$(MODULE)/%
	@mkdir -p $(@D)
	$(Q)cp $< $@

$(PYTHON_PACKAGE_DIR)/py.typed:
	@mkdir -p $(@D)
	$(Q)touch $@

$(PYTHON_STUBS): $(PYTHON_EXTENSION) $(filter %.py,$(PYTHON_FILES))
	@echo "🐍 $@"
	$(Q)PYTHONPATH=$(PYTHON_BIN_DIR) PYTHONPYCACHEPREFIX=$(abspath $(PYTHON_OBJ_DIR))/pycache $(PYTHON) -m nanobind.stubgen -q -m $(MODULE)._$(MODULE) -o $@

ifeq ($(HAS_WEB),)
web test-web:
	$(error $(EMXX) not found: run inside "nix develop")
else
web: $(WEB_MODULE) $(WEB_PACKAGE)

test-web: web
	$(if $(HAS_NODE),,$(error $(NODE) not found: run inside "nix develop"))
	@echo "🌐 WebAssembly tests [$(WEB_MODULE)]"
	$(Q)WEB_MODULE="$(abspath $(WEB_MODULE))" $(NODE) --test $(wildcard $(WEB_EXPORT_DIR)/tests/*.test.mjs)
endif

$(WEB_MODULE): $(WEB_OBJECTS)
	@mkdir -p $(@D)
	@echo "🌐 $@"
	$(Q)$(EMXX) $^ $(WEB_LDLIBS) -o $@ $(WEB_LDFLAGS)

$(WEB_OBJ_DIR)/%.o: %.cpp $(VERSION_FILE)
	@mkdir -p $(@D)
	@echo "🔨 [web] $<"
	$(Q)$(EMXX) $(WEB_CXXFLAGS) -MMD -MP -c $< -o $@

$(WEB_PACKAGE): $(WEB_EXPORT_DIR)/package.json $(VERSION_FILE)
	@mkdir -p $(@D)
	$(Q)sed 's/"version": "[^"]*"/"version": "$(VERSION)"/' $< > $@

EDITOR_CXX  := $(or $(shell command -v $(firstword $(NATIVE_CXX)) 2>/dev/null),$(NATIVE_CXX)) $(wordlist 2,99,$(NATIVE_CXX))
EDITOR_EMXX := $(or $(shell command -v $(EMXX) 2>/dev/null),$(EMXX))

compile-commands:
	@mkdir -p $(dir $(COMPILE_COMMANDS))
	@{ \
	    separator='['; \
	    entry() { printf '%s\n  {"directory": "%s", "file": "%s", "command": "%s -c %s"}' "$$separator" '$(CURDIR)' "$$2" "$$1" "$$2"; separator=','; }; \
	    for source in $(LIBRARY_SOURCES) $(APP_SOURCES) $(TEST_SOURCES) $(BENCH_SOURCES); do entry '$(strip $(EDITOR_CXX)) $(call editor_flags,$(NATIVE_CXXFLAGS))' "$$source"; done; \
	    $(if $(HAS_PYTHON),for source in $(wildcard $(PYTHON_EXPORT_DIR)/*.cpp); do entry '$(strip $(EDITOR_CXX)) $(call editor_flags,$(PYTHON_CXXFLAGS))' "$$source"; done;) \
	    $(if $(HAS_WEB),for source in $(wildcard $(WEB_EXPORT_DIR)/*.cpp); do entry '$(EDITOR_EMXX) $(call editor_flags,$(WEB_CXXFLAGS))' "$$source"; done;) \
	    printf '\n]\n'; \
	} > $(COMPILE_COMMANDS).new
	@if cmp -s $(COMPILE_COMMANDS).new $(COMPILE_COMMANDS); then rm $(COMPILE_COMMANDS).new; else mv $(COMPILE_COMMANDS).new $(COMPILE_COMMANDS); echo "🧭 $(COMPILE_COMMANDS)"; fi

rename:
	$(if $(shell printf '%s' '$(NAME)' | grep -E '^[A-Za-z_][A-Za-z0-9_]*$$'),,$(error usage: make rename NAME=NewName, a C++ identifier))
	$(Q)old='$(PROJECT)'; new='$(NAME)'; \
	oldLower=$$(printf '%s' "$$old" | tr '[:upper:]' '[:lower:]'); newLower=$$(printf '%s' "$$new" | tr '[:upper:]' '[:lower:]'); \
	oldUpper=$$(printf '%s' "$$old" | tr '[:lower:]' '[:upper:]'); newUpper=$$(printf '%s' "$$new" | tr '[:lower:]' '[:upper:]'); \
	substitute() { sed -e "s/$$old/$$new/g" -e "s/$$oldLower/$$newLower/g" -e "s/$$oldUpper/$$newUpper/g"; }; \
	grep -rlI --exclude-dir=.git --exclude-dir=.build --exclude-dir=.direnv -e "$$old" -e "$$oldLower" -e "$$oldUpper" . | while IFS= read -r file; do \
	    substitute < "$$file" > "$$file.renaming" && cat "$$file.renaming" > "$$file" && rm "$$file.renaming"; \
	done; \
	find . \( -name .git -o -name .build -o -name .direnv \) -prune -o \( -name "*$$old*" -o -name "*$$oldLower*" -o -name "*$$oldUpper*" \) -print | sort -r | while IFS= read -r path; do \
	    mv "$$path" "$$(dirname "$$path")/$$(basename "$$path" | substitute)"; \
	done; \
	echo "✅ $$old is now $$new"

clean:
	rm -rf .build

-include $(LIBRARY_OBJECTS:.o=.d) $(APP_OBJECTS:.o=.d) $(TEST_OBJECTS:.o=.d) $(BENCH_OBJECTS:.o=.d) $(PYTHON_OBJECTS:.o=.d) $(WEB_OBJECTS:.o=.d)

.PHONY: help all test linux windows macos test-windows native test-native run bench native-toolchain python test-python web test-web compile-commands rename clean
