"""Export the local R03 MCP tool names and full advertised schemas."""

import json
from pathlib import Path
import sys

from workbench import PREFIX, Workbench


def main():
    if len(sys.argv) != 5:
        raise SystemExit("usage: export_tool_inventory.py R03_EXE R03_CONFIG R02_EXE R02_CONFIG")
    r03_exe, r03_config, r02_exe, r02_config = map(Path, sys.argv[1:])
    adapter = Workbench(r03_exe, r03_config, legacy_worker=r02_exe, legacy_config=r02_config)
    tools = []
    for name in sorted(adapter.tools):
        item = adapter.tools[name]
        tools.append({
            "name": name.removeprefix(PREFIX),
            "description": item["description"],
            "inputSchema": item["inputSchema"],
            "annotations": item.get("annotations", {}),
        })
    print(json.dumps({
        "schema": "orraenix.r03.tool-inventory/v1",
        "status": "LOCAL_SCHEMA_EXPORT",
        "preserved_r02_tool_count": 36,
        "r03_tool_count": len(tools),
        "tool_count_includes_unavailable_instruments": ["lexical_lookup", "numerical_search", "ner_extract"],
        "tools": tools,
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
