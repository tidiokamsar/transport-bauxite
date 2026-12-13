import hashlib
import json
import unittest
from unittest.mock import Mock, patch
from uuid import uuid4

from facture_worker import Backend, main, process


class Queue(unittest.TestCase):
    def setUp(self):
        doc = str(uuid4())
        pdf = b"%PDF-fixture"
        self.token = str(uuid4())
        self.row = dict(id=str(uuid4()), document_id=doc, destinataire="test@example.invalid",
                        chemin=f"document/{doc}/original-{uuid4()}.pdf",
                        sha256=hashlib.sha256(pdf).hexdigest())
        self.row["facture_id"] = str(uuid4())
        self.approved = {self.row["facture_id"]: self.row["destinataire"]}
        self.api = Mock()
        self.replies = [json.dumps(self.token), pdf, b""]
        self.connect = Mock()
        for name in ("mail", "rcpt", "data"):
            getattr(self.connect.return_value, name).return_value = (250, b"")

    def submit(self):
        self.api.request.side_effect = self.replies
        return process(self.api, self.row, "sender@example.invalid", self.connect, self.approved)

    def test_other_invoice(self):
        self.row["facture_id"] = str(uuid4())
        self.assertFalse(self.submit())
        self.assertEqual(self.api.request.call_args.args[1]["p_statut"], "failed")
        self.assertEqual(self.api.request.call_count, 2)
        self.connect.assert_not_called()

    def test_changed_address(self):
        self.row["destinataire"] = "another@example.invalid"
        self.assertFalse(self.submit())
        self.assertEqual(self.api.request.call_count, 2)
        self.connect.assert_not_called()

    def test_null_claim(self):
        self.replies[0] = "null"
        self.assertFalse(self.submit())
        self.api.request.assert_called_once()
        self.connect.assert_not_called()

    @patch("facture_worker.Backend")
    def test_requires_approval_and_skips_reserved_rows(self, backend):
        env = dict(FACTURE_SMTP_ENABLED="1", SUPABASE_URL="https://example.invalid",
                   SUPABASE_SERVICE_ROLE_KEY="fixture", SMTP_HOST="example.invalid",
                   SMTP_PORT="465", SMTP_USER="fixture", SMTP_PASS="fixture",
                   SMTP_ADMIN_EMAIL="sender@example.invalid")
        with self.assertRaises(KeyError):
            main(env)
        env["FACTURE_SMTP_RECIPIENTS"] = "{}"
        with self.assertRaises(ValueError):
            main(env)
        backend.assert_not_called()
        env["FACTURE_SMTP_RECIPIENTS"] = json.dumps(self.approved)
        backend.return_value.request.return_value = "[]"
        self.assertEqual(main(env), 0)
        self.assertIn("&tentative=is.null&", backend.return_value.request.call_args.args[0])

    def test_disabled(self):
        self.assertEqual(main({}), 0)

    def test_success(self):
        self.assertTrue(self.submit())
        claim, fetch, record = self.api.request.call_args_list
        self.assertTrue(claim.args[0].endswith("reserver_transmission_facture"))
        self.assertEqual(fetch.args[0], "/storage/v1/object/authenticated/pieces/" + self.row["chemin"])
        self.assertEqual(record.args[1]["p_tentative"], self.token)
        self.assertEqual(record.args[1]["p_statut"], "sent")

    def test_path_escape(self):
        self.row["chemin"] = "../private"
        self.assertFalse(self.submit())
        self.assertEqual(self.api.request.call_count, 2)
        self.connect.assert_not_called()

    def test_wrong_hash(self):
        self.row["sha256"] = "0" * 64
        self.assertFalse(self.submit())
        self.connect.assert_not_called()

    def test_claim_conflict(self):
        self.replies[0] = RuntimeError()
        with self.assertRaises(RuntimeError):
            self.submit()
        self.connect.assert_not_called()

    def test_lost_record(self):
        self.replies[-1] = TimeoutError()
        with self.assertRaises(TimeoutError):
            self.submit()
        self.connect.assert_called_once()

    def test_ambiguous_submission(self):
        self.connect.return_value.data.side_effect = TimeoutError()
        self.assertFalse(self.submit())
        self.assertFalse(self.api.request.call_args.args[1]["p_reprise_autorisee"])

    @patch("facture_worker.HTTPSConnection")
    def test_redirect_refused(self, https):
        https.return_value.getresponse.return_value.status = 302
        with self.assertRaises(RuntimeError):
            Backend("https://example.invalid", "fixture").request("/rest/v1/")
        https.assert_called_once()

