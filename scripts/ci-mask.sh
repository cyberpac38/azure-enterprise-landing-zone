#!/usr/bin/env bash
# Filter for CI logs in this public repository: masks GUIDs and long base64 data-source IDs.
sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<guid>/g; s/\[id=[A-Za-z0-9+\/=]{40,}\]/[id=<masked>]/g'
