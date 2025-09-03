#!/bin/bash

# Define the profile name
profile="my-profile"

# Define variables here
LOG_ACCOUNT_ID="" # Log Archive account ID, typically also the CloudTrail delegated admin's account ID
REGION=""     # The region
S3_BUCKET_NAME=""
TRAIL_NAME=""
KMS_KEY_ID=""
KMS_KEY_ARN="arn:aws:kms:$REGION:$LOG_ACCOUNT_ID:key/$KMS_KEY_ID"
#CLOUDWATCH_LOG_GROUP_ARN="arn:aws:logs:$REGION:$LOG_ACCOUNT_ID:log-group:log-group-name"
#CLOUDWATCH_ROLE_ARN="arn:aws:iam::$LOG_ACCOUNT_ID:role/role-name"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Check if LOG_ACCOUNT_ID is set in the script, otherwise prompt user for input
if [ -z "$LOG_ACCOUNT_ID" ]; then
  read -p "Error: LOG_ACCOUNT_ID is not set. Please enter the AWS account ID where the resources exist: " LOG_ACCOUNT_ID
fi

# Check if REGION is set in the script, otherwise prompt user for input
if [ -z "$REGION" ]; then
  read -p "Error: REGION is not set. Please enter the region where the resources exist: " REGION
fi

# Check if S3_BUCKET_NAME is set in the script, otherwise prompt user for input
if [ -z "$S3_BUCKET_NAME" ]; then
  read -p "Error: S3_BUCKET_NAME is not set. Please enter the S3 bucket name: " S3_BUCKET_NAME
fi

# Check if TRAIL_NAME is set in the script, otherwise prompt user for input
if [ -z "$TRAIL_NAME" ]; then
  read -p "Error: TRAIL_NAME is not set. Please enter CloudTrail name: " TRAIL_NAME
fi

# Check if KMS_KEY_ID is set in the script, otherwise prompt user for input
if [ -z "$KMS_KEY_ID" ]; then
  read -p "Error: KMS_KEY_ID is not set. Please enter the KMS Key ID, or leave blank to create a new key: " KMS_KEY_ID
  export KMS_KEY_ID
fi

# Function to check if S3 bucket exists
check_create_s3_bucket() {
  aws s3api head-bucket --bucket $S3_BUCKET_NAME --profile $profile 2>/dev/null
  if [ $? -ne 0 ]; then
    echo "S3 bucket $S3_BUCKET_NAME does not exist. Creating bucket..."
    bucket_url=$(aws s3api create-bucket --bucket $S3_BUCKET_NAME --region $REGION --profile $profile --create-bucket-configuration LocationConstraint=$REGION | jq .Location)
    if [ $? -eq 0 ]; then
      echo "S3 bucket $S3_BUCKET_NAME created successfully."
    else
      echo "Error: Failed to create S3 bucket."
      exit 1
    fi
  else
    echo "S3 bucket $S3_BUCKET_NAME already exists."
  fi
}

# Function to check if KMS key exists
check_create_kms_key() {
  kms_key_details=$(aws kms describe-key --key-id $KMS_KEY_ID --profile $profile 2>/dev/null)
  if [ $? -ne 0 ]; then

    echo "KMS key $KMS_KEY_ID does not exist. Creating key..."
    kms_key_details=$(aws kms create-key --description "Key for CloudTrail" --profile $profile --output json)
    echo $kms_key_details | jq .KeyMetadata
    KMS_KEY_ARN=$(echo $kms_key_details | jq -r .KeyMetadata.Arn)
    KMS_KEY_ID=$(echo $kms_key_details | jq -r .KeyMetadata.KeyId)
    export KMS_KEY_ARN=$KMS_KEY_ARN
    export KMS_KEY_ID=$KMS_KEY_ID

    if [ $? -eq 0 ]; then
      echo "KMS key created successfully."

      # Create key alias with the same name as the S3 bucket for easier identification
      echo "Creating KMS key alias..."
      aws kms create-alias \
      --profile $profile \
      --alias-name alias/$S3_BUCKET_NAME \
      --target-key-id $KMS_KEY_ARN
      if [ $? -eq 0 ]; then
        echo "Key alias created successfully."
      else
        echo "Error: Failed to create key alias."
        exit 1
      fi

      # Apply default encryption using the specified KMS key
      echo "Applying server-side encryption to S3 bucket..."
      aws s3api put-bucket-encryption \
        --profile $profile \
        --bucket $S3_BUCKET_NAME \
        --server-side-encryption-configuration '{
          "Rules": [
            {
              "ApplyServerSideEncryptionByDefault": {
                "SSEAlgorithm": "aws:kms",
                "KMSMasterKeyID": "'$KMS_KEY_ARN'"
              }
            }
          ]
        }'
      if [ $? -eq 0 ]; then
        echo "Server-side encryption applied successfully."
      else
        echo "Error: Failed to encrypt the S3 bucket with the KMS key."
        exit 1
      fi

    else
      echo "Error: Failed to create KMS key."
      exit 1
    fi
  else
    echo "KMS key $KMS_KEY_ID already exists."
  fi
}

