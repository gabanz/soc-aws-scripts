#!/bin/bash

##################################################################################
#                                                                                #
#   This script iterates through all the accounts in an AWS organization         #
#   and lists specific EC2 instance details in all the regions into a CSV file   #
#                                                                                #
#   Description of the columns in the CSV output:                                #
#   - query_account_id: The account ID making the query.                         #
#   - region: The AWS region.                                                    #
#   - owner_id: The account ID owning the instance.                              #
#   - instance_id: The instance identifier.                                      #
#   - status: The state of the instance.                                         #
#   - privateDnsName: The private DNS name of the instance.                      #
#   - private_ip: The private IPv4 address of the instance.                      #
#   - public_ip: The public IPv4 address of the instance.                        #
#                                                                                #
##################################################################################


# Define the variables
org_name="ORG_NAME"
user_name="USER_NAME"
switch_role_name="ROLE_NAME"
assumed_role_arn="ROLE_ARN"
profile_name="$user_name-$org_name"
output_file="ec2-list.csv"

# Print header to csv file
echo "query_account_id,region,owner_id,instance_id,status,privateDnsName,private_ip,public_ip" > "$output_file"

# List all accounts in the organization
accounts=$(aws organizations list-accounts --query 'Accounts[*].Id' --output text --profile $profile_name)
echo -e "Listing all AWS account IDs in $org_name:\n$accounts"

# Loop through each accounts
for account_id in $accounts; do

    echo -e "\n\n####################################################################\n\n"
    echo "Checking IAM permissions for account $account_id..."

    # Simulate assuming the role in the account
    simulate_response=$(aws iam simulate-principal-policy --policy-source-arn "$assumed_role_arn" --action-names sts:AssumeRole --resource-arns arn:aws:iam::"$account_id":role/"$switch_role_name" --profile "$profile_name")

    # Check if the simulation allows assuming the role
    allow=$(echo "$simulate_response" | jq -r '.EvaluationResults[].EvalDecision' | grep -c "allow")

    if [ "$allow" -eq 1 ]; then

        echo "Switching to $switch_role_name role in account $account_id..."

        # Name the current session
        session_name="$profile_name-$account_id"
        
        # Assume role in the account
        assumed_role=$(aws sts assume-role --role-arn arn:aws:iam::"$account_id":role/"$switch_role_name" --role-session-name "$session_name" --profile "$profile_name")

        # Extract temporary credentials
        access_key=$(echo "$assumed_role" | jq -r .Credentials.AccessKeyId)
        secret_key=$(echo "$assumed_role" | jq -r .Credentials.SecretAccessKey)
        session_token=$(echo "$assumed_role" | jq -r .Credentials.SessionToken)

        # Configure AWS CLI with temporary credentials
        aws configure set aws_access_key_id $access_key
        aws configure set aws_secret_access_key $secret_key
        aws configure set aws_session_token $session_token

        # Loop through each regions
        for region in $(aws ec2 describe-regions --output text --profile "$profile_name" | awk 'NR > 1 {print $4}'); do
            echo "Listing EC2 instances in region $region for account $account_id..."
            # List EC2 instances using assumed role
            ec2_list=$(aws ec2 describe-instances --region $region --output json 2>&1)
            ec2_status=$?
        
            if [ $ec2_status -ne 0 ]; then
                echo "Error: Unable to describe instances in account $account_id region $region. Skipping..."
                continue
            fi

            # Check if there are any instances in the region
            instance_count=$(echo "$ec2_list" | jq '.Reservations | length')
            # If there are instances, write them to CSV
            if [ "$instance_count" -gt 0 ]; then
                # Print to console
                echo "$ec2_list" | jq -r '.Reservations[].Instances[] | {InstanceId, State: .State.Name, PrivateDnsName, PrivateIpAddress, PublicIpAddress}'
                # Output to csv file
                echo "$ec2_list" | jq -r --arg account_id "$account_id" --arg region "$region" '
                    .Reservations[] | {
                        OwnerId: .OwnerId,
                        Instances: .Instances[]
                    } | 
                    [$account_id, $region, .OwnerId, .Instances.InstanceId, .Instances.State.Name, .Instances.PrivateDnsName, .Instances.PrivateIpAddress, .Instances.PublicIpAddress] | 
                    @csv' >> "$output_file"
            fi
            
            # Reset AWS CLI temporary credentials
            aws configure set aws_access_key_id ""
            aws configure set aws_secret_access_key ""
            aws configure set aws_session_token ""
        
        done

    else
        echo "Skipping account $account_id: No permission to assume role"
    fi
done
    
echo -e "\n\nEC2 instance details have been successfully exported to $output_file"

