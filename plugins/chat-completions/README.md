# Chat Completions

`@korri:chat-completions` answers a typed question through any server that
speaks the Chat Completions format (`POST /v1/chat/completions`): OpenAI,
Gemini, OpenRouter, a local llama.cpp server or an AI gateway. It is the
first provider plugin of Korri's AI interface (Core ADR 0121): text in,
text out, no files and no tools. With an answer schema
(`korri ai ask --schema FILE`), the request asks for strict
`response_format: json_schema`, and korrid checks the answer against the
schema itself.

The plugin performs no effects. Its `ai.ask` handler returns the request;
korrid sends it with the plugin's key as `Authorization: Bearer` and calls
the handler again with the response, which returns the answer text.

## Settings

`address.ts` holds the server's address (HTTPS) and the model. The file in
this repository is a placeholder (`https://api.openai.com`, `gpt-4o-mini`);
edit the device's copy of the folder for your own server. korrid sends the
key only over HTTPS to the address's host.

## Use

```sh
nix run <korri>#korri-plugin-dev -- plugins/chat-completions --install @korri --host <device>
printf '%s' "$KEY" | korri plugins credential set @korri:chat-completions --credential-stdin
korri ai ask "What is the capital of France?"
```
