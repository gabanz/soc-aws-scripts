#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Define publishing destination properties here.
# These resources should be created prior to running this script.
# Make sure the S3 bucket and KMS key contains policy which allows GuardDuty to access them.
# Refer to https://docs.aws.amazon.com/guardduty/latest/ug/guardduty_exportfindings.html
s3_arn="INSERT_S3_ARN_HERE"
kms_arn="INSERT_KMS_ARN_HERE"

# Set the output file names
output_file="guardduty_publishing_destinations.csv"

# Set the temporary file name
temp_file="guardduty_detectors.csv"

# Define headers for CSV file
echo "region,detector_id" > "$temp_file"
echo "region,detector_id,pub_dest" > "$output_file"

echo "Listing GuardDuty enabled regions..."
# Loop through each region
for region in $(aws ec2 describe-regions --output text --profile $profile | awk 'NR > 1 {print $4}'); do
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

echo "Create publishing destinations for each regions..."
# Skip header line
tail -n +2 "$temp_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then

    echo -e "\nRegion: $region"
    # Execute the command and print output
    pub_dest=$(aws guardduty create-publishing-destination --region "$region" --detector-id "$detector_id" --destination-type "S3" --destination-properties DestinationArn="$s3_arn",KmsKeyArn="$kms_arn" --output text --profile $profile)
    if [ $? -eq 0 ]; then
        echo "Successfully configured publishing destination."
    else
        echo "Error: Failed to create publishing destination."
        exit 1
    fi

    # Write result to output file
    echo -e "$region,$detector_id,$pub_dest\n" >> "$output_file"

    # Update publishing frequency to 15mins
    echo "Updating publishing frequency..."
    aws guardduty update-detector --region "$region" --detector-id "$detector_id" --finding-publishing-frequency FIFTEEN_MINUTES --color off --output text --profile $profile
    if [ $? -eq 0 ]; then
        echo "Successfully updated publishing frequency to 15mins."
    else
        echo "Error: Failed to update publishing frequency."
        exit 1
    fi

  fi
done

# Delete temporary file
rm $temp_file

# Verify results
cat $output_file