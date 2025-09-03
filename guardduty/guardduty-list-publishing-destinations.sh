#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set input and output file names
input_file="guardduty_detectors.csv"
output_file="guardduty_publishing_destinations.csv"

echo "Listing publishing destinations for each regions..."
# Skip header line
tail -n +2 "$input_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then
    # Execute the command and print output
    pub_dest=$(aws guardduty list-publishing-destinations --region "$region" --detector-id "$detector_id" --profile $profile --output text)
    echo -e "$region, $detector_id, $pub_dest" >> "$output_file"
  fi
done

cat $output_file