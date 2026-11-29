"""Unit test for app.py, using moto: a fake DynamoDB that runs on your laptop.

Like a test bench before programming the FPGA: we check the logic without
touching real AWS (no account, no cost).

Run from the repo root:
    pip install -r lambda/requirements-dev.txt
    python -m pytest lambda/
"""

import json
import os

import boto3
import pytest
from moto import mock_aws

import app

TABLE = "test-counter"


@pytest.fixture
def fake_table(monkeypatch):
    # Fake settings, so nothing can ever reach a real AWS account.
    monkeypatch.setenv("AWS_DEFAULT_REGION", "ap-southeast-2")
    monkeypatch.setenv("AWS_ACCESS_KEY_ID", "testing")
    monkeypatch.setenv("AWS_SECRET_ACCESS_KEY", "testing")
    monkeypatch.setenv("TABLE_NAME", TABLE)

    with mock_aws():
        # Same table shape as backend.tf: one string key named "id".
        boto3.resource("dynamodb").create_table(
            TableName=TABLE,
            KeySchema=[{"AttributeName": "id", "KeyType": "HASH"}],
            AttributeDefinitions=[{"AttributeName": "id", "AttributeType": "S"}],
            BillingMode="PAY_PER_REQUEST",
        )
        app._table = None  # forget any table from a previous test
        yield
        app._table = None


def test_count_goes_up_by_one(fake_table):
    counts = []
    for _ in range(3):
        response = app.handler({}, None)
        assert response["statusCode"] == 200
        assert response["headers"]["Content-Type"] == "application/json"
        counts.append(json.loads(response["body"])["count"])

    assert counts == [1, 2, 3]
