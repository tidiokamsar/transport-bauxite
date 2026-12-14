import unittest
from unittest.mock import patch

from facture_smtp_check import check


class Readiness(unittest.TestCase):
    def setUp(self):
        self.env = dict(SMTP_HOST="smtp.example.invalid", SMTP_PORT="587", SMTP_USER="test",
                        SMTP_PASS="test-secret", SMTP_ADMIN_EMAIL="sender@example.invalid")

    @patch("facture_smtp_check.smtp_connection")
    def test_config_only_is_offline(self, connect):
        self.assertEqual(check(self.env)[0], 0)
        connect.assert_not_called()

    @patch("facture_smtp_check.smtp_connection")
    def test_invalid_config_redacts_values(self, connect):
        for key, value in (("SMTP_PORT", "test-secret"), ("SMTP_PASS", ""),
                           ("SMTP_ADMIN_EMAIL", "test-secret"), ("SMTP_HOST", "test-secret/xyz")):
            code, msg = check(dict(self.env, **{key: value}), True)
            self.assertEqual(code, 2)
            self.assertNotIn("test-secret", msg)
        connect.assert_not_called()

    @patch("facture_smtp_check.smtp_connection")
    def test_authenticated_session_no_envelope(self, connect):
        connect.return_value.noop.return_value = 250, b"ok"
        self.assertEqual(check(self.env, True)[0], 0)
        self.assertEqual([item[0] for item in connect.return_value.method_calls], ["noop", "close"])

    @patch("facture_smtp_check.smtp_connection", side_effect=OSError("test-secret"))
    def test_relay_failure_redacts(self, connect):
        code, msg = check(self.env, True)
        self.assertEqual(code, 1)
        self.assertNotIn("test-secret", msg)

