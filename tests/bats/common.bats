#!/usr/bin/env bats

load test_helper

setup() {
    load_common
}

# --- usearg ---

@test "usearg: non-empty value" {
    result=$(usearg -f TEST)
    [ "$result" = "-f TEST" ]
}

@test "usearg: empty value gives nothing" {
    run usearg -f ""
    [ "$output" = "" ]
}

@test "usearg: equal args cancel out" {
    run usearg -f TEST TEST
    [ "$output" = "" ]
}

@test "usearg: value matches default" {
    run usearg -f "same" "same"
    [ "$output" = "" ]
}

@test "usearg: value differs from default" {
    result=$(usearg -f "hello" "world")
    [ "$result" = "-f hello" ]
}

# --- version_ge ---

@test "version_ge: equal versions" {
    run version_ge "c9" "c9"
    [ "$status" -eq 0 ]
}

@test "version_ge: first greater" {
    run version_ge "c9f2" "c9f1"
    [ "$status" -eq 0 ]
}

@test "version_ge: first less" {
    run version_ge "c9f1" "c9f2"
    [ "$status" -ne 0 ]
}

@test "version_ge: c10 > c9f2" {
    run version_ge "c10" "c9f2"
    [ "$status" -eq 0 ]
}

@test "version_ge: c9f2 < c10" {
    run version_ge "c9f2" "c10"
    [ "$status" -ne 0 ]
}

# --- stripcolors ---

@test "stripcolors: removes ANSI color codes" {
    result=$(echo -e "\033[1;31merror\033[0m" | stripcolors)
    [ "$result" = "error" ]
}

@test "stripcolors: plain text unchanged" {
    result=$(echo "hello" | stripcolors)
    [ "$result" = "hello" ]
}

# --- is_ssh_target ---

@test "is_ssh_target: host:path" {
    run is_ssh_target "server:/path"
    [ "$status" -eq 0 ]
}

@test "is_ssh_target: local path" {
    run is_ssh_target "/local/path"
    [ "$status" -ne 0 ]
}

# --- make_temp_file ---

@test "make_temp_file: creates readable file" {
    tmpfile=$(make_temp_file)
    [ -f "$tmpfile" ]
    [ -r "$tmpfile" ]
    rm -f "$tmpfile"
}

@test "get_make_jobs: use the lower CPU or memory limit, with at least one job" {
    echo '6.93 5.12 3.00 1/100 42' > "$BATS_TEST_TMPDIR/loadavg"
    echo 'MemTotal: 41943040 kB' > "$BATS_TEST_TMPDIR/meminfo"
    [ "$(get_make_jobs 30 "$BATS_TEST_TMPDIR")" = 1 ]
    echo 'MemAvailable: 16777216 kB' >> "$BATS_TEST_TMPDIR/meminfo"
    [ "$(get_make_jobs 30 "$BATS_TEST_TMPDIR")" = 10 ]
    [ "$(get_make_jobs 12 "$BATS_TEST_TMPDIR")" = 6 ]
    [ "$(get_make_jobs 4 "$BATS_TEST_TMPDIR")" = 1 ]
    echo 'MemAvailable: 1048576 kB' >> "$BATS_TEST_TMPDIR/meminfo"
    [ "$(get_make_jobs 30 "$BATS_TEST_TMPDIR")" = 1 ]
}

# --- build scope (jmake) ---

# Project whose recipe reports how it was run
make_probe_project() {
    cd "$BATS_TEST_TMPDIR" || return
    unset JMAKE_NO_SCOPE MAKEFLAGS MAKELEVEL
    export CCACHE_DISABLE=1 NPROCS=2
    cat > Makefile <<'MAKEFILE'
show:
	@echo run >> runs
	@cat /proc/self/cgroup
	@printf '%s\n' '$(value ARG)'
fail:
	@echo run >> runs
	@exit 3
nested:
	@cat /proc/self/cgroup
	@$(JMAKE) show
sleep:
	@echo $$$$ > pid; sleep 60; true
MAKEFILE
}

require_build_scope() {
    ( unset JMAKE_NO_SCOPE; detect_build_scope /dev/null ) || skip "no user systemd"
}

# Replace systemd-run with a failing one
break_systemd_run() {
    mkdir -p bin
    printf '#!/bin/sh\necho "Failed to connect to bus" >&2\nexit 1\n' > bin/systemd-run
    chmod +x bin/systemd-run
    PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "in_build_scope: detect only a jmake scope" {
    echo '0::/user.slice/user-1.slice/user@1.service/build.slice/jmake-12-34.scope' > "$BATS_TEST_TMPDIR/cgroup"
    run in_build_scope "$BATS_TEST_TMPDIR/cgroup"
    [ "$status" -eq 0 ]
    echo '0::/user.slice/user-1.slice/session-2.scope' > "$BATS_TEST_TMPDIR/cgroup"
    run in_build_scope "$BATS_TEST_TMPDIR/cgroup"
    [ "$status" -eq 1 ]
}

@test "jmake: run make in own scope and keep arguments" {
    require_build_scope
    make_probe_project
    run "$PROJECT_ROOT/bin/jmake" show 'ARG=$HOME $$ %h  x'
    [ "$status" -eq 0 ]
    [[ "$output" == */build.slice/jmake-*.scope* ]]
    [[ "$output" == *'$HOME $$ %h  x'* ]]
}

@test "jmake: nested jmake stays in the same scope" {
    require_build_scope
    make_probe_project
    run "$PROJECT_ROOT/bin/jmake" nested JMAKE="$PROJECT_ROOT/bin/jmake"
    [ "$status" -eq 0 ]
    [ "$(echo "$output" | grep -c '^0::.*/jmake-')" = 2 ]
    [ "$(echo "$output" | grep '^0::' | sort -u | wc -l)" = 1 ]
}

@test "jmake: JMAKE_NO_SCOPE disables the scope" {
    make_probe_project
    JMAKE_NO_SCOPE=1 run "$PROJECT_ROOT/bin/jmake" show
    [ "$status" -eq 0 ]
    [[ "$output" != */jmake-*.scope* ]]
}

@test "jmake: silent fallback without user systemd" {
    make_probe_project
    break_systemd_run
    run "$PROJECT_ROOT/bin/jmake" show
    [ "$status" -eq 0 ]
    [[ "$output" != */jmake-*.scope* ]]
    [[ "$output" != *"Failed to connect"* ]]
    [ "$(wc -l < runs)" = 1 ]
}

@test "jmake: build failure keeps the status and is not retried" {
    make_probe_project
    run "$PROJECT_ROOT/bin/jmake" fail
    [ "$status" -eq 2 ]
    [ "$(wc -l < runs)" = 1 ]
}

@test "jmake: killed jmake leaves no build processes" {
    require_build_scope
    make_probe_project
    local sig pid i
    for sig in TERM KILL ; do
        rm -f pid
        "$PROJECT_ROOT/bin/jmake" sleep >/dev/null 2>&1 3>&- &
        for i in $(seq 50) ; do [ -s pid ] && break ; sleep 0.1 ; done
        pid=$(cat pid)
        kill -0 "$pid"
        kill -$sig $!
        for i in $(seq 50) ; do kill -0 "$pid" 2>/dev/null || break ; sleep 0.1 ; done
        run kill -0 "$pid"
        [ "$status" -ne 0 ]
    done
}
