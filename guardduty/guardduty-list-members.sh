#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Set input and output file names
input_file="guardduty_detectors.csv"
temp_file1="guardduty_accounts.csv"
temp_file2="guardduty_accounts_filtered.csv"
filtered_accounts="filtered_account_IDs.txt"
output_file="guardduty_filtered_accounts.csv"

echo "Listing associated members for each regions..."
# Skip header line
tail -n +2 "$input_file" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then
    # Execute the command and print output
    echo "Listing members in $region region..."
    members=$(aws guardduty list-members --region "$region" --detector-id "$detector_id" --profile $profile --output text | awk '{print $2}')
    echo -e "$region, $detector_id,\n$members" >> "$temp_file1"
  fi
done

echo "Filtering accounts..."
# Filter the GuardDuty Accounts file
while IFS= read -r line; do
  # Print line which ends with comma
  if [[ $line =~ ,$ ]]; then
    echo -e '\n'$line  >> $temp_file2
  else
    # Print line if the account ID matches filtered_accounts 
    if grep -Fq "$line" $filtered_accounts; then
      echo -e $line | tr '\n' ' ' >> $temp_file2
    fi
  fi
done < $temp_file1
echo -e '\n' >> $temp_file2

echo "Processing output..."
echo "region, detector_id, account_id" >> $output_file
while IFS= read -r line; do
  # Check if line is empty or contains only whitespace
  if [[ -z "$line" ]]; then
    echo ''
  else
    # Detect lines with region and detector ID
    if [[ "$line" =~ ^[a-z] ]]; then
      echo -e "$line" | tr '\n' ' ' >> $output_file
    else
      echo -e "$line" >> $output_file
    fi
  fi
done < $temp_file2

echo "Cleaning up..."
# Clean up by removing temp files
rm -f $temp_file1
rm -f $temp_file2

echo "Finished!"

cat $output_file