#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set the output file name
output_file="guardduty_detectors.csv"

# Header for CSV
echo "region,detector_id" > "$output_file"

# Loop through each region
for region in $(aws ec2 describe-regions --output text | awk 'NR > 1 {print $4}'); do
  # List GuardDuty detectors in the current region
  region_detectors=$(aws guardduty list-detectors --color off --output text --region $region)

  # Extract detector ID (or empty string if none)
  detector_id=$(echo "$region_detectors" | awk '$1 == "DETECTORIDS" {print $2}')
  if [ -z "$detector_id" ]; then
    detector_id=""
  fi

  # Append region and detector ID (or empty string)
  echo "$region,$detector_id" >> "$output_file"

  # Separator between regions
  echo "" >> "$output_file"
done

echo "GuardDuty detector list saved to: $output_file"

cat guardduty_detectors.csv