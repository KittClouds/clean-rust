# Shell inheritance

| Surface | Source and behavior |
|---|---|
| Window, editor, workspace, Reader and layout | Phoenix source `5d16cb29b64428ed6534463deeace2426c3bb335` |
| R05 and R06 | Identical shell SHA-256 `4a95d569dc4ea9e8c24234a37cacbe24030c5540a6710f3355ed475cb8c92215`. R06 replaces the separately launched analysis bridge. |
| Provider and Library | Existing `LabAction`, queue, `ProviderEvent`, Library cards and artifact preview. R07 adds ORRÆA dispatch and Workbench controls. |
| Research Graph | Existing `build_research_graph_snapshot`, WGPU scene upload and restore. ORRÆA supplies exact endpoints and directed relation kinds. |
| Legacy disabled in R07 provider mode | Kammi Link Library and Board provider calls, chat tool discovery through the old Library gateway, and local staging of artifact proposals in the preview. |
| Legacy still present | Manuscript analysis, inline highlight acquisition, chat history store and parts of the Phoenix shell with their existing behavior. |

The isolated shell branch is `codex/orraenix-r01` in `C:/code land/orraenix-r01`.
