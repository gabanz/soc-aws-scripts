#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set input and output file names
input_file="securityhub_filtered_accounts.csv"

# Skip header line
tail -n +2 "$input_file" | while IFS=, read -r region account_id; do

  # Execute the command and capture output
  aws securityhub delete-members --region $region --account-ids $account_id --profile $profile --output text

  # Check for errors
  if [[ $? -ne 0 ]]; then
    echo "Error deleting members in $region region."
    continue
  fi

  # Print output
  echo "Deleted accounts $account_id in $region region."

done

echo "Finished deleting SecurityHub member accounts."
