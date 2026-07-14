"""
rate_lookup: fetches live currency exchange rates and records them in
DynamoDB. Invoked by API Gateway (HTTP API) on GET /rates.

Design notes:
- API key never touches source or environment variables in plaintext;
  it is read from Secrets Manager on each cold start / invocation.
- Table schema matches the existing single-partition-key table (id only):
  each stored item gets a synthetic id of "<base>_<quote>_<epoch>" so a
  new item is written per lookup rather than overwriting history.
"""

import json
import os
import time
import urllib.request
from decimal import Decimal

import boto3

TABLE_NAME = os.environ["TABLE_NAME"]
SECRET_ID = os.environ["API_KEY_SECRET_ID"]
BASE_CCY = os.environ.get("BASE_CURRENCY", "USD")
TRACKED_CCYS = os.environ.get("TRACKED_CURRENCIES", "EUR,GBP,JPY").split(",")

_dynamodb = boto3.resource("dynamodb")
_secrets = boto3.client("secretsmanager")
_table = _dynamodb.Table(TABLE_NAME)


def _load_api_key():
    secret = _secrets.get_secret_value(SecretId=SECRET_ID)
    payload = json.loads(secret["SecretString"])
    key = payload.get("exchangerate_api_key")
    if not key:
        raise RuntimeError("exchangerate_api_key missing from secret payload")
    return key


def _call_rate_api(api_key):
    url = f"https://v6.exchangerate-api.com/v6/{api_key}/latest/{BASE_CCY}"
    with urllib.request.urlopen(url, timeout=8) as resp:
        payload = json.loads(resp.read())
    if payload.get("result") != "success":
        raise RuntimeError(f"rate provider returned: {payload.get('result')}")
    return payload["conversion_rates"]


def _record(rates):
    ts = int(time.time())
    written = []
    for ccy in TRACKED_CCYS:
        rate = rates.get(ccy)
        if rate is None:
            continue
        item_id = f"{BASE_CCY}_{ccy}_{ts}"
        _table.put_item(
            Item={
                "id": item_id,
                "base_currency": BASE_CCY,
                "quote_currency": ccy,
                "rate": Decimal(str(rate)),
                "captured_at": ts,
            }
        )
        written.append({"pair": f"{BASE_CCY}/{ccy}", "rate": rate})
    return written


def handler(event, context):
    try:
        api_key = _load_api_key()
        rates = _call_rate_api(api_key)
        recorded = _record(rates)
        return {
            "statusCode": 200,
            "headers": {"Content-Type": "application/json"},
            "body": json.dumps({"base": BASE_CCY, "recorded": recorded}),
        }
    except Exception as exc:
        print(f"rate_lookup failed: {type(exc).__name__}: {exc}")
        return {
            "statusCode": 502,
            "headers": {"Content-Type": "application/json"},
            "body": json.dumps({"error": "failed to fetch/store exchange rates"}),
        }
