#!/usr/bin/env bats
# Runs backup.sh end to end with a fake icloudpd, curl and stat (tests/stubs).

setup() {
    REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    WORK="$BATS_TEST_TMPDIR"
    export PING_DIR="$WORK/pings"
    mkdir -p "$PING_DIR" "$WORK/cookies" "$WORK/backup"
    touch "$WORK/cookies/userexamplecom.session"
    cp "$REPO/backup.sh" "$WORK/backup.sh"
    cat > "$WORK/backup.conf" <<CONF
ICLOUDPD_BIN="$REPO/tests/stubs/icloudpd"
BACKUP_DIR="$WORK/backup"
USERNAME="user@example.com"
UNTIL_FOUND="500"
COOKIE_DIRECTORY="$WORK/cookies"
LOG_FILE="$WORK/backup.log"
HC_PING_URL="https://hc.invalid/uuid"
HC_LOG_LINES="200"
CONF
    export PATH="$REPO/tests/stubs:$PATH"
}

# Run backup.sh with a recorded icloudpd log that exits with status 1.
run_failing_backup() {
    FAKE_ICLOUDPD_OUTPUT="$REPO/tests/fixtures/$1" FAKE_ICLOUDPD_RC=1 run "$WORK/backup.sh"
    [ "$status" -eq 0 ]
}

# Body of the /fail ping.
fail_ping() {
    grep -l '^https://hc.invalid/uuid/fail$' "$PING_DIR"/ping.* | xargs tail -n +2
}

@test "fail ping names the failed HTTP request after the error" {
    run_failing_backup login-refused-503.log
    fail_ping | grep -Fx 'Personal library error (exit 1): INFO Apple iCloud is temporary refusing to serve icloudpd [HTTP 503 on POST https://idmsa.apple.com/appleauth/auth/signin/init]'
}

@test "fail ping names no request when the last request succeeded" {
    run_failing_backup not-indexed-last-request-ok.log
    fail_ping | grep -Fx 'Personal library error (exit 1): INFO Apple iCloud Photo Library has not finished indexing yet'
}

@test "trust tokens are redacted in the log file" {
    run_failing_backup login-refused-503.log
    if grep -F 'FAKETRUSTTOKEN' "$WORK/backup.log"; then false; fi
    [ "$(grep -c '^        "REDACTED",\{0,1\}$' "$WORK/backup.log")" -eq 2 ]
}

@test "trust tokens are redacted in the fail ping" {
    run_failing_backup login-refused-503.log
    fail_ping | grep -F '"trustTokens": ['
    if fail_ping | grep -F 'FAKETRUSTTOKEN'; then false; fi
}

@test "a successful run still sends a success ping" {
    FAKE_ICLOUDPD_OUTPUT="$REPO/tests/fixtures/success.log" FAKE_ICLOUDPD_RC=0 run "$WORK/backup.sh"
    [ "$status" -eq 0 ]
    grep -l '^https://hc.invalid/uuid$' "$PING_DIR"/ping.* | xargs grep -F 'Personal library: OK (1 new)'
}
