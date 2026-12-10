// `@korri:chat-completions`, a provider plugin for Korri's AI interface
// (Core ADR 0121, first slice). It speaks the Chat Completions format
// (`POST /v1/chat/completions`), which reaches OpenAI, Gemini, OpenRouter,
// a local llama.cpp server and the owner's gateway.
//
// The one handler is a pure request/response turn (Core ADR 0016): given a
// question it returns the HTTP request, korrid sends it with the plugin's
// key as `Authorization: Bearer`, and given the response it returns the
// answer text. This file never sees the key.
import { address } from "./address.ts"
import { ask } from "./chat.ts"

export const name = "chat-completions"
export const title = "Chat Completions"
export const description =
  "Answers questions through a server that speaks the Chat Completions format, with your own key."

// The sandbox has no URL parser: the host is what follows `https://`.
const host = /^https:\/\/([a-z0-9.-]+)(\/|$)/.exec(address)?.[1] ?? ""
export const hosts = [host]
export const credentialHost = host

export const handlers = { "ai.ask": ask }
