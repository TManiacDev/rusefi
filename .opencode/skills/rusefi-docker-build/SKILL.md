---
name: rusefi-docker-build
description: Build, test, simulate or troubleshoot rusEFI inside the local docker dev container (docker/, image rusefi-dev:local). Use for firmware, unit test, simulator or Java builds on this machine, and whenever a rusEFI build fails on generated config headers, stale sentinels, or a "static assertion failed" in page_*_generated.h.
---

# rusEFI container build (local setup)

Everything for rusEFI is built inside `rusefi-dev:local`. The Windows/WSL host
has **no** ARM compiler, no JDK and no `make` - only `git`, Docker Desktop and
WSL 2. Do not install a toolchain on the host and do not build outside the
container.

## When to use this skill

- building firmware, unit tests, the Linux simulator or the Java tools
- a build fails with `static assertion failed`, `page_4_generated.h`,
  `Permission denied`, or "toolchain not found"
- the working tree looks "dirty" after a build
- someone wants to reset or fully clean the build environment

## Quick commands

Run from the repository root (`~/src/rusefi`):

```bash
./docker/rusefi.sh fw                 # firmware, BOARD=f407-discovery (default)
./docker/rusefi.sh fw BOARD=nucleo_f429     # other board (path below firmware/config/boards)
./docker/rusefi.sh test               # unit tests (1976 tests, ~4 min cold)
./docker/rusefi.sh sim                # Linux simulator
./docker/rusefi.sh enums              # codegen: enums + docs
./docker/rusefi.sh java               # :ui:shadowJar + :ts_plugin_launcher
./docker/rusefi.sh shell              # interactive shell in the container
./docker/rusefi.sh verify             # toolchain/JDK/uid self test
./docker/rusefi.sh reset-generated    # restore generated sources + drop sentinels
./docker/rusefi.sh build-offline      # rusefi-offline:local with Gradle cache
./docker/rusefi.sh verify-offline     # firmware build with --network none
./docker/rusefi.sh clean-all          # remove build dirs, sentinels, volumes (-y)
```

`docker/Makefile` is only a shim (`make -f docker/Makefile fw`), the script is
the supported path. Typical times: firmware ~50 s warm / ~2 min from scratch,
unit tests ~4 min, simulator ~45 s, Java ~30 s.

## Layout

| Path | Purpose |
|---|---|
| `docker/Dockerfile` | toolchain image, pinned ARM GCC + JDK 17/11, non-root user `dev` |
| `docker/Dockerfile.offline` | `rusefi-dev:local` + warmed Gradle cache, for `--network none` |
| `.dockerignore` | trims the offline build context from 6 GB to ~1 GB |
| `docker/docker-compose.yml` | service `rusefi`, project `rusefi-dev`, bind mount `..:/work` |
| `docker/rusefi.sh` | host helper, all commands above |
| `docker/Makefile` | optional shim for people with `make` |
| `docker/README.md` | user facing quick start |

## Pinned versions (must stay in sync with CI)

- ARM GNU toolchain **14.2.rel1**, MD5 of `bin/arm-none-eabi-ld` = `74515a27fb04b300fdefa666bd03255b`
  (same value as `firmware/provide_gcc.sh`)
- JDK **17** primary, JDK **11** only for the Gradle toolchain in `build.gradle`
- base image `ubuntu:24.04` (the in-repo `.devcontainer/Dockerfile` uses EOL `mantic` - do not use it)

## Invariants

- The checkout must live on the Linux filesystem (`~/src/rusefi`). A bind mount
  from `/mnt/...` (NTFS/9p) makes builds several times slower.
- The image is built with the host UID/GID (`RUSEFI_UID`/`RUSEFI_GID`). Codegen
  writes into the source tree; with the mapping those files stay owned by the
  developer instead of root.
- Caches live in the named volumes `rusefi-dev_gradle-cache` and
  `rusefi-dev_ccache`, never in the repo.
- Simulator ports 29001/29002 are published on 127.0.0.1 only.

## VS Code (two windows, one checkout)

| Window | How to open | Use |
|---|---|---|
| 1 | "Dev Containers: Reopen in Container" -> pick **rusEFI (docker)** | build, test, IntelliSense, terminal |
| 2 | open `\\wsl.localhost\Ubuntu-24.04\home\<user>\src\rusefi` on Windows | `F5` only: flash + debug via CubeIDE binaries |

