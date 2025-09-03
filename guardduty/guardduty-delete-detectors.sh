#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set input and output file names
input_file="guardduty_detectors.csv"

echo "Deleting GuardDuty detectors for each regions..."
# Skip header line
tail -n +2 "$input_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then
    # Execute the command and print output
    echo "Deleting detector $detector_id in $region region..."
    status=$(aws guardduty delete-detector --color off --output text --region "$region" --detector-id "$detector_id" --profile $profile --output text)
  fi
done

echo "Completed."