# Function to append CloudTrail policy to S3 bucket
append_s3_bucket_policy() {
  BUCKET_NAME=$1
  NEW_POLICY='{
    "Version": "2012-10-17",
    "Statement": [
      {
        "Sid": "AllowCloudTrailToPutLogs",
        "Effect": "Allow",
        "Principal": {
          "Service": "cloudtrail.amazonaws.com"
        },
        "Action": [
          "s3:PutObject"
        ],
        "Resource": "arn:aws:s3:::'$BUCKET_NAME'/AWSLogs/*",
        "Condition": {
          "StringEquals": {
            "s3:x-amz-acl": "bucket-owner-full-control"
          }
        }
      },
      {
        "Sid": "AllowCloudTrailToReadBucketACL",
        "Effect": "Allow",
        "Principal": {
          "Service": "cloudtrail.amazonaws.com"
        },
        "Action": "s3:GetBucketAcl",
        "Resource": "arn:aws:s3:::'$BUCKET_NAME'"
      }
    ]
  }'

  # Retrieve the existing bucket policy
  existing_policy=$(aws s3api get-bucket-policy --bucket $BUCKET_NAME --profile $profile --query Policy --output text 2>/dev/null)

  if [ $? -eq 0 ]; then
    # Existing policy found, parse it
    existing_policy=$(echo $existing_policy | jq -c .)
    echo "Existing bucket policy retrieved."
  else
    # No existing policy, create a new one
    existing_policy='{"Version": "2012-10-17", "Statement": []}'
    echo "No existing bucket policy found. Creating a new policy."
  fi

  # Append the new policy statement
  updated_policy=$(echo $existing_policy | jq --argjson newStatement "$NEW_POLICY" '.Statement += $newStatement.Statement')

  # Apply the updated bucket policy
  aws s3api put-bucket-policy --bucket $BUCKET_NAME --policy "$updated_policy" --profile $profile

  if [ $? -eq 0 ]; then
    echo "Bucket policy updated successfully."
    aws s3api get-bucket-policy --bucket $BUCKET_NAME --query Policy --profile $profile --output text | jq .
  else
    echo "Error: Failed to update bucket policy."
    exit 1
  fi
}

# Function to update KMS key policy for CloudTrail
update_kms_key_policy() {
  KMS_KEY_ID=$1
  NEW_KMS_POLICY='{
    "Version": "2012-10-17",
    "Statement": [
      {
        "Sid": "Allow CloudTrail to use the key",
        "Effect": "Allow",
        "Principal": {
          "Service": "cloudtrail.amazonaws.com"
        },
        "Action": [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ],
        "Resource": "*"
      },
      {
        "Sid": "Allow principals in the account to use the key",
        "Effect": "Allow",
        "Principal": {
          "AWS": "arn:aws:iam::'"$account_id"':root"
        },
        "Action": [
          "kms:*"
        ],
        "Resource": "*"
      }
    ]
  }'

  # Retrieve the existing KMS key policy
  existing_kms_policy=$(aws kms get-key-policy --key-id $KMS_KEY_ID --policy-name default --profile $profile --output text 2>/dev/null)

  if [ $? -eq 0 ]; then
    # Existing policy found, parse it
    existing_kms_policy=$(echo $existing_kms_policy | jq -c .)
    echo "Existing KMS key policy retrieved."
  else
    # No existing policy, create a new one
    existing_kms_policy='{"Version": "2012-10-17", "Statement": []}'
    echo "No existing KMS key policy found. Creating a new policy..."
  fi

  # Append the new KMS policy statement
  updated_kms_policy=$(echo $existing_kms_policy | jq --argjson newStatement "$NEW_KMS_POLICY" '.Statement += $newStatement.Statement')

  # Apply the updated KMS key policy
  aws kms put-key-policy --key-id $KMS_KEY_ID --policy-name default --policy "$updated_kms_policy" --profile $profile

  if [ $? -eq 0 ]; then
    echo "KMS key policy updated successfully."
    aws kms get-key-policy --key-id $KMS_KEY_ID --policy-name default --query Policy --profile $profile --output text | jq .
  else
    echo "Error: Failed to update KMS key policy."
    exit 1
  fi
}

# Function to check if service-linked role exists
check_service_linked_role() {
  aws iam get-role --role-name AWSServiceRoleForCloudTrail --profile $profile &> /dev/null
  if [ $? -ne 0 ]; then
    echo "Creating service-linked role for CloudTrail..."
    aws iam create-service-linked-role --aws-service-name cloudtrail.amazonaws.com --profile $profile
    if [ $? -eq 0 ]; then
      echo "Service-linked role created successfully."
    else
      echo "Error: Failed to create service-linked role."
      exit 1
    fi
  else
    echo "Service-linked role for CloudTrail already exists."
  fi
}

# Create and create S3 bucket if it doesn't exist
echo "Checking S3 bucket..."
check_create_s3_bucket

# Create and create KMS key if it doesn't exist
echo "Checking KMS key..."
check_create_kms_key

# Append the S3 bucket policy
echo "Checking S3 bucket policy..."
append_s3_bucket_policy $S3_BUCKET_NAME

# Update the KMS key policy
echo "Checking KMS key policy..."
update_kms_key_policy $KMS_KEY_ID

# Create the multi-region, organization-wide CloudTrail
# --include-global-service-events : include events from global services such as IAM
# --is-multi-region-trail : creates a trail that applies to all regions
# --is-organization-trail : creates trail for all accounts in org, Can only be done by user in management account or CloudTrail delegated admin account
# Optional flags to include if needed:
# --enable-log-file-validation
# --cloud-watch-logs-log-group-arn $CLOUDWATCH_LOG_GROUP_ARN
# --cloud-watch-logs-role-arn $CLOUDWATCH_ROLE_ARN
echo "Creating trail..."
aws cloudtrail create-trail \
  --profile $profile \
  --name $TRAIL_NAME \
  --s3-bucket-name $S3_BUCKET_NAME \
  --kms-key-id $KMS_KEY_ARN \
  --include-global-service-events \
  --is-multi-region-trail \
  --is-organization-trail \
  | jq .

# Check and create service-linked role if it doesn't exist
check_service_linked_role

# Start logging
echo "Start logging..."
aws cloudtrail start-logging --name $TRAIL_NAME --profile $profile

echo "CloudTrail setup completed!"
