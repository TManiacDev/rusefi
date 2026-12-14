#!/usr/bin/env bash
# =============================================================================
# rusEFI dev container - host side helper
#
# Needs nothing but bash, git and docker. There is deliberately no make, gcc or
# JDK on the host: everything builds inside rusefi-dev:local.
#
#   ./docker/rusefi.sh help
#   ./docker/rusefi.sh build
#   ./docker/rusefi.sh verify
#   ./docker/rusefi.sh shell
#   ./docker/rusefi.sh fw            # BOARD=f407-discovery
#   ./docker/rusefi.sh fw BOARD=nucleo_f429
#   ./docker/rusefi.sh fw BOARD=hellen/uaefi
#   ./docker/rusefi.sh reset-generated
#   ./docker/rusefi.sh clean-all
#
# docker/Makefile is only a thin shim around this script, for people who prefer
# "make -f docker/Makefile <target>".
# =============================================================================
set -euo pipefail

# "command KEY=VALUE" overrides are accepted like make does, e.g.
#   ./docker/rusefi.sh fw BOARD=nucleo_f429
#   ./docker/rusefi.sh fw BOARD=hellen/uaefi JOBS=8
# "BOARD=... ./docker/rusefi.sh fw" (environment prefix) works as well.
_args=()
for _arg in "$@"; do
    if [[ "${_arg}" =~ ^[A-Za-z_][A-Za-z0-9_]*=.* ]]; then
        export "${_arg}"
    else
        _args+=("${_arg}")
    fi
done
if [ "${#_args[@]}" -gt 0 ]; then
    set -- "${_args[@]}"
else
    set --
fi

DOCKER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${DOCKER_DIR}/.." && pwd)"
COMPOSE=(docker compose -f "${DOCKER_DIR}/docker-compose.yml")
SERVICE=rusefi

JOBS="${JOBS:-$(nproc)}"
BOARD="${BOARD:-f407-discovery}"

# Hand the host identity to the image build so codegen output stays owned by
# the developer instead of root.
export RUSEFI_UID="${RUSEFI_UID:-$(id -u)}"
export RUSEFI_GID="${RUSEFI_GID:-$(id -g)}"

# non-interactive one-liner in a throw-away container
run() {
    "${COMPOSE[@]}" run --rm -T "${SERVICE}" bash -lc "$*"
}

# Sources the build rewrites. Restoring them is only half of the job: make
# regenerates an output only when its sentinel is older, so the sentinels have
# to disappear too (see firmware/rusefi_config.mk and the pitfall in
# .opencode/skills/rusefi-docker-build/SKILL.md).
GENERATED_PATHS=(
    firmware/controllers/generated
    firmware/controllers/lua/generated
    firmware/console/binary/generated
    firmware/tunerstudio/generated
    firmware/live_data_generated
    firmware/hw_layer/mass_storage/ramdisk_image.h
    firmware/hw_layer/mass_storage/ramdisk_image_compressed.h
    java_console/models/src/main/java/com/rusefi/config/generated
    java_tools/trigger-image/src/main/java/com/rusefi/config/generated
)

drop_sentinels() {
    find firmware simulator unit_tests -maxdepth 1 -name '.*-sentinel' -delete 2>/dev/null || true
}

reset_generated() {
    cd "${REPO_ROOT}"
    local p
    for p in "${GENERATED_PATHS[@]}"; do
        [ -e "${p}" ] && git checkout -- "${p}"
    done
    drop_sentinels
    echo "reset-generated: generated sources restored, sentinels removed"
    echo "remaining changes:"
    git status --short | head -20
}

