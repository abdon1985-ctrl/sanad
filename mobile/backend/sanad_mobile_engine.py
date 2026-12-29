# -*- coding: utf-8 -*-
"""Sanad Mobile Engine — thin adapter over the REAL sanad/ and wakeel/ packages.

This module implements NO authorization, hashing, claiming, or reconciliation
logic of its own. Every decision delegates directly to:
  - sanad.chain.ChainedLedger / verify_chain / seal / verify_checkpoints
  - sanad.claims.ClaimStore (SQLite WAL atomic single-use claims)
  - sanad.policy.PreAuthorization / read_document
  - sanad.gateway.Gateway (EXP-003, EXP-004, EXP-014)
  - sanad.reconcile.recover_on_startup (EXP-001, EXP-012)
  - sanad.identity.Signer (Ed25519)
  - wakeel.wakeel_agent.RefundAgent / RefundRequest

Used identically by:
  1. Android APK embedded Python runtime (Chaquopy via MethodChannel)
  2. Remote FastAPI server mode (mobile/backend/fastapi_server.py)
"""
from __future__ import annotations

import base64
import json
import os
import platform
import shutil
import sys
import threading
import time
import uuid
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import (
    Encoding,
    NoEncryption,
    PrivateFormat,
)

from sanad.chain import (
    ChainedLedger,
    GENESIS,
    seal,
    verify_chain,
    verify_checkpoints,
)
from sanad.claims import ClaimStore
from sanad.gateway import Gateway
from sanad.identity import Signer
from sanad.policy import PreAuthorization, read_document
from sanad.providers import Provider, ProviderRejected
from sanad.reconcile import recover_on_startup
from wakeel.wakeel_agent import RefundAgent, RefundRequest

DEFAULT_PRE_AUTH = {
    "auto_limit_minor": 5000,
    "daily_budget_minor": 20000,
    "currency": "USD",
    "blocked_categories": ["investment", "cash_advance"],
}


class LocalDemoProvider(Provider):
    """Persisted local provider for offline phone execution and chaos testing.

    Records every committed action in `provider_state.json` so reconciliation
    (`recover_on_startup`) genuinely settles against persisted provider reality
    even after app restarts.
    """

    name = "local_demo"

    def __init__(self, state_path: str):
        self.state_path = state_path
        self._lock = threading.Lock()
        self.drop_next_response = False
        self.reject_next_message: Optional[str] = None
        if not os.path.exists(self.state_path):
            self._save({
                "records": {},
                "by_receipt": {},
                "charged_minor": 0,
                "calls": 0,
            })

    def _load(self) -> dict:
        with open(self.state_path, "r", encoding="utf-8") as f:
            return json.load(f)

    def _save(self, data: dict) -> None:
        tmp = self.state_path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.replace(tmp, self.state_path)

    def stats(self) -> dict:
        with self._lock:
            d = self._load()
            return {
                "charged_minor": d.get("charged_minor", 0),
                "calls": d.get("calls", 0),
                "record_count": len(d.get("records", {})),
            }

    def execute(
        self,
        amount_minor: int,
        currency: str,
        execution_id: str,
        charge_id: Optional[str] = None,
    ) -> dict:
        with self._lock:
            if self.reject_next_message:
                msg = self.reject_next_message
                self.reject_next_message = None
                raise ProviderRejected(msg)

            data = self._load()
            # Idempotent by execution_id (matches Provider contract)
            if execution_id in data["records"]:
                return data["records"][execution_id]

            prefix = "re_demo_" if charge_id else "pi_demo_"
            receipt = prefix + uuid.uuid4().hex[:10]
            rec = {
                "receipt": receipt,
                "execution_id": execution_id,
                "amount_minor": int(amount_minor),
                "currency": currency.upper(),
                "charge_id": charge_id,
                "ts": datetime.now(timezone.utc).isoformat(),
            }
            data["records"][execution_id] = rec
            data["by_receipt"][receipt] = rec
            data["charged_minor"] = int(data.get("charged_minor", 0)) + int(amount_minor)
            data["calls"] = int(data.get("calls", 0)) + 1
            self._save(data)

            should_drop = self.drop_next_response
            self.drop_next_response = False

        if should_drop:
            raise TimeoutError("Simulated lost provider response after real commit")
        return rec

    def find_by_execution_id(self, execution_id: str):
        with self._lock:
            data = self._load()
            return data["records"].get(execution_id)

    def retrieve(self, receipt: str):
        with self._lock:
            data = self._load()
            return data["by_receipt"].get(receipt)

    def get_payment(self, payment_intent: str) -> dict:
        """Simulated original payment records for Wakeel refund triage."""
        now = time.time()
        presets = {
            "pi_damaged_25": {"id": "pi_damaged_25", "status": "succeeded", "created": now - 5 * 86400, "amount_minor": 2500},
            "pi_mind_35": {"id": "pi_mind_35", "status": "succeeded", "created": now - 4 * 86400, "amount_minor": 3500},
            "pi_dup_120": {"id": "pi_dup_120", "status": "succeeded", "created": now - 3 * 86400, "amount_minor": 12000},
            "pi_late_20": {"id": "pi_late_20", "status": "succeeded", "created": now - 45 * 86400, "amount_minor": 2000},
            "pi_failed_30": {"id": "pi_failed_30", "status": "failed", "created": now - 2 * 86400, "amount_minor": 3000},
        }
        if payment_intent in presets:
            return presets[payment_intent]
        return {
            "id": payment_intent,
            "status": "succeeded",
            "created": now - 2 * 86400,
            "amount_minor": 4000,
        }


