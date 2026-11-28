#!/usr/bin/env bash
# Runs every self-checking simulation test and exits non-zero if any fails.
# The harness counts one deliberate "initial test" failure, so the exit code of
# the simulator is not enough: a test passes only if it prints "All tests passed".
set -u
cd "$(dirname "$0")"

LOG_DIR=$(mktemp -d)
# Private build dirs so stale dependency files in build/ cannot affect the result
BUILD=build_test
M_BUILD=build_mext
pass=0
fail=0

cleanup() {
    rm -rf "$BUILD" "$M_BUILD"
    [ "$fail" -eq 0 ] && rm -rf "$LOG_DIR"
}
trap cleanup EXIT
rm -rf "$BUILD" "$M_BUILD"

check() {
    local name=$1 log=$2 rc=$3

    if [ "$rc" -eq 0 ] && grep -qi "all tests passed" "$log" \
        && ! grep -qE "Some test|Inital test|Simulation timeout|%Error" "$log"; then
        printf '  PASS  %s\n' "$name"
        pass=$((pass + 1))
    else
        printf '  FAIL  %s (rc=%s, log: %s)\n' "$name" "$rc" "$log"
        tail -n 12 "$log" | sed 's/^/        /'
        fail=$((fail + 1))
    fi
}

run() {
    local name=$1; shift
    local log="$LOG_DIR/$(echo "$name" | tr '/' '_').log"

    timeout 300 make "$@" > "$log" 2>&1
    check "$name" "$log" $?
}

# A peripheral demo runs on the whole SoC against sim/periph_models.sv, which
# prints the verdict once the firmware has sent "DEMO DONE" over UART0.
run_demo() {
    local name=$1
    local log="$LOG_DIR/$(echo "$name" | tr '/' '_').log"
    local rc

    timeout 900 make BUILD_DIR="$BUILD" "$name" > "$log" 2>&1
    rc=$?

    if [ "$rc" -eq 0 ] && grep -q "PERIPHERAL DEMO PASSED" "$log" \
        && ! grep -qE "PERIPHERAL DEMO FAILED|Simulation timeout|%Error" "$log"; then
        printf '  PASS  %s\n' "$name"
        pass=$((pass + 1))
    else
        printf '  FAIL  %s (rc=%s, log: %s)\n' "$name" "$rc" "$log"
        grep -E "FAIL|timeout|%Error" "$log" | tail -n 12 | sed 's/^/        /'
        fail=$((fail + 1))
    fi
}

echo "Assembly tests (RV32I)"
for src in test/asm/*.s; do
    t=${src%.s}
    case $(basename "$t") in
        mext*) continue ;;
    esac
    run "$t" BUILD_DIR="$BUILD" "$t"
done

echo "Assembly tests (RV32IM, M_EXT=1)"
for src in test/asm/mext*.s; do
    t=${src%.s}
    run "$t (M_EXT=1)" M_EXT=1 BUILD_DIR="$M_BUILD" "$t"
done

echo "SystemVerilog testbenches"
for src in test/sv/*.sv; do
    t=${src%.sv}
    run "$t" BUILD_DIR="$BUILD" "$t"
done

echo "Peripheral demos on the SoC (firmware + pin models)"
for demo in gpio_demo uart1_demo i2c_demo i2s_demo spi_demo irq_demo; do
    run_demo "test/c/$demo"
done

echo "Peripheral unit testbenches (external/periph-wb)"
if [ -f external/periph-wb/Makefile ]; then
    log="$LOG_DIR/periph-wb.log"
    if make -C external/periph-wb test > "$log" 2>&1; then
        n=$(grep -c "^  PASS" "$log")
        printf '  PASS  external/periph-wb (%s peripherals)\n' "$n"
        pass=$((pass + 1))
    else
        printf '  FAIL  external/periph-wb (log: %s)\n' "$log"
        grep "FAIL" "$log" | sed 's/^/        /'
        fail=$((fail + 1))
    fi
else
    echo "  FAIL  external/periph-wb is missing, run: git submodule update --init"
    fail=$((fail + 1))
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
