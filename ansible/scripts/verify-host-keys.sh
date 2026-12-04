#!/usr/bin/env bash

set -euo pipefail

AWS_PROFILE="sre"
AWS_REGION="eu-west-1"
KNOWN_HOSTS="$HOME/.ssh/known_hosts"

# Prepare SSH directory
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
touch "$KNOWN_HOSTS"
chmod 600 "$KNOWN_HOSTS"

# Discover project EC2 instances
INSTANCES=$(aws ec2 describe-instances \
  --profile "$AWS_PROFILE" \
  --region "$AWS_REGION" \
  --filters \
    "Name=instance-state-name,Values=running" \
    "Name=tag:Project,Values=kubernetes-sre-platform" \
  --query 'Reservations[].Instances[].[InstanceId,PublicIpAddress]' \
  --output text \
  --no-cli-pager)

if [[ -z "$INSTANCES" ]]; then
    echo "ERROR: No running project instances found" >&2
    exit 1
fi

# Process each instance
while read -r INSTANCE_ID PUBLIC_IP; do

    echo "Processing instance: $INSTANCE_ID"
    echo "Public IP: $PUBLIC_IP"

    if [[ -z "$PUBLIC_IP" || "$PUBLIC_IP" == "None" ]]; then
        echo "ERROR: No public IP available" >&2
        exit 1
    fi

    # Retrieve trusted AWS console output
    CONSOLE_OUTPUT=$(aws ec2 get-console-output \
      --instance-id "$INSTANCE_ID" \
      --profile "$AWS_PROFILE" \
      --region "$AWS_REGION" \
      --query 'Output' \
      --output text \
      --no-cli-pager)

    # Extract trusted ED25519 fingerprint
    TRUSTED_FINGERPRINT=$(echo "$CONSOLE_OUTPUT" |
      sed -n '/BEGIN SSH HOST KEY FINGERPRINTS/,/END SSH HOST KEY FINGERPRINTS/p' |
      awk '/\(ED25519\)/ {
        for (i=1; i<=NF; i++)
          if ($i ~ /^SHA256:/) print $i
      }')

    if [[ ! "$TRUSTED_FINGERPRINT" =~ ^SHA256:[A-Za-z0-9+/]{43}$ ]]; then
        echo "ERROR: Missing or ambiguous trusted fingerprint" >&2
        exit 1
    fi

    # Retrieve and fingerprint the live host key
    LIVE_KEY=$(ssh-keyscan -T 5 -t ed25519 "$PUBLIC_IP" 2>/dev/null)

    LIVE_FINGERPRINT=$(printf '%s\n' "$LIVE_KEY" |
      ssh-keygen -E sha256 -lf - |
      awk '{print $2}')

    echo "Trusted fingerprint: $TRUSTED_FINGERPRINT"
    echo "Live fingerprint: $LIVE_FINGERPRINT"

    # Abort if verification fails
    if [[ "$TRUSTED_FINGERPRINT" != "$LIVE_FINGERPRINT" ]]; then
        echo "ERROR: Fingerprint mismatch. Aborting." >&2
        exit 1
    fi

    echo "SUCCESS: Host key verified"

    # Check for an existing host key
    if EXISTING_KEY=$(ssh-keygen -F "$PUBLIC_IP" -f "$KNOWN_HOSTS"); then

	EXISTING_FINGERPRINT=$(printf '%s\n' "$EXISTING_KEY" |
  	  ssh-keygen -E sha256 -lf - |
  	  awk '/\(ED25519\)$/ {print $2}')

        if [[ "$EXISTING_FINGERPRINT" == "$TRUSTED_FINGERPRINT" ]]; then
            echo "Host key already registered"
        else
            echo "ERROR: Existing host key conflict. Manual review required." >&2
            exit 1
        fi

    else
        printf '%s\n' "$LIVE_KEY" >> "$KNOWN_HOSTS"
        echo "Verified host key registered successfully"
    fi

    echo "-----------------------------"

done <<< "$INSTANCES"

echo "All project host keys successfully verified and registered."