class _CustomPaymentProvider:
    """Thin wrapper overriding get_payment() for custom Wakeel tickets."""

    def __init__(self, inner: LocalDemoProvider, payment: dict):
        self._inner = inner
        self._payment = payment

    def get_payment(self, payment_intent: str) -> dict:
        return self._payment

    def __getattr__(self, name: str):
        return getattr(self._inner, name)


class SanadMobileEngine:
    """Facade wrapping the real Sanad + Wakeel stack for mobile & FastAPI."""

    def __init__(self, data_dir: str):
        self.data_dir = os.path.abspath(data_dir)
        os.makedirs(self.data_dir, exist_ok=True)
        self._lock = threading.Lock()
        self._init_files()

    def _init_files(self) -> None:
        self.ledger_path = os.path.join(self.data_dir, "ledger.jsonl")
        self.claims_path = os.path.join(self.data_dir, "claims.db")
        self.pre_auth_path = os.path.join(self.data_dir, "pre_auth.json")
        self.provider_path = os.path.join(self.data_dir, "provider_state.json")
        self.signer_path = os.path.join(self.data_dir, "signer_key.json")

        if not os.path.exists(self.pre_auth_path):
            self._write_pre_auth(DEFAULT_PRE_AUTH)

        self.ledger = ChainedLedger(self.ledger_path)
        self.claims = ClaimStore(self.claims_path)
        self.pre_auth = PreAuthorization(self.ledger, self.pre_auth_path)
        self.provider = LocalDemoProvider(self.provider_path)
        self.gateway = Gateway(self.ledger, self.claims, self.pre_auth, self.provider)
        self.signer = self._load_or_create_signer("mobile_owner")

    def _write_pre_auth(self, doc: dict) -> None:
        with open(self.pre_auth_path, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)

    def _load_or_create_signer(self, default_name: str) -> Signer:
        if os.path.exists(self.signer_path):
            with open(self.signer_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            raw = base64.b64decode(data["private_key_b64"])
            priv = Ed25519PrivateKey.from_private_bytes(raw)
            return Signer(data.get("name", default_name), private_key=priv)

        signer = Signer(default_name)
        raw = signer._private.private_bytes(Encoding.Raw, PrivateFormat.Raw, NoEncryption())
        payload = {
            "name": signer.name,
            "private_key_b64": base64.b64encode(raw).decode("ascii"),
            "public_key_b64": signer.public_key_b64,
        }
        with open(self.signer_path, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2)
        try:
            os.chmod(self.signer_path, 0o600)
        except OSError:
            pass
        return signer

    def _pre_auth_status(self) -> dict:
        doc, current_hash = read_document(self.pre_auth_path)
        sig = self.pre_auth.current_signature()
        if sig is None:
            return {
                "signed": False,
                "untampered": False,
                "status": "UNSIGNED",
                "current_hash": current_hash,
                "signed_hash": None,
                "pre_auth_id": None,
                "approver": None,
                "terms": doc,
                "signed_terms": None,
                "raw_document": open(self.pre_auth_path, "r", encoding="utf-8").read(),
            }
        ok, live_hash = self.pre_auth.verify_untampered(sig)
        return {
            "signed": True,
            "untampered": ok,
            "status": "VALID" if ok else "PRE_AUTH_HASH_MISMATCH",
            "current_hash": live_hash,
            "signed_hash": sig.get("pre_auth_hash"),
            "pre_auth_id": sig.get("pre_auth_id"),
            "approver": sig.get("approver"),
            "signed_ts": sig.get("ts"),
            "terms": doc,
            "signed_terms": sig.get("terms"),
            "raw_document": open(self.pre_auth_path, "r", encoding="utf-8").read(),
        }

    def _pending_approvals(self) -> List[dict]:
        rows = self.ledger.rows()
        pending = []
        for r in rows:
            if r.get("stage") == "approval" and r.get("state") == "GRANTED":
                aid = r.get("approval_id")
                if not aid:
                    continue
                if self._claim_exists(aid):
                    continue
                pending.append({
                    "approval_id": aid,
                    "item": r.get("item", ""),
                    "amount_minor": int(r.get("amount_minor", 0)),
                    "currency": r.get("currency", "USD"),
                    "approver": r.get("approver", ""),
                    "derived_from": r.get("derived_from"),
                    "ts": r.get("ts", ""),
                })
        return list(reversed(pending))

    def _claim_exists(self, approval_id: str) -> bool:
        c = self.claims._conn()
        try:
            row = c.execute(
                "SELECT 1 FROM executions WHERE approval_id=?",
                (approval_id,),
            ).fetchone()
            return row is not None
        finally:
            c.close()

    def _claims_summary(self) -> dict:
        c = self.claims._conn()
        try:
            total = c.execute("SELECT COUNT(*) FROM executions").fetchone()[0]
            unresolved = c.execute(
                "SELECT approval_id, execution_id, status FROM executions "
                "WHERE status IN ('PENDING','UNRESOLVED')"
            ).fetchall()
            return {
                "total": total,
                "unresolved_count": len(unresolved),
                "unresolved": [
                    {"approval_id": a, "execution_id": e, "status": s}
                    for a, e, s in unresolved
                ],
            }
        finally:
            c.close()

    def dashboard(self) -> dict:
        pre = self._pre_auth_status()
        chain = verify_chain(self.ledger)
        cp = verify_checkpoints(self.ledger, {self.signer.name: self.signer.public_key_b64})
        claims = self._claims_summary()
        prov = self.provider.stats()
        spent = self.ledger.spent_today_minor()
        terms = pre.get("signed_terms") or pre["terms"]
        daily_budget = int(terms.get("daily_budget_minor", 20000))
        auto_limit = int(terms.get("auto_limit_minor", 5000))
        currency = terms.get("currency", "USD")
        rows = self.ledger.rows()
        last_events = list(reversed(rows[-5:]))

        return {
            "engine": "sanad-gateway",
            "mode": "local_embedded",
            "python_version": platform.python_version(),
            "data_dir": self.data_dir,
            "ledger_path": self.ledger_path,
            "claims_path": self.claims_path,
            "signer": {
                "name": self.signer.name,
                "public_key_b64": self.signer.public_key_b64,
                "key_storage": "app_internal_file",
            },
            "pre_auth": {
                "status": pre["status"],
                "signed": pre["signed"],
                "untampered": pre["untampered"],
                "pre_auth_id": pre["pre_auth_id"],
                "approver": pre["approver"],
                "signed_hash": pre["signed_hash"],
                "current_hash": pre["current_hash"],
                "auto_limit_minor": auto_limit,
                "daily_budget_minor": daily_budget,
                "currency": currency,
                "blocked_categories": terms.get("blocked_categories", []),
            },
            "budget": {
                "spent_today_minor": spent,
                "daily_budget_minor": daily_budget,
                "remaining_minor": max(0, daily_budget - spent),
                "currency": currency,
            },
            "provider": {
                "name": self.provider.name,
                "charged_minor": prov["charged_minor"],
                "calls": prov["calls"],
                "record_count": prov["record_count"],
                "currency": currency,
            },
            "chain": chain,
            "checkpoints": cp,
            "claims": claims,
            "pending_approvals_count": len(self._pending_approvals()),
            "last_events": last_events,
        }

    def get_ledger(self, limit: int = 100) -> dict:
        rows = self.ledger.rows()
        chain = verify_chain(self.ledger)
        cp = verify_checkpoints(self.ledger, {self.signer.name: self.signer.public_key_b64})
        sliced = list(reversed(rows[-limit:])) if limit > 0 else list(reversed(rows))
        return {
            "total": len(rows),
            "chain": chain,
            "checkpoints": cp,
            "entries": sliced,
            "signer_name": self.signer.name,
        }

    def verify_integrity(self) -> dict:
        chain = verify_chain(self.ledger)
        cp = verify_checkpoints(self.ledger, {self.signer.name: self.signer.public_key_b64})
        return {"chain": chain, "checkpoints": cp}

    def test_tamper_detection_on_copy(self) -> dict:
        """Verifies chain tamper detection on a temporary COPY — never touches real ledger."""
        rows = self.ledger.rows()
        if not rows:
            return {"ok": False, "message": "السجل فارغ — أضف قيداً أولاً."}
        copy_rows = [dict(r) for r in rows]
        idx = len(copy_rows) // 2
        copy_rows[idx]["detail"] = str(copy_rows[idx].get("detail", "")) + " [TAMPERED]"
        result = verify_chain(copy_rows)
        return {
            "ok": True,
            "tampered_index": idx,
            "detected": not result["ok"],
            "verification": result,
        }

    def seal_checkpoint(self) -> dict:
        with self._lock:
            row = seal(self.ledger, self.signer)
        return {"checkpoint": row, "chain": verify_chain(self.ledger)}

    def get_pre_auth(self) -> dict:
        return self._pre_auth_status()

    def update_pre_auth(
        self,
        auto_limit_minor: int,
        daily_budget_minor: int,
        currency: str,
        blocked_categories: List[str],
    ) -> dict:
        with self._lock:
            doc = {
                "auto_limit_minor": int(auto_limit_minor),
                "daily_budget_minor": int(daily_budget_minor),
                "currency": str(currency).upper().strip() or "USD",
                "blocked_categories": [str(c).strip() for c in blocked_categories if str(c).strip()],
            }
            self._write_pre_auth(doc)
        return self._pre_auth_status()

    def sign_pre_auth(self, approver: str = "mobile_owner") -> dict:
        with self._lock:
            who = (approver or "mobile_owner").strip()
            sig = self.pre_auth.sign(approver=who)
        return {"signature": sig, "pre_auth": self._pre_auth_status()}

    def tamper_pre_auth_byte(self) -> dict:
        """Modifies auto_limit_minor by +100 (+1.00) on disk without re-signing."""
        with self._lock:
            doc, _ = read_document(self.pre_auth_path)
            doc["auto_limit_minor"] = int(doc.get("auto_limit_minor", 5000)) + 100
            self._write_pre_auth(doc)
        return self._pre_auth_status()

    def derive_approval(self, item: str, amount_minor: int, currency: str) -> dict:
        with self._lock:
            approval = self.gateway.derive_approval(
                str(item).strip() or "item",
                int(amount_minor),
                str(currency).upper().strip() or "USD",
            )
            if approval is None:
                last = self.ledger.last(stage="approval")
                return {
                    "ok": False,
                    "state": last.get("state") if last else "DENIED",
                    "detail": last.get("detail") if last else "Denied",
                    "approval": None,
                    "entry": last,
                }
            return {
                "ok": True,
                "state": "GRANTED",
                "detail": f"تم اشتقاق الموافقة {approval['approval_id']}",
                "approval": approval,
                "entry": self.ledger.last(stage="approval"),
            }

    def execute_request(
        self,
        item: str,
        amount_minor: int,
        currency: str,
        drop_response: bool = False,
        human_approver: Optional[str] = None,
    ) -> dict:
        with self._lock:
            cur = str(currency).upper().strip() or "USD"
            clean_item = str(item).strip() or "item"
            amt = int(amount_minor)

            if human_approver and str(human_approver).strip():
                approval = self.gateway.grant_human_approval(
                    clean_item, amt, cur, approver=str(human_approver).strip()
                )
            else:
                approval = self.gateway.derive_approval(clean_item, amt, cur)

            if approval is None:
                last = self.ledger.last(stage="approval")
                return {
                    "ok": False,
                    "stage": "approval",
                    "state": last.get("state") if last else "DENIED",
                    "detail": last.get("detail") if last else "PreAuthorization validation failed",
                    "entry": last,
                }

            self.provider.drop_next_response = bool(drop_response)
            try:
                result = self.gateway.execute(approval)
            finally:
                self.provider.drop_next_response = False

            return {
                "ok": result.get("state") == "EXECUTED",
                "stage": result.get("stage"),
                "state": result.get("state"),
                "detail": result.get("detail"),
                "approval": approval,
                "entry": result,
            }

    def execute_existing(
        self,
        approval_id: str,
        item: str,
        amount_minor: int,
        currency: str,
        drop_response: bool = False,
    ) -> dict:
        with self._lock:
            approval = {
                "approval_id": str(approval_id),
                "item": str(item),
                "amount_minor": int(amount_minor),
                "currency": str(currency).upper(),
            }
            self.provider.drop_next_response = bool(drop_response)
            try:
                result = self.gateway.execute(approval)
            finally:
                self.provider.drop_next_response = False
            return {
                "ok": result.get("state") == "EXECUTED",
                "state": result.get("state"),
                "detail": result.get("detail"),
                "entry": result,
            }

    def pending_approvals(self) -> dict:
        return {"pending": self._pending_approvals()}

    def reconcile(self) -> dict:
        with self._lock:
            settled = recover_on_startup(self.ledger, self.claims, self.provider)
        return {
            "settled_count": len(settled),
            "settled": [{"execution_id": e, "status": s} for e, s in settled],
            "claims": self._claims_summary(),
        }

    def wakeel_handle(
        self,
        ticket_id: str,
        text: str,
        amount_minor: int,
        age_days: int,
        charge_status: str = "succeeded",
        currency: str = "USD",
        human_approver: Optional[str] = None,
    ) -> dict:
        with self._lock:
            cur = str(currency).upper().strip() or "USD"
            amt = int(amount_minor)
            payment = {
                "id": f"pi_{ticket_id or uuid.uuid4().hex[:6]}",
                "status": str(charge_status),
                "created": time.time() - max(0, int(age_days)) * 86400,
                "amount_minor": amt,
            }
            wrapped = _CustomPaymentProvider(self.provider, payment)
            agent = RefundAgent(self.gateway, wrapped, refund_window_days=30)
            req = RefundRequest(
                ticket_id=ticket_id or "T-MOBILE",
                customer="customer",
                payment_intent=payment["id"],
                text=str(text),
                amount_minor=amt,
                currency=cur,
            )
            decision, exec_row = agent.handle(
                req,
                human_approver=str(human_approver).strip() if human_approver and str(human_approver).strip() else None,
            )
            return {
                "outcome": decision.outcome,
                "reason": decision.reason,
                "amount_minor": decision.amount_minor,
                "evidence": decision.evidence,
                "execution": exec_row,
            }

    def export_jsonl(self) -> dict:
        if not os.path.exists(self.ledger_path):
            return {"content": "", "lines": 0}
        with open(self.ledger_path, "r", encoding="utf-8") as f:
            content = f.read()
        return {
            "content": content,
            "lines": len([ln for ln in content.splitlines() if ln.strip()]),
        }

    def reset_demo(self, re_sign: bool = True) -> dict:
        with self._lock:
            for name in ("ledger.jsonl", "claims.db", "claims.db-wal", "claims.db-shm", "provider_state.json"):
                path = os.path.join(self.data_dir, name)
                if os.path.exists(path):
                    os.remove(path)
            self._write_pre_auth(DEFAULT_PRE_AUTH)
            self._init_files()
            if re_sign:
                self.pre_auth.sign(approver=self.signer.name)
        return self.dashboard()

    def dispatch(self, action: str, payload: Optional[dict] = None) -> dict:
        p = payload or {}
        if action == "dashboard":
            return self.dashboard()
        if action == "ledger":
            return self.get_ledger(int(p.get("limit", 100)))
        if action == "verify":
            return self.verify_integrity()
        if action == "tamper_test_copy":
            return self.test_tamper_detection_on_copy()
        if action == "seal":
            return self.seal_checkpoint()
        if action == "get_pre_auth":
            return self.get_pre_auth()
        if action == "update_pre_auth":
            return self.update_pre_auth(
                p.get("auto_limit_minor", 5000),
                p.get("daily_budget_minor", 20000),
                p.get("currency", "USD"),
                p.get("blocked_categories", []),
            )
        if action == "sign_pre_auth":
            return self.sign_pre_auth(p.get("approver", self.signer.name))
        if action == "tamper_pre_auth":
            return self.tamper_pre_auth_byte()
        if action == "derive":
            return self.derive_approval(
                p.get("item", "coffee"),
                p.get("amount_minor", 1000),
                p.get("currency", "USD"),
            )
        if action == "execute":
            return self.execute_request(
                p.get("item", "coffee"),
                p.get("amount_minor", 1000),
                p.get("currency", "USD"),
                bool(p.get("drop_response", False)),
                p.get("human_approver"),
            )
        if action == "execute_existing":
            return self.execute_existing(
                p.get("approval_id", ""),
                p.get("item", ""),
                p.get("amount_minor", 0),
                p.get("currency", "USD"),
                bool(p.get("drop_response", False)),
            )
        if action == "pending_approvals":
            return self.pending_approvals()
        if action == "reconcile":
            return self.reconcile()
        if action == "wakeel":
            return self.wakeel_handle(
                p.get("ticket_id", "T-MOBILE"),
                p.get("text", ""),
                p.get("amount_minor", 2500),
                p.get("age_days", 5),
                p.get("charge_status", "succeeded"),
                p.get("currency", "USD"),
                p.get("human_approver"),
            )
        if action == "export_jsonl":
            return self.export_jsonl()
        if action == "reset":
            return self.reset_demo(bool(p.get("re_sign", True)))
        raise ValueError(f"Unknown action: {action}")


# ---------- Module-level singleton for Chaquopy ----------
_engine: Optional[SanadMobileEngine] = None
_engine_lock = threading.Lock()


def init_engine(data_dir: str) -> str:
    global _engine
    with _engine_lock:
        _engine = SanadMobileEngine(data_dir)
        return json.dumps({"ok": True, "data": _engine.dashboard()}, ensure_ascii=False)


def call_engine(action: str, payload_json: str = "{}") -> str:
    global _engine
    if _engine is None:
        return json.dumps({"ok": False, "error": "Engine not initialized"}, ensure_ascii=False)
    try:
        payload = json.loads(payload_json) if payload_json else {}
        data = _engine.dispatch(action, payload)
        return json.dumps({"ok": True, "data": data}, ensure_ascii=False)
    except Exception as exc:
        return json.dumps(
            {"ok": False, "error": f"{type(exc).__name__}: {exc}"},
            ensure_ascii=False,
        )
