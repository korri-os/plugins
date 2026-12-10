# Chat Completions

`@korri:chat-completions` answers a typed question through any server that
speaks the Chat Completions format (`POST /v1/chat/completions`): OpenAI,
Gemini, OpenRouter, a local llama.cpp server or an AI gateway. It is the
first provider plugin of Korri's AI interface (Core ADR 0121). The
question may carry attached files (`korri ai ask --file PATH`), which go in
the user message, and tools (`korri ai ask --game GAME_ID`), which go out as
Chat Completions `tools`. When the model answers with `tool_calls`, the
handler hands them to korrid; korrid runs each one under its own checks and
calls the handler again with every round so far. With an answer schema
(`korri ai ask --schema FILE`), the request asks for strict
`response_format: json_schema`, and korrid checks the answer against the
schema itself.

The plugin performs no effects. Its `ai.ask` handler returns the request
with the header `Authorization: Bearer {credential:api-key}`; korrid puts
the plugin's `api-key` credential in its place, sends the request and calls
the handler again with the response, which returns the answer text (Core
ADR 0117).

## Settings

`address.ts` holds the server's address (HTTPS) and the model. The file in
this repository is a placeholder (`https://api.openai.com`, `gpt-4o-mini`);
edit the device's copy of the folder for your own server. korrid sends the
key only over HTTPS to the address's host.

## Use

```sh
nix run <korri>#korri-plugin-dev -- plugins/chat-completions --install @korri --host <device>
printf '%s' "$KEY" | korri plugins credential set @korri:chat-completions api-key --credential-stdin
korri ai ask "What is the capital of France?"
```
