#!/bin/bash
# Argument helpers shared by scripts/runtime/build*.sh. Source, do not execute.

leanclr_normalize_build_type() {
    case "$1" in
        debug|Debug) echo Debug ;;
        release|Release) echo Release ;;
        *) echo "ERROR: unknown configuration '$1'. Use debug or release." >&2; return 1 ;;
    esac
}