clean_all() {
    local assume_yes=0 arg
    for arg in "$@"; do
        case "${arg}" in
            -y|--yes) assume_yes=1 ;;
        esac
    done

    if [ "${assume_yes}" -ne 1 ]; then
        echo "clean-all removes:"
        echo "  firmware/build, simulator/build, unit_tests/build, console/"
        echo "  every .*-sentinel file"
        echo "  container, network and the volumes (Gradle cache, ccache)"
        echo
        echo "The next build has to download Gradle again (~8 min)."
        local answer
        read -r -p "continue? [y/N] " answer
        case "${answer}" in
            y|Y|yes|YES) ;;
            *) echo "aborted"; return 1 ;;
        esac
    fi

    cd "${REPO_ROOT}"
    drop_sentinels
    rm -rf firmware/build simulator/build unit_tests/build console
    "${COMPOSE[@]}" down --remove-orphans --volumes
    echo "clean-all: done (the next build downloads Gradle again)"
}

usage() {
    cat <<'EOF'
rusEFI dev container (rusefi-dev:local)

  build            build/update the image (network needed the first time)
  verify           check toolchain and user inside the container
  shell            interactive shell in a fresh container
  up / down        start / stop a long running container
  exec             shell in the running container
  logs             last 100 log lines

  fw               build firmware; BOARD defaults to f407-discovery
                   ./docker/rusefi.sh fw BOARD=nucleo_f429
                   ./docker/rusefi.sh fw BOARD=hellen/uaefi JOBS=8
  enums            codegen: enums and docs
  test             build and run the unit tests
  sim              build the Linux simulator
  java             build Java UI and TunerStudio plugin

  reset-generated  restore generated sources and drop the sentinels
                   use this after "git checkout" of generated files
  build-offline    build rusefi-offline:local (Gradle cache baked in)
  verify-offline   build fw with --network none to prove it is offline-capable
  clean              remove container and caches (Gradle/ccache)
  clean-all          remove build dirs, sentinels, container and caches (-y)

Environment: BOARD, JOBS (default: nproc), RUSEFI_UID/RUSEFI_GID
EOF
}

cmd="${1:-help}"
shift || true

case "${cmd}" in
    help|-h|--help)  usage ;;
    build)           "${COMPOSE[@]}" build "$@" ;;
    verify)
        run 'echo "--- toolchain ---"
arm-none-eabi-gcc -v 2>&1 | tail -1
javac -version
java -version 2>&1 | head -1
echo "--- image tools ---"
7z i | head -2
mcopy --version
xxd -h 2>&1 | head -1
echo "--- container ---"
id
pwd
nproc' ;;
    shell)           "${COMPOSE[@]}" run --rm "${SERVICE}" bash ;;
    up)              "${COMPOSE[@]}" up -d "$@" ;;
    exec)            "${COMPOSE[@]}" exec "${SERVICE}" bash ;;
    down)            "${COMPOSE[@]}" down --remove-orphans "$@" ;;
    logs)            "${COMPOSE[@]}" logs --tail=100 "${SERVICE}" "$@" ;;
    fw)              run "cd firmware && bash bin/compile.sh config/boards/${BOARD}/meta-info.env" ;;
    enums)           run "cd firmware && make -j${JOBS} docs-enums" ;;
    test)            run "cd unit_tests && ./test.sh" ;;
    sim)             run "cd simulator && make -j${JOBS}" ;;
    java)            run "./gradlew --no-daemon :ui:shadowJar :ts_plugin_launcher:shadowJar" ;;
    reset-generated) reset_generated ;;
    build-offline)
        docker build -f "${DOCKER_DIR}/Dockerfile.offline" -t rusefi-offline:local "${REPO_ROOT}" ;;
    verify-offline)
        # no network, no compose volumes: proves the baked-in Gradle cache is enough
        docker run --rm --network none -v "${REPO_ROOT}":/work -w /work rusefi-offline:local \
            bash -lc "cd firmware && make clean >/dev/null && bash bin/compile.sh config/boards/${BOARD}/meta-info.env" ;;
    clean)           "${COMPOSE[@]}" down --remove-orphans --volumes "$@" ;;
    clean-all)       clean_all "$@" ;;
    *)
        echo "unknown command: ${cmd}" >&2
        echo >&2
        usage >&2
        exit 2
        ;;
esac
