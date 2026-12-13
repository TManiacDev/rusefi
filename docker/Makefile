# =============================================================================
# rusEFI dev container - optional make shim
#
# Only useful if you have "make" on the host; the actual work is done by
# docker/rusefi.sh, which needs nothing but bash + docker.
#
#   make -f docker/Makefile help
#   make -f docker/Makefile fw BOARD=uaefi
# =============================================================================
SHELL := /bin/bash

DOCKER_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SCRIPT     := $(DOCKER_DIR)/rusefi.sh

# pass BOARD/JOBS through to the script (empty = script default)
BOARD ?=
JOBS  ?=
export BOARD
export JOBS

.DEFAULT_GOAL := help
.PHONY: help build verify shell up exec down logs fw enums test sim java clean

# every target is forwarded verbatim to docker/rusefi.sh
%:
	@$(SCRIPT) $@

help:
	@$(SCRIPT) help