- `.devcontainer/rusefi-docker/devcontainer.json` attaches to
  `docker/docker-compose.yml`, so the IDE uses the same image, volumes and
  ports as `rusefi.sh`. The image must exist first (`./docker/rusefi.sh build`).
  The upstream `.devcontainer/devcontainer.json` is untouched - it still points
  at the EOL `ubuntu:mantic` image.
- Container tasks: `Build Firmware (f407-discovery)`, `Build Unit Tests`,
  `Build Simulator`, `Clean Firmware`.
- The Windows window must **not** build: the upstream tasks fall back to
  `wsl bash -lc 'make ...'` and there is no toolchain in WSL.
- `Debug F40x (Windows host, ST-LINK)` and `... (CubeIDE OpenOCD)` use CubeIDE's
  GDB plus ST's gdbserver or OpenOCD, and `sourceFileMap` maps `/work` onto
  `${workspaceFolder}`. Both have **no** preLaunchTask on purpose.
- `compile_commands.json` (clangd) is **not** obtainable here: every `make` run
  forks Gradle (`java_tools.mk` `.FORCE` targets) and `bear -- make` waits for
  that daemon forever - tested twice, 600 s timeout each. Use the cpptools
  heuristics instead.

## Pitfalls (all observed on this machine)

**1. Generated files are dirty after every build - that is normal.**
`page_3_generated.h`, `page_4_generated.h`, `VariableRegistryValues.java`,
`rusefi_generated_*.h`, `firmware/tunerstudio/generated/*.ini` and
`ramdisk_image*.h` are rewritten by the build. Upstream comment in
`firmware/common.mk:73`: the shared copy is "whatever board regenerated it last".
So `page_4_generated.h` is 700 bytes when committed and 1268 bytes after an
f407-discovery build.

**2. Never `git checkout` those files and then build.**
Make regenerates an output only when its sentinel is older
(`firmware/rusefi_config.mk:98-114`). After `git checkout` the stale neutral
header wins and the build dies with:

```
page_4_generated.h:100: error: static assertion failed
  static_assert(sizeof(page4_s) == 700);   // reduces to (1268 == 700)
```

Fix: always `./docker/rusefi.sh reset-generated` (it does the checkout **and**
deletes `firmware/`, `simulator/`, `unit_tests/` `.*-sentinel` files), then rebuild.

**3. `make clean` in `firmware/` also deletes `simulator/build`.**
`firmware/Makefile` calls `make -C ../simulator clean`. After a firmware clean
the simulator has to be rebuilt.

**4. Firmware is not bit-reproducible.** `firmware/console/eficonsole.cpp:61`
embeds `__DATE__ " - " __TIME__`. Same size, different hash - expected.

**5. Unit test trace warnings are benign.** The run prints ~26 lines of
`Error creating file [test_results/..._trace.json]`; all tests still pass.

**6. The offline image needs a throw-away git repo.** `.git` is excluded from the
build context (2 GB), but `java_console/ui/build.gradle:132` calls
`git rev-parse HEAD` for its provenance resource. `docker/Dockerfile.offline`
therefore runs `git init` + an empty commit inside the warm-up directory. Do not
"clean that up" - the build fails with exit code 128 without it.

## Reset procedures

| Symptom | Command |
|---|---|
| generated sources restored, sentinels dropped | `./docker/rusefi.sh reset-generated` |
| weird build errors survive a reset | `./docker/rusefi.sh clean-all` (asks; `-y` to skip) |
| only containers/volumes to drop | `./docker/rusefi.sh clean` |

`clean-all` removes `firmware/build`, `simulator/build`, `unit_tests/build`,
`console/`, every sentinel, the container and both volumes. The next build
re-downloads Gradle; measured **1 min 45 s** for f407-discovery from scratch.

## Not covered here

- **Flashing and debugging** stay on the Windows host (CubeIDE's
  `arm-none-eabi-gdb`, `ST-LINK_gdbserver`). The container has gdb/openocd/stlink
  binaries but no USB passthrough.
- **Java console GUI** needs an X server; building the jars is headless.

## Design reference

The full rationale (phases, decisions, measurements) is in a machine-local plan,
outside this repository:
`C:\Users\lokalDev\.opencode\plan\rusefi-docker-build-plan.md`.
This skill is the operational summary; the plan is background reading.
