#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set input and output file names
input_file="guardduty_filtered_accounts.csv"

# Skip header line
tail -n +2 "$input_file" | while IFS=, read -r region detector_id account_id; do

  # Execute the command and capture output
  aws guardduty disassociate-members --region $region --detector-id $detector_id --account-ids $account_id --profile $profile --output text #2>/dev/null

  # Check for errors
  if [[ $? -ne 0 ]]; then
    echo "Error disassociating members for detector $detector_id in $region region."
    continue
  fi

  # Print output
  echo "Disassociated accounts $account_id in $region region."

done

echo "Finished disassociating GuardDuty member accounts."
