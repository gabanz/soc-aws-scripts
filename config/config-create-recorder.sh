for region in $(aws ec2 describe-regions --query "Regions[].RegionName" --output text); do
    aws configservice put-configuration-recorder \
      --configuration-recorder name="default" \
      --role-arn "arn:aws:iam::ACCOUNT_ID:role/AWSConfigRole" \
      --recording-group allSupported=true \
      --region $region
    
    aws configservice put-delivery-channel \
      --delivery-channel-name default \
      --s3-bucket-name your-config-bucket-name \
      --sns-topic-arn arn:aws:sns:REGION:ACCOUNT_ID:your-sns-topic \
      --s3-key-prefix AWSLogs/ACCOUNT_ID/Config \
      --region $region
    
    aws configservice start-configuration-recorder \
      --configuration-recorder-name default \
      --region $region
done
