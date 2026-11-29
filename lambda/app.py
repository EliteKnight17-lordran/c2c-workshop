"""Visitor counter: adds 1 to the count in DynamoDB and returns the new count.

API Gateway calls handler() once per request to GET /count.
"""

import json
import os

import boto3

# The table is created the first time handler() runs, not when this file is
# imported. That keeps the unit test (test_app.py) able to swap in a fake
# DynamoDB before any real AWS connection is made.
_table = None


def get_table():
    global _table
    if _table is None:
        # TABLE_NAME is set by Terraform in backend.tf.
        _table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
    return _table


def handler(event, context):
    # One atomic step in DynamoDB: "visits = visits + 1, then tell me the result".
    # Atomic means two visitors at the same moment can never get the same number.
    result = get_table().update_item(
        Key={"id": "site"},  # the hash-table key: one row for the whole site
        UpdateExpression="ADD visits :one",  # ADD starts from 0 if the row is new
        ExpressionAttributeValues={":one": 1},
        ReturnValues="UPDATED_NEW",
    )

    # DynamoDB returns numbers as Decimal; convert to a plain int for JSON.
    count = int(result["Attributes"]["visits"])

    return {
        "statusCode": 200,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps({"count": count}),
    }
