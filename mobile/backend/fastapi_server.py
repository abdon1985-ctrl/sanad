# -*- coding: utf-8 -*-
"""FastAPI server wrapping SanadMobileEngine for remote-server mode.

Run locally or on a remote host:
    PYTHONPATH=.:mobile/backend SANAD_API_KEY=your-secret \\
        uvicorn fastapi_server:app --host 0.0.0.0 --port 8000

Then open the Sanad Android APK -> Settings -> choose "خادم Sanad (FastAPI)"
and enter the server URL + Bearer token. Zero app rebuild required.
"""
from __future__ import annotations

import os
from typing import List, Optional

from fastapi import Depends, FastAPI, Header, HTTPException
from pydantic import BaseModel

from sanad_mobile_engine import SanadMobileEngine

DATA_DIR = os.environ.get("SANAD_DATA_DIR", "./sanad_mobile_data")
API_KEY = os.environ.get("SANAD_API_KEY", "dev-key-change-me")

engine = SanadMobileEngine(DATA_DIR)
app = FastAPI(title="Sanad Mobile Gateway API", version="0.1.0")


def verify_bearer(authorization: Optional[str] = Header(default=None)) -> str:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Missing or invalid Bearer token")
    token = authorization[7:].strip()
    if token != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid token")
    return token


class PreAuthUpdate(BaseModel):
    auto_limit_minor: int
    daily_budget_minor: int
    currency: str = "USD"
    blocked_categories: List[str] = []


class SignRequest(BaseModel):
    approver: str = "mobile_owner"


class ExecutionRequest(BaseModel):
    item: str
    amount_minor: int
    currency: str = "USD"
    drop_response: bool = False
    human_approver: Optional[str] = None


class ExecuteExistingRequest(BaseModel):
    approval_id: str
    item: str
    amount_minor: int
    currency: str = "USD"
    drop_response: bool = False


class WakeelRequest(BaseModel):
    ticket_id: str = "T-MOBILE"
    text: str
    amount_minor: int = 2500
    age_days: int = 5
    charge_status: str = "succeeded"
    currency: str = "USD"
    human_approver: Optional[str] = None


@app.get("/health")
def health():
    return {"ok": True, "engine": "sanad-gateway", "mode": "remote_fastapi"}


@app.get("/dashboard")
def dashboard(_: str = Depends(verify_bearer)):
    return engine.dashboard()


@app.get("/ledger")
def ledger(limit: int = 100, _: str = Depends(verify_bearer)):
    return engine.get_ledger(limit=limit)


@app.get("/verify")
def verify(_: str = Depends(verify_bearer)):
    return engine.verify_integrity()


@app.post("/tamper-test")
def tamper_test(_: str = Depends(verify_bearer)):
    return engine.test_tamper_detection_on_copy()


@app.post("/seal")
def seal_checkpoint(_: str = Depends(verify_bearer)):
    return engine.seal_checkpoint()


@app.get("/pre-auth")
def get_pre_auth(_: str = Depends(verify_bearer)):
    return engine.get_pre_auth()


@app.put("/pre-auth")
def update_pre_auth(req: PreAuthUpdate, _: str = Depends(verify_bearer)):
    return engine.update_pre_auth(
        req.auto_limit_minor,
        req.daily_budget_minor,
        req.currency,
        req.blocked_categories,
    )


@app.post("/pre-auth/sign")
def sign_pre_auth(req: SignRequest, _: str = Depends(verify_bearer)):
    return engine.sign_pre_auth(req.approver)


@app.post("/pre-auth/tamper")
def tamper_pre_auth(_: str = Depends(verify_bearer)):
    return engine.tamper_pre_auth_byte()


@app.post("/approvals/derive")
def derive(req: ExecutionRequest, _: str = Depends(verify_bearer)):
    return engine.derive_approval(req.item, req.amount_minor, req.currency)


@app.post("/executions")
def execute(req: ExecutionRequest, _: str = Depends(verify_bearer)):
    return engine.execute_request(
        req.item,
        req.amount_minor,
        req.currency,
        req.drop_response,
        req.human_approver,
    )


@app.post("/executions/existing")
def execute_existing(req: ExecuteExistingRequest, _: str = Depends(verify_bearer)):
    return engine.execute_existing(
        req.approval_id,
        req.item,
        req.amount_minor,
        req.currency,
        req.drop_response,
    )


@app.get("/pending-approvals")
def pending(_: str = Depends(verify_bearer)):
    return engine.pending_approvals()


@app.post("/reconcile")
def reconcile(_: str = Depends(verify_bearer)):
    return engine.reconcile()


@app.post("/wakeel/handle")
def wakeel(req: WakeelRequest, _: str = Depends(verify_bearer)):
    return engine.wakeel_handle(
        req.ticket_id,
        req.text,
        req.amount_minor,
        req.age_days,
        req.charge_status,
        req.currency,
        req.human_approver,
    )


@app.get("/export/jsonl")
def export_jsonl(_: str = Depends(verify_bearer)):
    return engine.export_jsonl()


@app.post("/reset")
def reset(_: str = Depends(verify_bearer)):
    return engine.reset_demo(re_sign=True)
