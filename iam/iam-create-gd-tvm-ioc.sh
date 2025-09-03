#!/bin/bash

# Define the profile name and default region
profile="my-profile"

# Define the IAM policy/role/user name and the GuardDuty delegated admin account ID
iam_name="gd-tvm-ioc"
account_id="account_id" # the account ID where the IAM user lives in
gd_admin="account_id"   # specify if the GuardDuty delegated admin is in a different account ID

# Define output file names
log_file=$(date -u +%Y%m%dT%H%M%SZ.log)
creds_file="$gd_admin-access_key.csv"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $default_region

# Define the role policy document
role_policy='{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowToManageGuardDutyTrustedIPandThreatIPList",
      "Effect": "Allow",
      "Action": [
        "guardduty:*IPSet*",
        "guardduty:*ThreatIntelSet*",
        "guardduty:List*",
        "guardduty:Get*"
      ],
      "Resource": "*"
    },
    {
      "Sid": "AllowToManageS3Bucket",
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:ListBucket"
      ],
      "Resource": [
        "arn:aws:s3:::'"$bucket_name"'",
        "arn:aws:s3:::'"$bucket_name"'/*"
      ]
    },
    {
      "Sid": "AllowGuardDutyServiceRoleToManageTrustedIPandThreatIPList",
      "Effect": "Allow",
      "Action": [
        "iam:PutRolePolicy",
        "iam:DeleteRolePolicy"
      ],
      "Resource": [
        "arn:aws:iam::'"$gd_admin"':role/aws-service-role/guardduty.amazonaws.com/AWSServiceRoleForAmazonGuardDuty"
      ]
    }
  ]
}'

# Create the IAM policy
echo "Creating role policy..."
iam_policy=$(aws iam create-policy --policy-name "$iam_name" --policy-document "$role_policy" --profile "$profile" --description "Custom policy to allow changes in GuardDuty IP list in this account by synchronizing data from objects in S3 bucket")
policy_arn=$(echo $iam_policy | jq -r '.Policy.Arn')
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $iam_policy" > $log_file

# Create the IAM user
echo "Creating IAM user..."
iam_user=$(aws iam create-user --user-name "$iam_name" --profile "$profile")
user_arn=$(echo $iam_user | jq -r '.User.Arn')
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $iam_user" >> $log_file

# Get the user access keys
echo "Generating IAM access keys..."
echo "Access key ID,Secret access key" > $creds_file
AccessKey=$(aws iam create-access-key --user-name "$iam_name" --profile "$profile" | jq -r '.AccessKey')
user_access_key_id=$(echo $AccessKey | jq -r .AccessKeyId)
user_secret_key=$(echo $AccessKey | jq -r .SecretAccessKey)
echo "$user_access_key_id,$user_secret_key" >> $creds_file
echo "Access keys for IAM user $iam_name stored in $creds_file"

# Add delay to allow dependent resource creation before proceed
sleep 5

# Define the trust policy document
trust_policy='{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowUserToAssumeRole",
      "Effect": "Allow",
      "Principal": {
        "AWS": [
          "arn:aws:iam::'"$gd_admin"':user/'"$iam_name"'"
        ]
      },
      "Action": "sts:AssumeRole"
    }
  ]
}'

# Create the IAM role
echo "Creating IAM role..."
iam_role=$(aws iam create-role --role-name "$iam_name" --assume-role-policy-document "$trust_policy" --profile "$profile")
role_arn=$(echo $iam_role | jq -r '.Role.Arn')
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $iam_role" >> $log_file

# Attach the policy to the role
echo "Attaching policy to the role..."
aws iam attach-role-policy --role-name "$iam_name" --policy-arn "$policy_arn" --profile "$profile"

# Define the user policy document
user_policy='{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": "sts:AssumeRole",
            "Resource": "'"$role_arn"'"
        }
    ]
}'

# Create the IAM policy
echo "Creating user policy..."
iam_policy2=$(aws iam create-policy --policy-name "$iam_name-sts" --policy-document "$user_policy" --profile "$profile" --description "Custom policy to allow IAM user to assume role.")
policy_arn2=$(echo $iam_policy2 | jq -r '.Policy.Arn')
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $iam_policy2" >> $log_file

# echo "Attaching policy to the user..."
aws iam attach-user-policy --user-name "$iam_name" --policy-arn "$policy_arn2" --profile "$profile"

# Create a new profile with the IAM user credentials
echo "Creating an IAM user profile $iam_name..."
aws configure set aws_access_key_id $user_access_key_id --profile "$iam_name"
aws configure set aws_secret_access_key $user_secret_key --profile "$iam_name"

# Get the caller identity
caller_identity=$(aws sts get-caller-identity --output json --profile $iam_name)
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $caller_identity" >> $log_file
echo "Switching to user profile $iam_name..."

# Assume the IAM role
echo "Assuming the IAM role $iam_name..."
assumed_role=$(aws sts assume-role --role-arn "$role_arn" --profile "$iam_name" --role-session-name "$iam_name")
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $assumed_role" >> $log_file

# Create a new profile with the IAM role temporary credentials
temp_access_key_id=$(echo $assumed_role | jq -r '.Credentials.AccessKeyId')
temp_secret_key=$(echo $assumed_role | jq -r '.Credentials.SecretAccessKey')
session_token=$(echo $assumed_role | jq -r '.Credentials.SessionToken')

# Create a new profile with the temporary credentials
echo "Creating a secondary profile $iam_name-2..."
aws configure set aws_access_key_id "$temp_access_key_id" --profile "$iam_name-2"
aws configure set aws_secret_access_key "$temp_secret_key" --profile "$iam_name-2"
aws configure set aws_session_token "$session_token" --profile "$iam_name-2"
aws configure set region "$default_region" --profile "$iam_name-2"

# Get the caller identity
caller_identity2=$(aws sts get-caller-identity --output json --profile "$iam_name-2")
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $caller_identity2" >> $log_file
echo "Switching to secondary profile $iam_name-2..."
