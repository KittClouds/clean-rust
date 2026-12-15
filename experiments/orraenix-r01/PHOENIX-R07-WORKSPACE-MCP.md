# Workspace MCP

Launch `orraenix-workspace serve <trusted-host-config>` under a trusted local host. Use newline JSON-RPC over stdio. The server supports initialize, ping, tools/list and tools/call. The host configuration supplies the principal and allowed domains. Read and write membership also come from ORRÆA. The fixture gives the external scientist and Phoenix separate host configurations and validates their shared revision state.

The pinned Phoenix source contains native workspace agent-control requests for workspace lists, exact note reads, block listing and edits. That UI bridge is inherited. The separate ORRÆNIX stdio interface exposes canonical ORRÆA resources, so existing local-filesystem workspace operations retain their meanings.

No remote connector is configured. Stdio is a trust boundary only when an authorized host controls launch configuration and process pipes. A Windows user with direct access to the database and configuration can operate at the host level.
