#!/bin/bash

profile=$1
region=$2

# Set the AWS credentials in environment variables
export AWS_ACCESS_KEY_ID=$(aws configure get aws_access_key_id --profile $profile)
export AWS_SECRET_ACCESS_KEY=$(aws configure get aws_secret_access_key --profile $profile)
export AWS_SESSION_TOKEN=$(aws configure get aws_session_token --profile $profile)

# Check if AWS credentials exist in environment variables, otherwise prompt user for input
if [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
  echo "Error: Please provide AWS credentials needed to run this script: AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY"
  if [ -t 0 ]; then
    read -p "Enter AWS Access Key ID: " AWS_ACCESS_KEY_ID
    read -p "Enter AWS Secret Access Key: " AWS_SECRET_ACCESS_KEY
    read -p "Enter AWS Session Token (if applicable, leave blank otherwise): " AWS_SESSION_TOKEN
  else
      echo "This script requires AWS credentials to be set in a non-interactive environment."
      return 1
  fi
fi

if [ ! -z "$AWS_ACCESS_KEY_ID" ]; then
  aws configure set aws_access_key_id $AWS_ACCESS_KEY_ID --profile $profile
fi

if [ ! -z "$AWS_SECRET_ACCESS_KEY" ]; then
  aws configure set aws_secret_access_key $AWS_SECRET_ACCESS_KEY --profile $profile
fi

if [ ! -z "$AWS_SESSION_TOKEN" ]; then
  aws configure set aws_session_token $AWS_SESSION_TOKEN --profile $profile
fi

# Set the region for the profile
aws configure set region $region --profile $profile

# Identify the AWS account and user/role
account_details=$(aws sts get-caller-identity --output json --profile $profile)
if [ $? -ne 0 ]; then
  echo "Error: Failed to identify AWS account and user/role. Please check your AWS credentials."
  exit 1
fi

# Extract and print the account ID, ARN, and user/role entity
account_id=$(echo $account_details | jq -r .Account)
arn=$(echo $account_details | jq -r .Arn)
entity=$(echo "$arn" | awk -F/ '{print $NF}')
echo "Running the script on behalf of $entity in account ID $account_id."
