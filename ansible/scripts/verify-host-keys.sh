#!/usr/bin/env bash

set -euo pipefail
umask 077

AWS_PROFILE="${AWS_PROFILE:-sre}"
AWS_REGION="${AWS_REGION:-eu-west-1}"
PROJECT="${PROJECT:-kubernetes-sre-platform}"

SSH_USER="ubuntu"
SSH_KEY="${SSH_KEY:-$HOME/.ssh/project.pem}"
KNOWN_HOSTS="$HOME/.ssh/known_hosts"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INVENTORY="$SCRIPT_DIR/../inventory.ini"

fail() {
    echo "ERROR: $*" >&2
    exit 1
}

# Prepare SSH directory
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
touch "$KNOWN_HOSTS"
chmod 600 "$KNOWN_HOSTS"

# Discover running Kubernetes instances
INSTANCES=$(aws ec2 describe-instances \
    --profile "$AWS_PROFILE" \
    --region "$AWS_REGION" \
    --filters \
        "Name=instance-state-name,Values=running" \
        "Name=tag:Project,Values=$PROJECT" \
        "Name=tag:Role,Values=control-plane,worker" \
    --query 'Reservations[].Instances[].{
        id:InstanceId,
        ip:PrivateIpAddress,
        name:Tags[?Key==`Name`]|[0].Value,
        role:Tags[?Key==`Role`]|[0].Value,
        source_dest_check:SourceDestCheck
    }' \
    --output json \
    --no-cli-pager)

# Validate discovered infrastructure
if ! jq -e '
    length > 0
    and ([.[] | select(.role == "control-plane")] | length == 1)
    and ([.[] | select(.role == "worker")] | length >= 1)
    and ((map(.name) | unique | length) == length)
    and ((map(.ip) | unique | length) == length)
    and all(.[];
        (.name | type == "string")
        and (.name | test("^[a-z][a-z0-9-]{0,62}$"))
        and (.ip | type == "string")
        and (.source_dest_check == false)
    )
' <<< "$INSTANCES" > /dev/null; then
    fail "Invalid node tags, duplicate names/IPs or source/destination check enabled"
fi

echo "Discovered Kubernetes nodes:"
jq -r '.[] | "\(.name) \(.ip) \(.role)"' <<< "$INSTANCES"

# Verify SSH host keys
while IFS=$'\t' read -r INSTANCE_ID NAME PRIVATE_IP ROLE; do

    echo "-----------------------------"
    echo "Node: $NAME"
    echo "Instance: $INSTANCE_ID"
    echo "Private IP: $PRIVATE_IP"
    echo "Role: $ROLE"

    # Retrieve trusted AWS console output
    CONSOLE_OUTPUT=$(aws ec2 get-console-output \
        --instance-id "$INSTANCE_ID" \
        --profile "$AWS_PROFILE" \
        --region "$AWS_REGION" \
        --query 'Output' \
        --output text \
        --no-cli-pager)

    # Extract trusted ED25519 fingerprint
    TRUSTED_FINGERPRINT=$(printf '%s\n' "$CONSOLE_OUTPUT" |
        sed -n '/BEGIN SSH HOST KEY FINGERPRINTS/,/END SSH HOST KEY FINGERPRINTS/p' |
        awk '/\(ED25519\)/ {
            for (i=1; i<=NF; i++)
                if ($i ~ /^SHA256:/) print $i
        }' | sort -u)

    if [[ ! "$TRUSTED_FINGERPRINT" =~ ^SHA256:[A-Za-z0-9+/]{43}$ ]]; then
        fail "Missing or ambiguous trusted fingerprint for $NAME"
    fi

    # Retrieve live SSH host key
    LIVE_KEY=$(ssh-keyscan -T 5 -t ed25519 "$PRIVATE_IP" 2>/dev/null) ||
        fail "Cannot retrieve SSH host key for $NAME"

    LIVE_FINGERPRINT=$(printf '%s\n' "$LIVE_KEY" |
        ssh-keygen -E sha256 -lf - |
        awk '{print $2}')

    echo "Trusted fingerprint: $TRUSTED_FINGERPRINT"
    echo "Live fingerprint: $LIVE_FINGERPRINT"

    [[ "$TRUSTED_FINGERPRINT" == "$LIVE_FINGERPRINT" ]] ||
        fail "Fingerprint mismatch for $NAME"

    # Check existing known_hosts entries
    if EXISTING_KEY=$(ssh-keygen -F "$PRIVATE_IP" -f "$KNOWN_HOSTS"); then

        EXISTING_FINGERPRINT=$(printf '%s\n' "$EXISTING_KEY" |
            ssh-keygen -E sha256 -lf - |
            awk '/\(ED25519\)$/ {print $2}' |
            sort -u)

        [[ "$EXISTING_FINGERPRINT" == "$TRUSTED_FINGERPRINT" ]] ||
            fail "Existing host key conflict for $NAME"

        echo "Host key already registered"

    else
        printf '%s\n' "$LIVE_KEY" >> "$KNOWN_HOSTS"
        echo "Verified host key registered"
    fi

    echo "SUCCESS: $NAME verified"

done < <(
    jq -r 'sort_by(.name)[] |
        [.id, .name, .ip, .role] | @tsv' <<< "$INSTANCES"
)

# Generate inventory only after successful verification
TEMP_INVENTORY=$(mktemp "${INVENTORY}.XXXXXX")
trap 'rm -f "$TEMP_INVENTORY"' EXIT

{
    echo "[control_plane]"

    jq -r '.[] | select(.role == "control-plane") |
        "\(.name) ansible_host=\(.ip)"' <<< "$INSTANCES"

    echo
    echo "[workers]"

    jq -r 'sort_by(.name)[] | select(.role == "worker") |
        "\(.name) ansible_host=\(.ip)"' <<< "$INSTANCES"

    echo
    echo "[all:vars]"
    echo "ansible_user=$SSH_USER"
    echo "ansible_ssh_private_key_file=$SSH_KEY"
    echo "ansible_python_interpreter=/usr/bin/python3"
    echo "ansible_ssh_common_args='-o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519'"

} > "$TEMP_INVENTORY"

chmod 600 "$TEMP_INVENTORY"
mv "$TEMP_INVENTORY" "$INVENTORY"

echo "-----------------------------"
echo "SUCCESS: All Kubernetes host keys verified"
echo "Inventory generated: $INVENTORY"
