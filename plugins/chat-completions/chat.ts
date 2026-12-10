// The Chat Completions turn (Core ADR 0016): the request for a question,
// then the answer text from the response.
import { address, model } from "./address.ts"

interface Response {
  status: number
  ok: boolean
  text: string
}
interface AskInput {
  question: string
  // The caller's JSON Schema, when it wants JSON that fits it. korrid
  // checks the answer against it itself; strict mode is the provider's part.
  schema?: unknown
  responses: Response[]
}
interface HttpRequests {
  _tag: "HttpRequests"
  requests: {
    url: string
    method: "POST"
    timeoutMs: number
    headers: Record<string, string>
    body: string
  }[]
}

// A model can take a while to answer; the CLI waits longer than this.
const TIMEOUT_MS = 90_000

export function ask(input: AskInput): HttpRequests | string {
  const response = input.responses[0]
  if (response === undefined) {
    return {
      _tag: "HttpRequests",
      requests: [{
        url: `${address.replace(/\/+$/, "")}/v1/chat/completions`,
        method: "POST",
        timeoutMs: TIMEOUT_MS,
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          model,
          messages: [{ role: "user", content: input.question }],
          ...(input.schema === undefined
            ? {}
            : { response_format: { type: "json_schema", json_schema: { name: "answer", strict: true, schema: input.schema } } }),
        }),
      }],
    }
  }
  // Never put the response text in an error: a server may echo the request.
  if (!response.ok) throw new Error(`chat completions answered HTTP ${response.status}`)
  let reply: { choices?: { message?: { content?: unknown } }[] }
  try {
    reply = JSON.parse(response.text)
  } catch {
    throw new Error("chat completions answer is not JSON")
  }
  const content = reply?.choices?.[0]?.message?.content
  if (typeof content !== "string") throw new Error("chat completions answer has no message content")
  return content
}

