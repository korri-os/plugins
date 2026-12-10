// `@korri:chat-completions`, a provider plugin for Korri's AI interface
// (Core ADR 0121). It speaks the Chat Completions format
// (`POST /v1/chat/completions`), which reaches OpenAI, Gemini, OpenRouter,
// a local llama.cpp server and the owner's gateway.
//
// The one handler is a pure request/response turn (Core ADR 0016): given a
// question it returns the HTTP request, whose `Authorization` header names
// the plugin's key as `{credential:api-key}` (Core ADR 0117); korrid puts
// the key there and sends the request, and given the response the handler
// returns the answer text. This file never sees the key.
import { ask } from "./chat.ts"

export const name = "chat-completions"
export const title = "Chat Completions"
export const description =
  "Answers questions through a server that speaks the Chat Completions format, with your own key."

export const handlers = { "ai.ask": ask }
