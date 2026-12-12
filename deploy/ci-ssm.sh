#!/usr/bin/env bash
set -euo pipefail

[[ "${INSTANCE_ID:-}" =~ ^i-[0-9a-f]+$ ]]
[[ "${SSM_DOCUMENT:-}" =~ ^EqourseHrms(Deploy|Rollback)$ ]]
[[ "${TARGET_SHA:-}" =~ ^[0-9a-f]{40}$ ]]

command_id=$(aws ssm send-command --instance-ids "$INSTANCE_ID" \
    --document-name "$SSM_DOCUMENT" --parameters "Commit=$TARGET_SHA" \
    --timeout-seconds 60 --query Command.CommandId --output text)
echo "SSM command: $command_id"

deadline=$((SECONDS + 2160))
while (( SECONDS < deadline )); do
    if status=$(aws ssm get-command-invocation --command-id "$command_id" \
        --instance-id "$INSTANCE_ID" --query Status --output text 2>&1); then
        case "$status" in
            Success) exit 0 ;;
            Pending|InProgress|Delayed) ;;
            *) printf 'SSM ended with %s. Inspect the command in AWS.\n' "$status" >&2; exit 1 ;;
        esac
    elif [[ "$status" != *InvocationDoesNotExist* ]]; then
        printf '%s\n' "$status" >&2
        exit 1
    fi
    sleep 10
done

echo "Timed out waiting for SSM. Check its final status before retrying." >&2
exit 1
