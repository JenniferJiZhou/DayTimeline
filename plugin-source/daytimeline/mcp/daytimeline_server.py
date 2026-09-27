#!/usr/bin/env python3
import json, os, subprocess, sys, time, uuid
from pathlib import Path

ROOT = Path.home() / "Library" / "Application Support" / "DayTimelineCommandBridge"
REQUESTS, RESPONSES = ROOT / "requests", ROOT / "responses"
GRACE_PERIOD_SECONDS = 1.25
RESPONSE_TIMEOUT_SECONDS = 12

def build_request_body(command, payload, request_id):
    normalized = {k: v for k, v in payload.items() if v is not None}
    if "id" in normalized:
        normalized["itemID"] = normalized.pop("id")
    return {"id": request_id, "command": command, **normalized}

def take_response(response):
    if not response.exists():
        return None
    value = json.loads(response.read_text(encoding="utf-8"))
    response.unlink(missing_ok=True)
    return value

def wait_for_response(response, deadline):
    while time.monotonic() < deadline:
        value = take_response(response)
        if value is not None:
            return value
        time.sleep(0.08)
    return take_response(response)

def call_app(command, **payload):
    request_id = str(uuid.uuid4())
    body = build_request_body(command, payload, request_id)
    REQUESTS.mkdir(parents=True, exist_ok=True, mode=0o700)
    RESPONSES.mkdir(parents=True, exist_ok=True, mode=0o700)
    temp, target = REQUESTS / (request_id + ".tmp"), REQUESTS / (request_id + ".json")
    temp.write_text(json.dumps(body, separators=(",", ":")), encoding="utf-8")
    os.replace(temp, target)
    response = RESPONSES / (request_id + ".json")
    started_at = time.monotonic()
    value = wait_for_response(response, started_at + GRACE_PERIOD_SECONDS)
    if value is not None:
        return value
    subprocess.run(
        ["/usr/bin/open", "-gj", "-b", "com.JenniferJi.DayTimeline"],
        check=False,
        capture_output=True,
    )
    value = wait_for_response(response, started_at + RESPONSE_TIMEOUT_SECONDS)
    if value is not None:
        return value
    raise RuntimeError("DayTimeline did not respond. Open the Mac app once and try again.")

KINDS = ["plan", "actual", "ddl", "personalTask", "memo"]
CATEGORY_DOMAINS = ["life", "deadline"]
COMMON = {"type":"object","properties":{
  "kind":{"type":"string","enum":KINDS},"id":{"type":"string"},"title":{"type":"string"},
  "start":{"type":"string","description":"ISO-8601 start"},"end":{"type":"string","description":"ISO-8601 end"},
  "due":{"type":"string","description":"ISO-8601 due/target date"},"categoryName":{"type":"string"},
  "note":{"type":"string"},"taskKind":{"type":"string","enum":["project","flower","growth","lookingForward"]},
  "isAllDay":{"type":"boolean","description":"For Plan only. Normalize the event to whole local calendar days; end is exclusive."},
  "targetDate":{"type":"string","description":"Memo target date as ISO-8601."},
  "targetTime":{"type":"string","description":"Memo target time as ISO-8601; used with targetDate."},
  "rangeStartDate":{"type":"string","description":"Memo optional range start date as ISO-8601."},
  "rangeStartTime":{"type":"string","description":"Memo optional range start time as ISO-8601; used with rangeStartDate."},
  "remindAt":{"type":"string","description":"Memo reminder instant as ISO-8601."},
  "isHighImportance":{"type":"boolean","description":"Whether a Memo is high importance."},
  "isCompleted":{"type":"boolean","description":"Whether a Memo is completed."}}}
