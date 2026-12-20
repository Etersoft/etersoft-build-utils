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
