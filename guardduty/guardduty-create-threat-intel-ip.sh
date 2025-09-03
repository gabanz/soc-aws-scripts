#!/bin/bash

# Define the profile name and default region
profile="my-profile"
default_region="eu-central-1"

# Define the IAM policy/role/user name and the GuardDuty delegated admin account ID
iam_name="gd-tvm-ioc"
account_id="account_ID" # the account ID where the IAM user lives in
gd_admin="account_ID"   # specify if the GuardDuty delegated admin is in a different account ID

# Define S3 bucket name and the threat intel file name
bucket_name="bucket_name"
threat_file="threat-ip-list.csv"

# Optional: make sure in the bucket policy, GuardDuty service role in the delegated admin account is allowed access to the bucket, like in the following example:
###################################################################################
# {
#     "Version": "2012-10-17",
#     "Statement": [
#         {
#             "Sid": "AllowGuardDuty",
#             "Effect": "Allow",
#             "Principal": {
#                 "AWS": [
#                     "arn:aws:iam::$gd_admin:role/aws-service-role/guardduty.amazonaws.com/AWSServiceRoleForAmazonGuardDuty"
#                 ]
#             },
#             "Action": [
#                 "s3:GetObject",
#                 "s3:ListBucket"
#             ],
#             "Resource": [
#                 "arn:aws:s3:::$bucket_name",
#                 "arn:aws:s3:::$bucket_name/*"
#             ]
#         }
#     ]
# }
###################################################################################

# Define output file names
log_file=$(date -u +%Y%m%dT%H%M%SZ.log)
creds_file="$gd_admin-access_key.csv"

# Set the temporary file name
temp_file="guardduty_detectors.csv"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $default_region

# Define headers for CSV file
echo "region,detector_id" > "$temp_file"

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

# Call additional script to create IAM resources if current identity does not contain sufficient permission, or if separation of duty is needed
# read -p "Do you want to create specific IAM user, role and policy that manages GuardDuty Threat Intel Sets? (yes/no): " choice
# case "$choice" in
#   yes|Yes|y|Y )
#     source ../iam/create-gd-tvm-ioc.sh
#     ;;
#   no|No|n|N )
#     echo "Skipping IAM resources creation..."
#     ;;
#   * )
#     echo "Invalid choice. Skipping IAM resources creation..."
#     ;;
# esac

echo "Creating Threat IP List for each GuardDuty enabled regions..."
# Skip header line
tail -n +2 "$temp_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then

    # Execute the command and print output
    threat_intel_set_id=$(aws guardduty create-threat-intel-set \
      --detector-id $detector_id \
      --region $region \
      --name TVM-IoC \
      --format OTX_CSV \
      --location "s3://$bucket_name/$threat_file" \
      --profile "$profile" \
      --activate)
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $threat_intel_set_id" >> $log_file
    if [ $? -eq 0 ]; then
        echo "Successfully created Threat Intel IP list in $region region."
    else
        echo "Error: Failed to create Threat Intel IP list in $region region."
        exit 1
    fi

  fi
done

# Delete temporary file
echo "Deleting temporary files..."
rm $temp_file

# Verify results
echo "Finished. Logs saved in $log_file."
