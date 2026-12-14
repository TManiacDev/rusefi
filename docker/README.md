# rusEFI build container

Everything needed to build rusEFI firmware, unit tests, the Linux simulator and
the Java tools lives in `docker/Dockerfile`. The host only needs **WSL 2**,
**Docker** and **git** - no ARM compiler, no JDK, no 32 bit toolchain.

The image is pinned to the same versions CI uses:

| Tool | Version | Source of truth |
|---|---|---|
| ARM GNU toolchain | 14.2.rel1 | `.github/workflows/build-firmware.yaml` |
| JDK | 17 (plus 11 as Gradle toolchain) | `.github/actions/setup-java` |
| Base image | Ubuntu 24.04 | - |

## Requirements

- The checkout must live on the Linux filesystem (`~/src/rusefi`), **not** on
  `/mnt/c` or `/mnt/k`. A bind mount from NTFS/9p makes every build several
  times slower (`firmware/readme.md`).
- Submodules initialised: `git submodule update --init`.

## Quick start

```bash
cd ~/src/rusefi

./docker/rusefi.sh build     # ~6 min first time, needs network
./docker/rusefi.sh verify    # toolchain self test
./docker/rusefi.sh shell     # interactive shell in the container
```

The helper is plain bash and needs nothing but `git` and `docker`. If you
prefer make, `make -f docker/Makefile <target>` forwards to the same script.

Directly with compose:

```bash
docker compose -f docker/docker-compose.yml build
docker compose -f docker/docker-compose.yml run --rm rusefi bash
```

## Targets

| Target | What it does |
|---|---|
| `build` | build/update `rusefi-dev:local` |
| `verify` | print compiler, JDK, image tools, uid inside the container |
| `shell` / `up` / `exec` / `down` | interactive shell, long running container |
| `fw` | firmware for `BOARD` (default `f407-discovery`) |
| `enums` | codegen: `make docs-enums` in `firmware/` |
| `test` | build and run `unit_tests` |
| `sim` | build the Linux simulator |
| `java` | `:ui:shadowJar` and `:ts_plugin_launcher:shadowJar` |
| `reset-generated` | restore generated sources **and** drop the sentinels |
| `clean` | remove container **and** the caches |
| `clean-all` | additionally remove `firmware/build`, `simulator/build`, `unit_tests/build`, `console/` |

```bash
./docker/rusefi.sh fw BOARD=hellen/uaefi JOBS=8
```

## How it works

- **User mapping.** The image is built with `USER_UID`/`USER_GID` of the host
  user (exported by the Makefile). Codegen writes into the source tree
  (`firmware/controllers/generated/`, `firmware/tunerstudio/generated/`); with
  the mapping those files stay yours instead of root's.
- **Caches.** `/opt/gradle-home` (Gradle + codegen jars) and `/home/dev/.ccache`
  are named volumes, so they survive container rebuilds and are not part of the
  repository.
- **Ports.** `29001` and `29002` are published to localhost only - those are the
  simulator's TunerStudio ports (`simulator/readme.md`).

## Offline image ("air-gapped")

`rusefi-offline:local` is `rusefi-dev:local` plus the Gradle dependency cache, so
firmware, unit tests, simulator and the Java console build with **no network**:

```bash
./docker/rusefi.sh build-offline     # ~2 min, downloads once
./docker/rusefi.sh verify-offline    # firmware build with --network none
```

The image is 6.2 GB (5.4 GB toolchain + 0.8 GB Gradle cache) and carries the
cache only - the sources are borrowed during the build and deleted again. The
`.dockerignore` at the repo root keeps the build context at ~1 GB instead of
6 GB.

Measured with `--network none`: firmware 57 s (654 KB), Java console 23 s,
simulator ~40 s.

## VS Code

Two windows on the same checkout:

1. **Container** - "Dev Containers: Reopen in Container", pick `rusEFI (docker)`.
   Config: `.devcontainer/rusefi-docker/devcontainer.json` (attaches to this
   compose file, so no second image build). Tasks: `Build Firmware
   (f407-discovery)`, `Build Unit Tests`, `Build Simulator`.
2. **Windows** - open the folder through `\\wsl.localhost\...` and use `F5` with
   `Debug F40x (Windows host, ST-LINK)`; it uses CubeIDE's GDB and ST-LINK
   gdbserver, no CubeIDE project import. Never build in this window - the
   upstream tasks fall back to `wsl bash -lc 'make ...'` without a toolchain.

Note: `compile_commands.json` cannot be generated here - `bear -- make` hangs
because every make run forks Gradle. The cpptools heuristics are used instead.

## Not covered here

- **Flashing / debugging** the ECU happens on the host. Windows keeps the
  ST-Link driver and CubeIDE's `arm-none-eabi-gdb`; the container path would
  need USB passthrough (`usbipd-win`), see plan section 5.9.
- **Java console GUI** needs an X server on the host. Building the jars works
  headless; running the UI from inside the container does not without extra
  setup.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| generated files owned by root | image built without the UID args; rebuild via `make -f docker/Makefile build` |
| `docker: command not found` in WSL | WSL integration for `Ubuntu-24.04` is off in Docker Desktop settings |
| build is very slow | checkout is on `/mnt/...` instead of the Linux filesystem |
| `permission denied` on `~/.docker` | wrong Docker context, use `desktop-linux` |
| `static assertion failed` in `page_4_generated.h` | generated files were restored with `git checkout`; run `./docker/rusefi.sh reset-generated` and rebuild |
| generated files always show up as modified | expected, the build rewrites them; upstream: "whatever board regenerated it last" |
