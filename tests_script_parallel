#!/bin/bash

# ─────────────────────────────────────────────
#  Qualcomm Linux Test Runner
# ─────────────────────────────────────────────

# ─────────────────────────────────────────────
#  Parse --ssid and --password from arguments
#  Usage: sudo bash tests_script.sh --ssid <SSID> --password <PASSWORD>
#  Falls back to defaults if not provided
# ─────────────────────────────────────────────
SSID=""
PASSWORD=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --ssid)
            SSID="$2"
            shift 2
            ;;
        --password)
            PASSWORD="$2"
            shift 2
            ;;
        *)
            echo "[WARN] Unknown argument: $1 (ignored)"
            shift
            ;;
    esac
done

# Validate that SSID and PASSWORD are not empty
if [[ -z "$SSID" || -z "$PASSWORD" ]]; then
    echo "[ERROR] --ssid and --password cannot be empty."
    echo "Usage: sudo bash tests_script.sh --ssid <SSID> --password <PASSWORD>"
    exit 1
fi

REPO_URL="https://github.com/qualcomm-linux/qcom-linux-testkit.git"
RUNNER_DIR="/var/Runner"

# Associative array to store results  key=TestName  value=PASSED|FAILED|SKIPPED
declare -A TEST_RESULTS
# Ordered list to preserve insertion order
TEST_ORDER=()

# Temp directory to store per-test output and result files from subshells
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

# ─────────────────────────────────────────────
#  Colours
# ─────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# ─────────────────────────────────────────────
#  Helper – run one test in a subshell (parallel)
#  Writes result and log to TMP_DIR
#  Usage: run_test_parallel <TestName> [extra args...]
# ─────────────────────────────────────────────
run_test_parallel() {
    local test_name="$1"
    shift
    local extra_args="$*"
    local log_file="$TMP_DIR/${test_name}.log"
    local result_file="$TMP_DIR/${test_name}.result"

    (
        # Write header into log
        echo ""
        echo -e "${CYAN}${BOLD}▶  Running: ${test_name}${RESET} ${DIM}${extra_args}${RESET}"
        echo -e "${DIM}────────────────────────────────────────────────────────${RESET}"

        # Run the test and capture output
        local output
        output=$(cd "$RUNNER_DIR" && ./run-test.sh "$test_name" $extra_args 2>&1)
        echo "$output"

        # ── Parse the Test Summary block ──────────────────────────────────
        local status="UNKNOWN"
        local in_summary=0
        local current_section=""

        while IFS= read -r line; do
            if echo "$line" | grep -q "Test Summary"; then
                in_summary=1
                continue
            fi

            if [[ $in_summary -eq 1 ]]; then
                if echo "$line" | grep -qE "^PASSED:"; then
                    current_section="PASSED"
                    continue
                elif echo "$line" | grep -qE "^FAILED:"; then
                    current_section="FAILED"
                    continue
                elif echo "$line" | grep -qE "^SKIPPED:"; then
                    current_section="SKIPPED"
                    continue
                fi

                local trimmed
                trimmed=$(echo "$line" | xargs)

                [[ -z "$trimmed" || "$trimmed" == "None" ]] && continue

                if [[ "$trimmed" == "$test_name" ]]; then
                    status="$current_section"
                fi
            fi
        done <<< "$output"

        # Fallback: if summary block was never found
        if [[ "$status" == "UNKNOWN" ]]; then
            if echo "$output" | grep -qi "error\|fail"; then
                status="FAILED"
            else
                status="SKIPPED"
            fi
        fi

        # Write result to file so parent shell can read it
        echo "$status" > "$result_file"

    ) > "$log_file" 2>&1 &
    # Store the background PID mapped to test name
    PIDS["$test_name"]=$!
}

# ─────────────────────────────────────────────
#  Wait for all parallel tests to finish,
#  then print their logs in order and collect results
# ─────────────────────────────────────────────
collect_results() {
    echo ""
    echo -e "${BOLD}${CYAN}[INFO] Waiting for all parallel tests to complete...${RESET}"

    for test_name in "${TEST_ORDER[@]}"; do
        local pid=${PIDS["$test_name"]}
        # Wait for this specific test's subshell to finish
        wait "$pid"
        echo -e "${DIM}────────────────────────────────────────────────────────${RESET}"
        echo -e "${CYAN}${BOLD}◀  Output: ${test_name}${RESET}"
        echo -e "${DIM}────────────────────────────────────────────────────────${RESET}"
        # Print the captured log for this test
        cat "$TMP_DIR/${test_name}.log"
        # Read the result
        local result_file="$TMP_DIR/${test_name}.result"
        if [[ -f "$result_file" ]]; then
            TEST_RESULTS["$test_name"]=$(cat "$result_file")
        else
            TEST_RESULTS["$test_name"]="UNKNOWN"
        fi
    done
}

