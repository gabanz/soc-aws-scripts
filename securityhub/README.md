Security Hub is a regional service, thus some actions need to be done for each regions where Security Hub is enabled. Here are what the scripts are used for. 

`securityhub-list-members.sh`: Get the list of Sable account IDs in each region where Security Hub is enabled. Given the regions and detector IDs, this script will output the list of all member accounts in each regions. Then given a list of Sable account IDs, it will filter the results to those member accounts only.

`securityhub-disassociate-members.sh`: Disassociate specified member accounts from the delegated administrator account from each region. Disassociating a member account removes the delegated admin account's ability to manage Security Hub for the member accounts but it does not affect existing findings.

`securityhub-delete-members.sh`: Delete the associations between the administrator account and member accounts. For members which were added through invitation, deleting a member account will remove all findings and data associated with it. This is a permanent action and cannot be undone.