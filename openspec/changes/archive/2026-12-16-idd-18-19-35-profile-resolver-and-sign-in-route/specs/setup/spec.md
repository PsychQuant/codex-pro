## ADDED Requirements

### Requirement: Setup reports the sign-in route

`/codex-pro:codex-setup` SHALL report which sign-in route is selected, in a line of its own after the readiness table and outside the table's count of checks needing attention. It SHALL resolve the route with the shared profile resolver, SHALL NOT read or print any API key, and SHALL NOT run `api_key_helper`. When the route is `api-key` it SHALL say that this version has no API-key transport and that producers stop with `auth_unsupported` without falling back. When the profile cannot be parsed it SHALL say that the route cannot be determined and repeat the resolver's message. When an API key is exported in the environment and the route is `chatgpt`, it SHALL say that the exported key does not select the route.

#### Scenario: Default route

- **WHEN** no profile sets `auth`
- **THEN** the report SHALL say the ChatGPT sign-in is in use and the API key route is not selected

#### Scenario: Exported key without a selection

- **WHEN** `OPENAI_API_KEY` is set and no profile sets `auth`
- **THEN** the report SHALL say the exported key does not select the API-key route
- **AND** the key's value SHALL NOT appear in the report