TOOLS = [
 {"name":"list_items","description":"List DayTimeline records. Omit kind for all.","inputSchema":{"type":"object","properties":{"kind":{"type":"string","enum":KINDS}}},"annotations":{"readOnlyHint":True}},
 {"name":"create_item","description":"Create a Plan, Actual, DDL, Personal Task, or Memo.","inputSchema":dict(COMMON, required=["kind","title"])},
 {"name":"update_item","description":"Update a DayTimeline record by stable ID.","inputSchema":dict(COMMON, required=["kind","id"])},
 {"name":"prepare_delete","description":"Preview a record and obtain a five-minute deletion confirmation token.","inputSchema":{"type":"object","properties":{"kind":{"type":"string","enum":KINDS},"id":{"type":"string"}},"required":["kind","id"]},"annotations":{"readOnlyHint":True}},
 {"name":"confirm_delete","description":"Delete the exact record approved by prepare_delete.","inputSchema":{"type":"object","properties":{"kind":{"type":"string","enum":KINDS},"id":{"type":"string"},"confirmationToken":{"type":"string"}},"required":["kind","id","confirmationToken"]},"annotations":{"destructiveHint":True}},
 {"name":"list_categories","description":"List active Life/Study and legacy DDL categories. Omit domain to list both.","inputSchema":{"type":"object","properties":{"domain":{"type":"string","enum":CATEGORY_DOMAINS},"includeArchived":{"type":"boolean"}}},"annotations":{"readOnlyHint":True}},
 {"name":"create_category","description":"Create a Life/Study or legacy DDL category.","inputSchema":{"type":"object","properties":{"domain":{"type":"string","enum":CATEGORY_DOMAINS},"name":{"type":"string"},"symbolName":{"type":"string"},"colorName":{"type":"string"},"parentCategoryID":{"type":"string"},"sortOrder":{"type":"integer"},"isGroup":{"type":"boolean"},"isTaskCategory":{"type":"boolean"}},"required":["domain","name"]}},
 {"name":"update_category","description":"Update a category by stable ID. Set clearParent to move it to the top level.","inputSchema":{"type":"object","properties":{"domain":{"type":"string","enum":CATEGORY_DOMAINS},"id":{"type":"string"},"name":{"type":"string"},"symbolName":{"type":"string"},"colorName":{"type":"string"},"parentCategoryID":{"type":"string"},"clearParent":{"type":"boolean"},"sortOrder":{"type":"integer"},"isGroup":{"type":"boolean"},"isTaskCategory":{"type":"boolean"}},"required":["domain","id"]}},
 {"name":"prepare_delete_category","description":"Preview a category archive and obtain a five-minute confirmation token. Categories with active children are protected.","inputSchema":{"type":"object","properties":{"domain":{"type":"string","enum":CATEGORY_DOMAINS},"id":{"type":"string"}},"required":["domain","id"]},"annotations":{"readOnlyHint":True}},
 {"name":"confirm_delete_category","description":"Archive the exact category approved by prepare_delete_category without deleting referenced records.","inputSchema":{"type":"object","properties":{"domain":{"type":"string","enum":CATEGORY_DOMAINS},"id":{"type":"string"},"confirmationToken":{"type":"string"}},"required":["domain","id","confirmationToken"]},"annotations":{"destructiveHint":True}},
 {"name":"list_plan_occurrences","description":"List generated Plan occurrences in an ISO-8601 half-open date range; optionally filter by seriesID.","inputSchema":{"type":"object","properties":{"rangeStart":{"type":"string"},"rangeEnd":{"type":"string"},"seriesID":{"type":"string"}},"required":["rangeStart","rangeEnd"]},"annotations":{"readOnlyHint":True}},
 {"name":"prepare_delete_plan_occurrence","description":"Preview exclusion of one generated occurrence without deleting its repeating series.","inputSchema":{"type":"object","properties":{"seriesID":{"type":"string"},"occurrenceStart":{"type":"string"}},"required":["seriesID","occurrenceStart"]},"annotations":{"readOnlyHint":True}},
 {"name":"confirm_delete_plan_occurrence","description":"Exclude the exact Plan occurrence approved by prepare_delete_plan_occurrence.","inputSchema":{"type":"object","properties":{"seriesID":{"type":"string"},"occurrenceStart":{"type":"string"},"confirmationToken":{"type":"string"}},"required":["seriesID","occurrenceStart","confirmationToken"]},"annotations":{"destructiveHint":True}},
 {"name":"end_plan_series_from","description":"End a repeating Plan series from an ISO-8601 cutoff date. Occurrences before the cutoff remain; the cutoff and all later occurrences are no longer generated.","inputSchema":{"type":"object","properties":{"seriesID":{"type":"string"},"cutoffDate":{"type":"string","description":"ISO-8601 cutoff instant; occurrences starting at or after it are omitted."}},"required":["seriesID","cutoffDate"]},"annotations":{"destructiveHint":True}},
 {"name":"get_focus","description":"Get the latest shared focus timer.","inputSchema":{"type":"object","properties":{}},"annotations":{"readOnlyHint":True}},
 {"name":"start_focus","description":"Start one shared focus timer. Omit countdownSeconds for a stopwatch.","inputSchema":{"type":"object","properties":{"title":{"type":"string"},"countdownSeconds":{"type":"number","minimum":1}},"required":["title"]}},
 {"name":"pause_focus","description":"Pause the active shared focus timer.","inputSchema":{"type":"object","properties":{}}},
 {"name":"resume_focus","description":"Resume the paused shared focus timer.","inputSchema":{"type":"object","properties":{}}},
 {"name":"finish_focus","description":"Finish the active shared focus timer.","inputSchema":{"type":"object","properties":{}}}
]