# ─────────────────────────────────────────────
#  Print final summary table
# ─────────────────────────────────────────────
print_summary() {
    echo ""
    echo -e "${BOLD}${CYAN}"
    echo "╔══════════════════════════════════════════════════════════╗"
    echo "║               FINAL TEST RESULTS SUMMARY                ║"
    echo "╠══════════════════════════════════════════════════════════╣"
    printf "║  %-30s  %-20s  ║\n" "TEST CASE" "RESULT"
    echo "╠══════════════════════════════════════════════════════════╣"
    echo -e "${RESET}"

    local passed=0 failed=0 skipped=0 unknown=0

    for test_name in "${TEST_ORDER[@]}"; do
        local result="${TEST_RESULTS[$test_name]}"
        local colour=""
        local icon=""

        case "$result" in
            PASSED)  colour=$GREEN;  icon="✔  PASSED ";  ((passed++))  ;;
            FAILED)  colour=$RED;    icon="✘  FAILED ";  ((failed++))  ;;
            SKIPPED) colour=$YELLOW; icon="⊘  SKIPPED"; ((skipped++)) ;;
            *)       colour=$DIM;    icon="?  UNKNOWN"; ((unknown++)) ;;
        esac

        printf "${BOLD}║  ${RESET}%-30s  ${colour}${BOLD}%-20s${RESET}${BOLD}  ║${RESET}\n" \
               "$test_name" "$icon"
    done

    echo -e "${BOLD}${CYAN}"
    echo "╠══════════════════════════════════════════════════════════╣"
    printf "║  %-54s  ║\n" ""
    printf "║  ${GREEN}${BOLD}✔  Passed  : %-3s${CYAN}%-37s║${RESET}\n" "$passed" ""
    printf "║  ${RED}${BOLD}✘  Failed  : %-3s${CYAN}%-37s║${RESET}\n"  "$failed" ""
    printf "║  ${YELLOW}${BOLD}⊘  Skipped : %-3s${CYAN}%-37s║${RESET}\n" "$skipped" ""
    printf "${CYAN}${BOLD}║  %-54s  ║\n" ""
    echo "╚══════════════════════════════════════════════════════════╝"
    echo -e "${RESET}"
}

# ═════════════════════════════════════════════
#  STEP 1 – Connect to Wi-Fi (skip if already connected)
# ═════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}[STEP 1] Checking Wi-Fi connection...${RESET}"

CURRENT_SSID=$(nmcli -t -f active,ssid dev wifi | grep '^yes' | cut -d: -f2)

if [[ "$CURRENT_SSID" == "$SSID" ]]; then
    echo -e "${GREEN}[OK] Already connected to '${SSID}'. Skipping Wi-Fi connect.${RESET}"
else
    if [[ -n "$CURRENT_SSID" ]]; then
        echo -e "${YELLOW}[INFO] Currently connected to '${CURRENT_SSID}'. Switching to '${SSID}'...${RESET}"
    else
        echo -e "${YELLOW}[INFO] No active Wi-Fi connection. Connecting to '${SSID}'...${RESET}"
    fi
    sudo nmcli dev wifi connect "$SSID" password "$PASSWORD"
    if [[ $? -ne 0 ]]; then
        echo -e "${RED}${BOLD}[ERROR] Failed to connect to Wi-Fi '${SSID}'. Aborting.${RESET}"
        exit 1
    fi
    echo -e "${GREEN}[OK] Successfully connected to '${SSID}'.${RESET}"
fi

# ═════════════════════════════════════════════
#  STEP 2 – Clone repo & set up Runner
# ═════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}[STEP 2] Cloning test repository...${RESET}"
git clone "$REPO_URL"
if [[ $? -ne 0 ]]; then
    echo -e "${YELLOW}[WARN] Clone failed or repo already exists. Continuing...${RESET}"
fi

echo -e "${BOLD}${CYAN}[STEP 3] Installing Runner to ${RUNNER_DIR}...${RESET}"
sudo cp -r qcom-linux-testkit/Runner/ /var
sudo chmod -R a+rwx "$RUNNER_DIR/"
echo -e "${GREEN}[OK] Runner ready at ${RUNNER_DIR}${RESET}"

# ═════════════════════════════════════════════
#  STEP 3 – Run all test cases in parallel
# ═════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}[STEP 4] Launching all tests in parallel...${RESET}"

# Associative array to track background PIDs per test
declare -A PIDS

# Register test order first (so collect_results prints in order)
TEST_ORDER=("BT_ON_OFF" "BT_SCAN" "WiFi_OnOff" "AudioRecord" "AudioPlayback" "WiFi_Dynamic_IP")

# Launch all tests in parallel subshells
run_test_parallel "BT_ON_OFF"
run_test_parallel "BT_SCAN"
run_test_parallel "WiFi_OnOff"
run_test_parallel "AudioRecord"
run_test_parallel "AudioPlayback" "--enable-network-download"
run_test_parallel "WiFi_Dynamic_IP" "--ssid $SSID --password $PASSWORD"

echo -e "${DIM}[INFO] All ${#TEST_ORDER[@]} tests launched. Waiting for results...${RESET}"

# ═════════════════════════════════════════════
#  STEP 4 – Collect outputs and results in order
# ═════════════════════════════════════════════
collect_results

# ═════════════════════════════════════════════
#  STEP 5 – Print summary table
# ═════════════════════════════════════════════
print_summary
