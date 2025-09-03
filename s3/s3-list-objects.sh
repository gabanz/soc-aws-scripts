#!/bin/bash

region="eu-central-1"
bucket_name="bucket-name"
profile="my-profile"
output_file="$bucket_name.txt"

function list_objects() {
  local ContinuationToken=""
  local MaxKeys=1000

  while true; do
    if [ -z "$ContinuationToken" ]; then
      response=$(aws s3api list-objects-v2 --bucket $bucket_name --max-keys $MaxKeys --region $region --profile $profile)
    else
      response=$(aws s3api list-objects-v2 --bucket $bucket_name --max-keys $MaxKeys --continuation-token "$ContinuationToken" --region $region --profile $profile)
    fi

    objects=$(echo "$response" | jq -r '.Contents[] | .Key, .LastModified')
    echo "$objects" >> $output_file
    ContinuationToken=$(echo "$response" | jq -r '.NextContinuationToken')

    if [ -z "$ContinuationToken" ]; then
      break
    fi
  done
}

list_objects