def internalize_arguments(args):
    value = dict(args)
    if "domain" in value:
        value["categoryDomain"] = value.pop("domain")
    if value.get("kind") == "memo":
        value["kind"] = "tinyTask"
    return value

def publicize_result(result):
    for item in result.get("items", []):
        if item.get("kind") == "tinyTask":
            item["kind"] = "memo"
    return result

def dispatch(name, args):
    mapping={"list_items":"list","create_item":"create","update_item":"update","prepare_delete":"prepareDelete","confirm_delete":"confirmDelete","list_categories":"listCategories","create_category":"createCategory","update_category":"updateCategory","prepare_delete_category":"prepareDeleteCategory","confirm_delete_category":"confirmDeleteCategory","list_plan_occurrences":"listPlanOccurrences","prepare_delete_plan_occurrence":"prepareDeletePlanOccurrence","confirm_delete_plan_occurrence":"confirmDeletePlanOccurrence","end_plan_series_from":"endPlanSeriesFrom","get_focus":"getFocus","start_focus":"startFocus","pause_focus":"pauseFocus","resume_focus":"resumeFocus","finish_focus":"finishFocus"}
    result=publicize_result(call_app(mapping[name], **internalize_arguments(args)))
    return {"content":[{"type":"text","text":json.dumps(result,ensure_ascii=False,indent=2)}],"isError":not result.get("success",False)}

def reply(request_id, result=None, error=None):
    value={"jsonrpc":"2.0","id":request_id}
    if error: value["error"]={"code":-32603,"message":str(error)}
    else: value["result"]=result
    print(json.dumps(value,separators=(",",":")),flush=True)

for line in sys.stdin:
    try:
        msg=json.loads(line); method=msg.get("method"); request_id=msg.get("id")
        if method=="initialize": reply(request_id,{"protocolVersion":"2025-06-18","capabilities":{"tools":{}},"serverInfo":{"name":"daytimeline","version":"0.1.0"}})
        elif method=="tools/list": reply(request_id,{"tools":TOOLS})
        elif method=="tools/call": reply(request_id,dispatch(msg["params"]["name"],msg["params"].get("arguments",{})))
        elif method=="ping": reply(request_id,{})
        elif request_id is not None: reply(request_id,error="Method not found")
    except Exception as exc:
        if 'request_id' in locals() and request_id is not None: reply(request_id,error=exc)
