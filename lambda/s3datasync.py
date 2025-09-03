import boto3
import logging

# Initialize S3 client
s3 = boto3.client('s3')

# Setup logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

def lambda_handler(event, context):
    # Define your source and destination buckets
    source_bucket = 'SRC_S3_BUCKET_NAME'
    destination_bucket = 'DEST_S3_BUCKET_NAME'

    try:
        # List objects in source bucket
        response = s3.list_objects_v2(Bucket=source_bucket)
        if 'Contents' in response:
            for obj in response['Contents']:
                key = obj['Key']
                logger.info(f"Checking object: {key}")

                # Check if object already exists in destination bucket
                try:
                    s3.head_object(Bucket=destination_bucket, Key=key)
                    logger.info(f"Object {key} already exists in {destination_bucket}, skipping.")
                    continue  # Skip this object
                except s3.exceptions.ClientError as e:
                    if e.response['Error']['Code'] == '404':
                        logger.info(f"Object {key} does not exist in {destination_bucket}, proceeding to copy.")
                    else:
                        logger.error(f"Error checking object in destination bucket: {e}")
                        continue  # Skip this object if there's another error

                # Copy object from source to destination
                try:
                    s3.copy_object(
                        Bucket=destination_bucket,
                        CopySource={'Bucket': source_bucket, 'Key': key},
                        Key=key
                    )
                    logger.info(f"Successfully copied {key} to {destination_bucket}")
                except Exception as e:
                    logger.error(f"Failed to copy {key}: {e}")
                    continue  # Skip the failed object without stopping the process
        else:
            logger.info("No objects found in the source bucket.")
    except Exception as e:
        logger.error(f"Error while listing objects in bucket {source_bucket}: {e}")