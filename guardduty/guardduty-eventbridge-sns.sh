#!/bin/bash

# Add the access keys of the IAM user with FullAdmin privilege or a user with
# read-only permissions to EC2 and GuardDuty, and write permissions to SNS and EventBridge
# in the GuardDuty delegated admin account.
# (This should really be added in the shell's environment variables instead of defined in the code)
# export AWS_ACCESS_KEY_ID=""
# export AWS_SECRET_ACCESS_KEY=""

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Define variables
EMAIL="email@address.com"
TOPIC_NAME="GuardDuty-Findings-Topic"
RULE_NAME="GuardDuty-Findings-Rule"

# Set temporary file name
TEMP_FILE="guardduty_detectors.csv"

# Header for temporary CSV file
echo "region,detector_id" > "$TEMP_FILE"

# Get full list of AWS regions
regions=$(aws ec2 describe-regions --output text --profile $profile | awk 'NR > 1 {print $4}')

echo "Listing GuardDuty enabled regions..."

# Loop through each region
for region in $regions; do
  # List GuardDuty detectors in the current region
  region_detectors=$(aws guardduty list-detectors --color off --output text --region $region --profile $profile)

  # Extract detector ID (or empty string if none)
  detector_id=$(echo "$region_detectors" | awk '$1 == "DETECTORIDS" {print $2}')
  if [ -z "$detector_id" ]; then
    detector_id=""
  fi

  # Append region and detector ID (or empty string)
  echo "$region,$detector_id" >> "$TEMP_FILE"

  # Separator between regions
  echo "" >> "$TEMP_FILE"
done

echo "Creating resources for each regions..."

# Skip header line
tail -n +2 "$TEMP_FILE" | while IFS=, read -r region detector_id; do
  # Skip regions which contains empty detector IDs
  if !([ -z "$detector_id" ]); then
    echo -e "\nRegion: $region"

    # Create SNS topic
    echo "Creating SNS topic..."
    topic_arn=$(aws sns create-topic --name $TOPIC_NAME --query 'TopicArn' --output text --region $region --profile $profile 2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "SNS Topic created."
        echo "aws sns list-topics --region $region --profile $profile | jq ."
        aws sns list-topics --region $region --profile $profile | jq .
    else
        echo "Failed to create SNS Topic."
        exit 1
    fi

    # Subscribe email to the SNS topic
    echo "Subscribing email to the SNS topic..."
    subscription_arn=$(aws sns subscribe --topic-arn $topic_arn --protocol email --notification-endpoint $EMAIL --query 'SubscriptionArn' --output text --region $region --profile $profile 2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "SNS Subscription created. Check registered email and confirm the subscription."
        echo "aws sns list-subscriptions --region $region --profile $profile | jq ."
        aws sns list-subscriptions --region $region --profile $profile | jq .
    else
        echo "Failed to create SNS Subscription."
        exit 1
    fi

    echo "Creating SNS policy..."
    # Set permissions for EventBridge to publish to SNS in the respective region
    sns_policy='{
      "Version": "2008-10-17",
      "Id": "__default_policy_ID",
      "Statement": [
        {
          "Sid": "__default_statement_ID",
          "Effect": "Allow",
          "Principal": {
            "AWS": "*"
          },
          "Action": [
            "SNS:GetTopicAttributes",
            "SNS:SetTopicAttributes",
            "SNS:AddPermission",
            "SNS:RemovePermission",
            "SNS:DeleteTopic",
            "SNS:Subscribe",
            "SNS:ListSubscriptionsByTopic",
            "SNS:Publish"
          ],
          "Resource": "'$topic_arn'"
        },
        {
          "Sid": "EventBridgePublish",
          "Effect": "Allow",
          "Principal": {
            "Service": "events.amazonaws.com"
          },
          "Action": "SNS:Publish",
          "Resource": "'$topic_arn'"
        }
      ]
    }'
    aws sns set-topic-attributes --topic-arn $topic_arn --attribute-name Policy --attribute-value "$sns_policy" --region $region --profile $profile

    if [ $? -eq 0 ]; then
        echo "Permissions added for EventBridge to publish to the SNS Topic."
        echo "aws sns get-topic-attributes --topic-arn $topic_arn --query Attributes.Policy --region $region --profile $profile | jq -r . | jq ."
        aws sns get-topic-attributes --topic-arn $topic_arn --query Attributes.Policy --region $region --profile $profile | jq -r . | jq .
    else
        echo "Failed to add permissions to the SNS Topic."
        exit 1
    fi

    echo "Creating EventBridge rule..."
    # Create EventBridge Rule for GuardDuty
    rule_arn=$(aws events put-rule --name $RULE_NAME --event-pattern "{\"source\": [\"aws.guardduty\"], \"detail-type\": [\"GuardDuty Finding\"]}" --region $region --profile $profile --state ENABLED --query 'RuleArn' 2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "EventBridge rule created."
        echo "aws events list-rules --region $region --profile $profile --name-prefix GuardDuty | jq ."
        aws events list-rules --region $region --profile $profile --name-prefix GuardDuty | jq .
    else
        echo "Failed to create EventBridge rule."
        continue
    fi

    # Add SNS target to the EventBridge rule
    rule_target=$(aws events put-targets \
      --rule "$RULE_NAME" \
      --region "$region" \
      --profile $profile \
      --targets '[
        {
          "Id": "1",
          "Arn": "'"$topic_arn"'",
        "InputTransformer": {
          "InputPathsMap": {
            "severity": "$.detail.severity",
            "Account_ID": "$.detail.accountId",
            "Finding_ID": "$.detail.id",
            "Finding_Type": "$.detail.type",
            "Finding_description": "$.detail.description",
            "region": "$.region"
          },
        "InputTemplate":"\"AWS account ID <Account_ID> has a severity <severity> GuardDuty finding type <Finding_Type> in the <region> region.\"\n\"Finding Description: <Finding_description>\"\n\n\"For more details, open the GuardDuty console for this account at https://console.aws.amazon.com/guardduty/home?region=<region>#/findings?search=id%3D<Finding_ID>\""        }
      }]' \
      2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "Added EventBridge rule target."
        echo "aws events list-targets-by-rule --rule $RULE_NAME --region $region --profile $profile | jq ."
        aws events list-targets-by-rule --rule $RULE_NAME --region $region --profile $profile | jq .
    else
        echo -e "Failed to add EventBridge rule target.\n"
        continue
    fi

  fi
done

# Remove temporary file
rm $TEMP_FILE

echo -e "\nSetup complete. To start receiving notifications, please click the subscription confirmation link sent to the registered email address."
