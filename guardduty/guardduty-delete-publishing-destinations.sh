#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set temporary file name
temp_file="guardduty_detectors.csv"

# Header for CSV
echo "region,detector_id" > "$temp_file"

echo "Listing GuardDuty enabled regions..."
# Loop through each region
for region in $(aws ec2 describe-regions --profile $profile --output text | awk 'NR > 1 {print $4}'); do
  # List GuardDuty detectors in the current region
  region_detectors=$(aws guardduty list-detectors --color off --output text --region $region --profile $profile)

  # Extract detector ID (or empty string if none)
  detector_id=$(echo "$region_detectors" | awk '$1 == "DETECTORIDS" {print $2}')
  if [ -z "$detector_id" ]; then
    detector_id=""
  fi

  # Append region and detector ID (or empty string)
  echo "$region,$detector_id" >> "$temp_file"

  # Separator between regions
  echo "" >> "$temp_file"
done

echo "List and delete publishing destinations for each regions..."
# Skip header line
tail -n +2 "$temp_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then
    echo "- Region: $region"
    # Get destination ID
    destination_id=$(aws guardduty list-publishing-destinations --region "$region" --detector-id "$detector_id" --profile $profile --output json | jq -r '.Destinations[].DestinationId')
    echo -e "$region, $detector_id, $destination_id"
    # Delete publishing destination
    aws guardduty delete-publishing-destination --region "$region" --detector-id "$detector_id" --destination-id "$destination_id" --profile $profile --output text
  fi
done

echo "Completed."