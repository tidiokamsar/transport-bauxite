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
        self.api = Mock()
        self.replies = [json.dumps(self.token), pdf, b""]
        self.connect = Mock()
        for name in ("mail", "rcpt", "data"):
            getattr(self.connect.return_value, name).return_value = (250, b"")

    def submit(self):
        self.api.request.side_effect = self.replies
        return process(self.api, self.row, "sender@example.invalid", self.connect)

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

