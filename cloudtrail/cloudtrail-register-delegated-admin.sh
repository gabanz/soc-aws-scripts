#!/bin/bash

# Define the profile name and default region
profile="my-profile"
region="eu-central-1"

# Source the script to set AWS credentials and profile
source ../util/aws-set-profile.sh $profile $region

# Specify the AWS account ID you want to designate as the delegated admin here
DELEGATED_ACCOUNT_ID=""

# Check if DELEGATED_ACCOUNT_ID is set in the script, otherwise prompt user to input the ID
if [ -z "$DELEGATED_ACCOUNT_ID" ]; then
  read -p "Error: DELEGATED_ACCOUNT_ID is not set. Please enter the CloudTrail delegated admin's account ID: " DELEGATED_ACCOUNT_ID
fi

SERVICE_PRINCIPAL="cloudtrail.amazonaws.com"

# Check if there is an existing delegated admin
ADMIN=$(aws organizations list-delegated-administrators \
      --profile $profile \
      --service-principal "$SERVICE_PRINCIPAL" \
      --query 'DelegatedAdministrators[].Id' \
      --output text)

if [ -n "$ADMIN" ]; then
  echo "An existing delegated admin account found: $ADMIN"
  read -p "Do you want to remove the current delegated admin account? (yes/no): " choice

  case "$choice" in
    yes|Yes|y|Y )
      aws cloudtrail deregister-organization-delegated-admin --delegated-admin-account-id "$ADMIN" --region "$REGION" --profile $profile
      if [ $? -eq 0 ]; then
        echo "Successfully deregistered the existing delegated admin: $ADMIN"
      else
        echo "Error: Failed to deregister the existing delegated admin: $ADMIN"
        exit 1
      fi
      ;;
    no|No|n|N )
      echo "Skipping deregistration of the current delegated admin."
      ;;
    * )
      echo "Error: Invalid choice. Exiting."
      exit 1
      ;;
  esac
else
  echo "No existing delegated admin found."
fi

# Check for required permission using IAM simulate-principal-policy
aws iam simulate-principal-policy --profile $profile \
    --policy-source-arn "arn:aws:iam::$account_id:user/$(aws iam get-user --query 'User.UserName' --output text)" \
    --action-names "iam:RegisterOrganizationDelegatedAdmin" \
    --output text > /dev/null 2>&1

# Check the exit code for permission evaluation result
if [ $? -eq 0 ]; then

  # Pre-requisite check if trusted access for CloudTrail is enabled
  if aws organizations list-aws-service-access-for-organization --profile $profile \
      --query 'EnabledServicePrincipals[?ServicePrincipal==`'$SERVICE_PRINCIPAL'`]' \
      --output text | grep -q "$SERVICE_PRINCIPAL"
  then
    echo "Trusted access for CloudTrail is already enabled."
  else
    echo "Enabling trusted access for CloudTrail..."
    aws organizations enable-aws-service-access --service-principal "$SERVICE_PRINCIPAL" --profile $profile
    if [ $? -eq 0 ]; then
        echo "Trusted access for CloudTrail has been enabled."
    else
        echo "Error: Failed to enable trusted access for CloudTrail. Please check the AWS CLI output for details."
        exit 1
    fi
  fi

  # Register CloudTrail delegated admin
  aws cloudtrail register-organization-delegated-admin --profile $profile \
    --member-account-id "$DELEGATED_ACCOUNT_ID" \
    --output text 2>/dev/null

  if [ $? -eq 0 ]; then
    echo "Successfully designated account $DELEGATED_ACCOUNT_ID as the CloudTrail delegated administrator."
  else
    echo "Error: Failed to register delegated admin. Please check the AWS CLI output for details."
  fi

else
  # Permission check failed, inform user
  echo "Error: Insufficient permissions to designate a CloudTrail delegated admin. The IAM user running this script requires the 'iam:RegisterOrganizationDelegatedAdmin' permission."
fi

# Prompt user to proceed with the second script
read -p "Do you want to proceed with creating CloudTrail logging? (yes/no): " choice

case "$choice" in 
  yes|Yes|y|Y ) 
    echo "Proceeding with CloudTrail logging setup..."
    ./cloudtrail-create-trail.sh
    ;;
  no|No|n|N ) 
    echo "Skipping CloudTrail logging setup."
    ;;
  * ) 
    echo "Invalid choice. Exiting."
    exit 1
    ;;
esac

echo "Setup completed."