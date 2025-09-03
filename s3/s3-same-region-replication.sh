#!/bin/bash

# Define variables
DEFAULT_REGION="eu-central-1"
SRC_BUCKET="source-bucket-name"
DEST_BUCKET="destination-bucket-name"
SRC_ACCOUNT="source_account_ID"
DEST_ACCOUNT="destination_account_ID"
ROLE_NAME="s3-replication-role"
POLICY_NAME="s3-replication-policy"
SRC_PROFILE="source_account_profile_name_with_S3_permission"
SRC_PROFILE_IAM="source_account_profile_name_with_IAM_permission"
DEST_PROFILE="destination_account_profile_name"
RULE_NAME="Replicate_to_$DEST_ACCOUNT-$DEST_BUCKET"

echo -e "This script will replicate objects from $SRC_BUCKET to $DEST_BUCKET in account ID $DEST_ACCOUNT\n"

# Create IAM Role for Replication in the source account
echo "Creating IAM role in the source account..."
iam_role=$(aws iam create-role --profile $SRC_PROFILE_IAM --role-name $ROLE_NAME --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "s3.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}')
echo $iam_role | jq .

# Attach Policy to Role in the source account
echo "Attaching replication policy to the IAM role in the source account..."
aws iam put-role-policy --profile $SRC_PROFILE_IAM --role-name $ROLE_NAME --policy-name $POLICY_NAME --policy-document '{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": [
                "s3:GetObjectVersion",
                "s3:GetObjectVersionAcl"
            ],
            "Resource": "arn:aws:s3:::'$SRC_BUCKET'/*"
        },
        {
            "Effect":"Allow",
            "Action":[
                "s3:ListBucket",
                "s3:GetReplicationConfiguration"
            ],
            "Resource": "arn:aws:s3:::'$SRC_BUCKET'"
        },
        {
            "Effect": "Allow",
            "Action": [
                "s3:ReplicateObject",
                "s3:ReplicateDelete",
                "s3:ReplicateTags",
                "s3:GetObjectVersionTagging",
                "s3:ObjectOwnerOverrideToBucketOwner"
            ],
            "Resource": "arn:aws:s3:::'$DEST_BUCKET'/*"
        }
    ]
}'
# Verify role policy was attached
iam_policy=$(aws iam get-role-policy --profile $SRC_PROFILE_IAM --role-name $ROLE_NAME --policy-name $POLICY_NAME)
echo $iam_policy | jq .

# Get the Role ARN
ROLE_ARN=$(aws iam get-role --role-name $ROLE_NAME --query 'Role.Arn' --output text --profile $SRC_PROFILE_IAM)

# Enable Versioning on Source and Destination Buckets
echo "Enabling bucket versioning on the source account..."
aws s3api put-bucket-versioning --bucket $SRC_BUCKET --versioning-configuration Status=Enabled --profile $SRC_PROFILE
echo "Enabling bucket versioning on the destination account..."
aws s3api put-bucket-versioning --bucket $DEST_BUCKET --versioning-configuration Status=Enabled --profile $DEST_PROFILE

# Add bucket policy to destination bucket to allow replication from the source bucket
echo "Adding policy to the destination bucket..."
aws s3api put-bucket-policy --bucket $DEST_BUCKET --profile $DEST_PROFILE --policy '{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "AllowReplication",
            "Effect": "Allow",
            "Principal": {
                "AWS": "'$ROLE_ARN'"
            },
            "Action": [
                "s3:ReplicateObject",
                "s3:ReplicateDelete",
                "s3:ReplicateTags",
                "s3:GetObjectVersionTagging",
                "s3:ObjectOwnerOverrideToBucketOwner"
            ],
            "Resource": "arn:aws:s3:::'$DEST_BUCKET'/*"
        }
    ]
}'
# Verify bucket policy was attached
aws s3api get-bucket-policy --bucket $DEST_BUCKET --profile $DEST_PROFILE | jq -r '.Policy' | jq .

# Configure Replication Rule on Source Bucket
echo "Configuring replication rule on the source bucket..."
replication_rule=$(aws s3api put-bucket-replication --bucket $SRC_BUCKET --profile $SRC_PROFILE --replication-configuration '{
    "Role": "'$ROLE_ARN'",
    "Rules": [
        {
            "ID": "'$RULE_NAME'",
            "Status": "Enabled",
            "Prefix": "",
            "Destination": {
                "Bucket": "arn:aws:s3:::'$DEST_BUCKET'",
                "Account": "'$DEST_ACCOUNT'",
                "AccessControlTranslation": {
                    "Owner":"Destination"
                }
            }
        }
    ]
}')
echo $replication_rule

echo "Replication setup complete."

# Monitor the replication status to ensure objects are being copied
echo "Monitoring replication status..."
replication_status=$(aws s3api get-bucket-replication --bucket $SRC_BUCKET --profile $SRC_PROFILE)
echo $replication_status | jq .

# Verify that objects are being replicated to the destination bucket
echo "Verifying replicated objects in the destination bucket..."
aws s3 ls s3://$DEST_BUCKET --profile $DEST_PROFILE

echo "Completed."
