"""Essais SMTP sur socket loopback. Aucun destinataire extérieur."""
import hashlib
import socketserver
import threading
import unittest
from email import policy
from email.parser import BytesParser
import smtplib

from unittest.mock import Mock, patch
from facture_smtp import send, smtp_connection


class Relay(socketserver.StreamRequestHandler):
    def handle(self):
        self.wfile.write(b"220 localhost test\r\n")
        while line := self.rfile.readline():
            verb = line.split(maxsplit=1)[0].strip().upper()
            if verb == b"DATA":
                self.wfile.write(b"354 continue\r\n")
                data = bytearray()
                while part := self.rfile.readline():
                    if part == b".\r\n":
                        break
                    data.extend(part)
                self.server.messages.append(bytes(data))
                if self.server.disconnect:
                    return
            self.wfile.write(b"250 ok\r\n")


class Submission(unittest.TestCase):
    def setUp(self):
        # PDF synthétique d'une page vide avec table de références valide.
        data = bytearray(b"%PDF-1.4\n")
        offsets = []
        for i, obj in enumerate((b"<</Type/Catalog/Pages 2 0 R>>",
                                 b"<</Type/Pages/Count 1/Kids[3 0 R]>>",
                                 b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 100 100]/Resources<<>>>>"), 1):
            offsets.append(len(data))
            data.extend(f"{i} 0 obj\n".encode() + obj + b"\nendobj\n")
        start = len(data)
        data.extend(b"xref\n0 4\n0000000000 65535 f \n")
        for offset in offsets:
            data.extend(f"{offset:010d} 00000 n \n".encode())
        data.extend(f"trailer\n<</Root 1 0 R/Size 4>>\nstartxref\n{start}\n%%EOF\n".encode())
        self.pdf = bytes(data)
        self.server = socketserver.TCPServer(("127.0.0.1", 0), Relay)
        self.server.messages = []
        self.server.disconnect = False
        thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def submit(self, digest=None):
        return send(lambda: smtplib.SMTP(*self.server.server_address, timeout=3),
                    sender="sender@example.invalid", recipient="client@example.invalid",
                    transmission_id="70000000-0000-4000-8000-000000000001",
                    pdf=self.pdf, expected_sha256=digest or hashlib.sha256(self.pdf).hexdigest())

    def test_acceptance_and_exact_attachment(self):
        receipt = self.submit()
        self.assertEqual(receipt.state, "envoyee")
        parsed = BytesParser(policy=policy.default).parsebytes(self.server.messages[0])
        self.assertEqual(parsed["Message-ID"], receipt.message_id)
        self.assertEqual(next(parsed.iter_attachments()).get_payload(decode=True), self.pdf)

    def test_disconnect_after_data_suspends_retry(self):
        self.server.disconnect = True
        receipt = self.submit()
        self.assertEqual(receipt.state, "echec")
        self.assertFalse(receipt.retry_safe)
        self.assertEqual(len(self.server.messages), 1)

    def test_changed_archive_refused_before_submission(self):
        with self.assertRaises(ValueError):
            self.submit("0" * 64)
        self.assertFalse(self.server.messages)


class Safety(unittest.TestCase):
    def setUp(self):
        self.connect = Mock()
        self.client = self.connect.return_value
        self.client.mail.return_value = self.client.rcpt.return_value = (250, b"")

    def submit(self, recipient="client@example.invalid"):
        pdf = b"%PDF-test"
        return send(self.connect, sender="sender@example.invalid", recipient=recipient,
                    transmission_id="70000000-0000-4000-8000-000000000001",
                    pdf=pdf, expected_sha256=hashlib.sha256(pdf).hexdigest())

    def test_invalid_envelope(self):
        for recipient in ("a@x.invalid\r\nBcc:b@x.invalid", "a..b@x.invalid", "a@-x.invalid"):
            with self.assertRaises(ValueError):
                self.submit(recipient)
        self.connect.assert_not_called()

    def test_recipient_rejection(self):
        for code in (450, 550):
            self.client.rcpt.return_value = code, b"private"
            receipt = self.submit()
            self.assertEqual((receipt.state, receipt.retry_safe), ("echec", code == 450))
            self.assertNotIn("private", repr(receipt))
        self.client.data.assert_not_called()

    def test_data_result_survives_close_error(self):
        self.client.close.side_effect = OSError
        for code in (250, 220, 451, 550):
            self.client.data.return_value = code, b""
            receipt = self.submit()
            self.assertEqual(receipt.state, "envoyee" if code == 250 else "echec")
            self.assertEqual(receipt.retry_safe, code == 451)

    @patch("facture_smtp.smtplib.SMTP")
    def test_no_plaintext_fallback(self, smtp):
        smtp.return_value.starttls.side_effect = smtplib.SMTPNotSupportedError
        with self.assertRaises(smtplib.SMTPNotSupportedError):
            smtp_connection("example.invalid", 587, "test", "test")
        smtp.return_value.login.assert_not_called()
        smtp.return_value.close.assert_called_once()


if __name__ == "__main__":
    unittest.main()
