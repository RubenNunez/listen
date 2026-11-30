# MCP connection display language

The MCP connection section has an explicit display-language choice: System default, Deutsch, or English. It is stored only in this installation's `mcpInterfaceLanguage` preference (`system`, `de`, or `en`). New installations use `system`: German locales get German connection labels, other locales retain the English fallback. An explicit choice overrides that locale for this section and its connection editor only. It does not change the operating-system language, topic language, model prompts, server data, or tool permissions.

Tool headings use the existing `MCPTool.displayName`: the server's `title`, then `annotations.title`, then its technical name. Titles and descriptions remain literal server-provided data. Listen does not guess a translation from a provider-specific tool name, call a model to translate it, or use a title as an execution identity.

Opening an existing connection refreshes its catalogue through the existing read-only `discover` adapter. This loads friendly names even when the permission was saved before display metadata existed. It neither saves configuration nor invokes a tool. A response is applied only if the server address, protocol revision, entered token and token-removal choice still match its request. Editing those fields clears the displayed catalogue. Unreachable connections retain their saved permissions and technical names.

Raw server tool names and editable local capability IDs remain under Technical details. The same original tool name, permission bindings, required-argument controls, confirmation toggle and save/remove callbacks carry out every edit. Language changes never add or remove a grant. The normal UI describes the permission toggle's scope explicitly, including that it applies to all of that tool's targets.

The pure `MCPConnectionCopyTests` verify locale/explicit-preference behavior, singular/plural counts and preservation of technical argument names. Existing display-name tests cover the metadata precedence. Native compilation, German/English layout, accessibility and live discovery of actual server titles require separate UI acceptance; pure tests do not establish those results.
