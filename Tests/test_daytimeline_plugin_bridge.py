import importlib.util
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


SERVER_PATH = (
    Path(__file__).resolve().parents[1]
    / "plugin-source"
    / "daytimeline"
    / "mcp"
    / "daytimeline_server.py"
)


def load_server_module():
    spec = importlib.util.spec_from_file_location("daytimeline_server", SERVER_PATH)
    module = importlib.util.module_from_spec(spec)
    original_stdin = sys.stdin
    try:
        sys.stdin = io.StringIO("")
        spec.loader.exec_module(module)
    finally:
        sys.stdin = original_stdin
    return module


class DayTimelinePluginBridgeTests(unittest.TestCase):
    def test_record_id_cannot_overwrite_request_correlation_id(self):
        server = load_server_module()
        request_id = "76dc31e5-01dd-4409-9051-648c4f075d7d"
        record_id = "df86d6c9-9443-4374-b91e-eb440f8c99cc"

        body = server.build_request_body(
            "update",
            {"id": record_id, "kind": "actual", "categoryName": "Connect"},
            request_id=request_id,
        )

        self.assertEqual(body["id"], request_id)
        self.assertEqual(body["itemID"], record_id)
        self.assertNotEqual(body["id"], body["itemID"])

    def test_running_app_response_does_not_open_another_window(self):
        server = load_server_module()
        request_id = "76dc31e5-01dd-4409-9051-648c4f075d7d"

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            server.REQUESTS = root / "requests"
            server.RESPONSES = root / "responses"
            server.RESPONSES.mkdir(parents=True)
            response = server.RESPONSES / f"{request_id}.json"
            response.write_text(
                '{"id":"' + request_id + '","success":true,"items":[]}',
                encoding="utf-8",
            )

            with patch.object(server.uuid, "uuid4", return_value=request_id), patch.object(
                server.subprocess, "run"
            ) as run:
                result = server.call_app("list", kind="memo")

        self.assertTrue(result["success"])
        run.assert_not_called()

    def test_unresponsive_app_is_launched_hidden_once_without_command_url(self):
        server = load_server_module()
        request_id = "76dc31e5-01dd-4409-9051-648c4f075d7d"

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            server.REQUESTS = root / "requests"
            server.RESPONSES = root / "responses"
            server.GRACE_PERIOD_SECONDS = 0

            def launch_and_respond(arguments, **kwargs):
                server.RESPONSES.mkdir(parents=True, exist_ok=True)
                (server.RESPONSES / f"{request_id}.json").write_text(
                    '{"id":"' + request_id + '","success":true,"items":[]}',
                    encoding="utf-8",
                )
                return type("Completed", (), {"returncode": 0})()

            with patch.object(server.uuid, "uuid4", return_value=request_id), patch.object(
                server.subprocess, "run", side_effect=launch_and_respond
            ) as run:
                result = server.call_app("list", kind="memo")

        self.assertTrue(result["success"])
        run.assert_called_once_with(
            ["/usr/bin/open", "-gj", "-b", "com.JenniferJi.DayTimeline"],
            check=False,
            capture_output=True,
        )

    def test_series_cutoff_maps_to_app_command_without_rewriting_series_id(self):
        server = load_server_module()

        with patch.object(
            server,
            "call_app",
            return_value={"success": True, "items": []},
        ) as call_app:
            server.dispatch(
                "end_plan_series_from",
                {
                    "seriesID": "00000000-0000-0000-0000-000000000006",
                    "cutoffDate": "2026-11-14T00:00:00Z",
                },
            )

        call_app.assert_called_once_with(
            "endPlanSeriesFrom",
            seriesID="00000000-0000-0000-0000-000000000006",
            cutoffDate="2026-11-14T00:00:00Z",
        )


if __name__ == "__main__":
    unittest.main()
