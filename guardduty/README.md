GuardDuty is a regional service, thus some actions need to be done for each regions where GuardDuty is enabled. Here are what the scripts are used for. 

`guardduty-list-detectors.sh`: List all the AWS regions and its respective GuardDuty detector IDs, if Guard Duty is enabled in that region.

`guardduty-list-members.sh`: Get the list of account IDs in each region where GuardDuty is enabled. Given the regions and detector IDs, this script will output the list of all member accounts in each regions. Then given a list of account IDs, it will filter the results to those member accounts only.

`guardduty-disassociate-members.sh`: Disassociate specified member accounts from the delegated administrator account from each region. Disassociating a member account removes the delegated admin account's ability to manage GuardDuty for the member accounts but it does not affect existing findings.

`guardduty-delete-members.sh`: Delete the associations between the administrator account and member accounts. For members which were added through invitation, deleting a member account will remove all findings and data associated with it. This is a permanent action and cannot be undone.
