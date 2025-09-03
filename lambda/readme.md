## S3DataSync


This Lambda function deploys a Python code to copy objects stored in a source S3 bucket owned and managed by a third party into a destination S3 bucket owned by us.

#### Source S3 bucket policy:

Assuming the source S3 bucket only grants the following permissions to the destination account, this limits the solutions we can use, e.g. native S3 data replication feature or AWS DataSync can't be used.
Therefore, the code should work within this boundary, i.e. using only the List and Get permissions in S3.

```
{
    "Version": "2012-10-17",
    "Statement": [
        {
            “Effect”: “Allow”,
            “Principal”: {
                “AWS”: “arn:aws:iam::<DEST_ACCOUNT_ID>:root”
            },
            “Action”: [
                “s3:List*”,
                “s3:Get*”
            ],
            “Resource”: [
                “arn:aws:s3:::<SRC_S3_BUCKET>”,
                “arn:aws:s3:::<SRC_S3_BUCKET>/*”
            ]
        }
    ]
}
```

#### Destination S3 bucket policy:

This policy allows the IAM role assumed by the Lambda service to write objects into the destination S3 bucket.

```
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": {
                "AWS": "arn:aws:iam::<DEST_ACCOUNT_ID>:role/service-role/<IAM_ROLE_NAME>"
            },
            "Action": "s3:PutObject",
            "Resource": [
                "arn:aws:s3:::<DEST_S3_BUCKET>",
                "arn:aws:s3:::<DEST_S3_BUCKET>/*"
            ]
        }
    ]
}
```

#### IAM role and policy:

If the source or destination S3 bucket is encrypted by KMS customer managed key (CMK), the IAM role invoking the Lambda function must be granted permission to decrypt.
Here's an example IAM policy which includes permission to decrypt the objects in the source S3 bucket using KMS customer managed key, and additional permissions to log events in Cloudwatch for troubleshooting purposes. The policy should be attached to the IAM role or service role which invokes the Lambda function.

```
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Sid": "allow-logging1",
            "Effect": "Allow",
            "Action": "logs:CreateLogGroup",
            "Resource": "arn:aws:logs:<DEFAULT_REGION>:<DEST_ACCOUNT_ID>:*"
        },
        {
            "Sid": "allow-logging2",
            "Effect": "Allow",
            "Action": [
                "logs:CreateLogStream",
                "logs:PutLogEvents"
            ],
            "Resource": [
                "arn:aws:logs:<DEFAULT_REGION>:<DEST_ACCOUNT_ID>:log-group:/aws/lambda/<LAMBDA_FUNCTION_NAME>:*"
            ]
        },
        {
            "Sid": "allow-read-s3",
            "Effect": "Allow",
            "Action": [
                "s3:GetObject",
                "kms:Decrypt",
                "s3:ListBucket"
            ],
            "Resource": [
                "arn:aws:kms:<DEFAULT_REGION>:<ACCOUNT_ID>:key/<KMS_CMK_ID>",
                "arn:aws:s3:::<SRC_BUCKET_NAME>",
                "arn:aws:s3:::<SRC_BUCKET_NAME>/*",
                "arn:aws:s3:::<DEST_BUCKET_NAME>",
                "arn:aws:s3:::<DEST_BUCKET_NAME>/*"
            ]
        },
        {
            "Sid": "allow-write-s3",
            "Effect": "Allow",
            "Action": "s3:PutObject",
            "Resource": [
                "arn:aws:s3:::<DEST_BUCKET_NAME>",
                "arn:aws:s3:::<DEST_BUCKET_NAME>/*"
            ]
        }
    ]
}
```

#### Trigger:

Here's an example CloudFormation template to deploy an EventBridge rule which triggers the Lambda function at a specific time interval.
In this example, the function will copy objects from the source bucket to the destination bucket every hour.

```
{
  "AWSTemplateFormatVersion": "2010-09-09",
  "Description": "CloudFormation template for EventBridge Rulehourly-trigger",
  "Resources": {
    "Rule-xxx": {
      "Type": "AWS::Events::Rule",
      "Properties": {
        "Name": "hourly-trigger",
        "ScheduleExpression": "rate(1 hour)",
        "State": "ENABLED",
        "Description": "Run every hour",
        "EventBusName": "default",
        "Targets": [{
          "Arn": {
            "Fn::Sub": "arn:${AWS::Partition}:lambda:${AWS::Region}:${AWS::AccountId}:function:S3DataSync"
          }
        }]
      }
    }
  },
  "Parameters": {}
}
```

#### Limitations:
- Objects that failed to be copied are skipped without retry. However, another invocation of the code at the next interval should reattempt to copy the object.
