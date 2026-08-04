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

REPO_URL="https://github.com/qualcomm-linux/qcom-linux-testkit/archive/refs/heads/main.tar.gz"
RUNNER_DIR="/var/Runner"

# Associative array to store results  key=TestName  value=PASSED|FAILED|SKIPPED
declare -A TEST_RESULTS
# Ordered list to preserve insertion order
TEST_ORDER=()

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
#  Helper – run one test and capture its result
#  Usage: run_test <TestName> [extra args...]
# ─────────────────────────────────────────────
run_test() {
    local test_name="$1"
    shift
    local extra_args="$*"

    echo ""
    echo -e "${CYAN}${BOLD}▶  Running: ${test_name}${RESET} ${DIM}${extra_args}${RESET}"
    echo -e "${DIM}────────────────────────────────────────────────────────${RESET}"

    # Capture full output while still streaming it to the terminal
    local output
    output=$(cd "$RUNNER_DIR" && ./run-test.sh "$test_name" $extra_args 2>&1 | tee /dev/tty)

    # ── Parse the Test Summary block that run-test.sh prints ──────────────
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

    TEST_RESULTS["$test_name"]="$status"
    TEST_ORDER+=("$test_name")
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
#  STEP 2 – Download repo & set up Runner
# ═════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}[STEP 2] Downloading test repository...${RESET}"
wget -O main.tar.gz "$REPO_URL"
if [[ $? -ne 0 ]]; then
    echo -e "${RED}${BOLD}[ERROR] Failed to download repository. Aborting.${RESET}"
    exit 1
fi

echo -e "${BOLD}${CYAN}[STEP 3] Extracting archive...${RESET}"
tar -xzf main.tar.gz
if [[ $? -ne 0 ]]; then
    echo -e "${RED}${BOLD}[ERROR] Failed to extract archive. Aborting.${RESET}"
    exit 1
fi
rm -f main.tar.gz

echo -e "${BOLD}${CYAN}[STEP 3] Installing Runner to ${RUNNER_DIR}...${RESET}"
sudo cp -r qcom-linux-testkit-main/Runner/ /var
sudo chmod -R a+rwx "$RUNNER_DIR/"
echo -e "${GREEN}[OK] Runner ready at ${RUNNER_DIR}${RESET}"

# ═════════════════════════════════════════════
#  STEP 3 – Run all test cases
# ═════════════════════════════════════════════
echo ""
echo -e "${BOLD}${CYAN}[STEP 4] Starting test execution...${RESET}"

run_test "BT_ON_OFF"
run_test "BT_SCAN"
run_test "adsp_remoteproc"
run_test "cdsp_remoteproc"
run_test "gpdsp_remoteproc"
run_test "wpss_remoteproc"
run_test "remoteproc"
run_test "AudioRecord" "--config-name" "\"record_config1 record_config2 record_config3 record_config4 record_config5 record_config6 record_config7 record_config9 \""
run_test "AudioPlayback" "--enable-network-download"
run_test "hotplug"
run_test "Sensors"
run_test "WiFi_Dynamic_IP" "--ssid $SSID --password $PASSWORD"

# ═════════════════════════════════════════════
#  STEP 4 – Print summary table
# ═════════════════════════════════════════════
print_summary
