import json
import subprocess
import sys
import unittest
from pathlib import Path


SERVER = Path(__file__).parents[1] / "plugin-source" / "daytimeline" / "mcp" / "daytimeline_server.py"


class DayTimelinePluginSchemaTests(unittest.TestCase):
    def test_tools_publish_memo_and_all_day_without_tiny_task(self):
        requests = "\n".join(
            [
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize"}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
                "",
            ]
        )
        result = subprocess.run(
            [sys.executable, str(SERVER)],
            input=requests,
            text=True,
            capture_output=True,
            check=True,
        )
        responses = [json.loads(line) for line in result.stdout.splitlines()]
        tools = responses[1]["result"]["tools"]
        create_tool = next(tool for tool in tools if tool["name"] == "create_item")
        properties = create_tool["inputSchema"]["properties"]
        kinds = properties["kind"]["enum"]

        self.assertIn("memo", kinds)
        self.assertNotIn("tinyTask", kinds)
        self.assertIn("isAllDay", properties)
        self.assertIn("targetDate", properties)
        self.assertIn("targetTime", properties)
        self.assertIn("rangeStartDate", properties)
        self.assertIn("rangeStartTime", properties)
        self.assertIn("remindAt", properties)
        self.assertIn("isHighImportance", properties)
        self.assertIn("isCompleted", properties)

    def test_tools_publish_complete_category_management(self):
        tools = self._tools()
        names = {tool["name"] for tool in tools}

        self.assertTrue(
            {
                "list_categories",
                "create_category",
                "update_category",
                "prepare_delete_category",
                "confirm_delete_category",
            }.issubset(names)
        )

        create = next(tool for tool in tools if tool["name"] == "create_category")
        properties = create["inputSchema"]["properties"]
        self.assertEqual(properties["domain"]["enum"], ["life", "deadline"])
        for field in (
            "name",
            "symbolName",
            "colorName",
            "parentCategoryID",
            "sortOrder",
            "isGroup",
            "isTaskCategory",
        ):
            self.assertIn(field, properties)

    def test_tools_publish_single_plan_occurrence_management(self):
        tools = self._tools()
        names = {tool["name"] for tool in tools}

        self.assertTrue(
            {
                "list_plan_occurrences",
                "prepare_delete_plan_occurrence",
                "confirm_delete_plan_occurrence",
            }.issubset(names)
        )

        listing = next(tool for tool in tools if tool["name"] == "list_plan_occurrences")
        self.assertEqual(
            set(listing["inputSchema"]["required"]),
            {"rangeStart", "rangeEnd"},
        )
        deletion = next(
            tool for tool in tools if tool["name"] == "prepare_delete_plan_occurrence"
        )
        self.assertEqual(
            set(deletion["inputSchema"]["required"]),
            {"seriesID", "occurrenceStart"},
        )

    def test_tools_publish_plan_series_cutoff(self):
        tools = self._tools()
        cutoff = next(tool for tool in tools if tool["name"] == "end_plan_series_from")

        self.assertEqual(
            set(cutoff["inputSchema"]["required"]),
            {"seriesID", "cutoffDate"},
        )
        self.assertTrue(cutoff["annotations"]["destructiveHint"])

    def _tools(self):
        requests = "\n".join(
            [
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize"}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
                "",
            ]
        )
        result = subprocess.run(
            [sys.executable, str(SERVER)],
            input=requests,
            text=True,
            capture_output=True,
            check=True,
        )
        responses = [json.loads(line) for line in result.stdout.splitlines()]
        return responses[1]["result"]["tools"]


if __name__ == "__main__":
    unittest.main()
