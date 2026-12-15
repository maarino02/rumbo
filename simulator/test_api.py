import unittest
from unittest.mock import patch

from api import ApiError, Config, SimulatorError, SupabaseApi, to_api_error


def api_at(url: str) -> SupabaseApi:
    return SupabaseApi(Config(url, "publishable", "secret"))


class LocalOnlyTest(unittest.TestCase):
    def test_accepts_the_local_stack(self):
        api_at("http://127.0.0.1:54321")
        api_at("http://localhost:54321")

    def test_rejects_any_other_host(self):
        for url in (
            "https://project.supabase.co",
            "http://localhost.example.com",
            "http://127.0.0.1@example.com",
        ):
            with self.subTest(url=url), self.assertRaises(SimulatorError):
                api_at(url)


class RequestTest(unittest.TestCase):
    def setUp(self):
        patcher = patch("api.urlopen")
        self.urlopen = patcher.start()
        self.addCleanup(patcher.stop)
        self.response = self.urlopen.return_value.__enter__.return_value
        self.response.read.return_value = b""
        self.api = api_at("http://127.0.0.1:54321")

    def sent(self):
        return self.urlopen.call_args.args[0]

    def test_only_creating_accounts_uses_the_secret_key(self):
        self.api.create_user("a@rumbo.test", "password", "A")
        self.assertEqual(self.sent().get_header("Apikey"), "secret")

        self.api.stop_sharing("jwt", "event-1")
        self.assertEqual(self.sent().get_header("Apikey"), "publishable")
        self.assertEqual(self.sent().get_header("Authorization"), "Bearer jwt")

    def test_an_existing_account_is_not_an_error(self):
        self.urlopen.side_effect = ApiError(422, "email_exists", "")
        self.api.create_user("a@rumbo.test", "password", "A")

        self.urlopen.side_effect = ApiError(422, "weak_password", "")
        with self.assertRaises(ApiError):
            self.api.create_user("a@rumbo.test", "password", "A")


class ErrorCodeTest(unittest.TestCase):
    def test_reads_the_code_of_each_service(self):
        for body, code in (
            ('{"code": 422, "error_code": "email_exists"}', "email_exists"),
            ('{"code": "P0002", "message": "Invalid invitation code"}', "P0002"),
            ('{"error": "cannot_share"}', "cannot_share"),
            ("Bad gateway", None),
            ("[]", None),
        ):
            with self.subTest(body=body):
                self.assertEqual(to_api_error(400, body).code, code)


if __name__ == "__main__":
    unittest.main()
