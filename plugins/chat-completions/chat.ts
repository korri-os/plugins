// The Chat Completions turn (Core ADR 0016): the request for a question,
// then the answer text, or the model's tool calls, from the response.
//
// korrid runs the conversation (Core ADR 0121, point 5). This handler only
// builds each request from what korrid hands it: the question, attached
// files, the tools korrid offers and every round of tool calls so far with
// korrid's results. It never reads a file or runs a tool.
import { address, model } from "./address.ts"

interface Response {
  status: number
  ok: boolean
  text: string
}
interface File {
  name: string
  text: string
}
// A tool as korrid declares it; Chat Completions wraps it as a function.
interface Tool {
  name: string
  description: string
  parameters: unknown
}
interface ToolResult {
  id: string
  content: string
}
// One round: the model's message as this handler kept it, and korrid's
// results for its calls.
interface Round {
  message: unknown
  results: ToolResult[]
}
interface AskInput {
  question: string
  // The caller's JSON Schema, when it wants JSON that fits it. korrid
  // checks the answer against it itself; strict mode is the provider's part.
  schema?: unknown
  files?: File[]
  tools?: Tool[]
  rounds?: Round[]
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
interface ToolCalls {
  _tag: "ToolCalls"
  message: unknown
  calls: { id: string; name: string; arguments: unknown }[]
}
interface Message {
  content?: unknown
  tool_calls?: { id?: unknown; function?: { name?: unknown; arguments?: unknown } }[]
}

// A model can take a while to answer; the CLI waits longer than this.
const TIMEOUT_MS = 90_000

// The key is the plugin's `api-key` credential (Core ADR 0117). korrid puts
// its value in place of the name, over HTTPS to this request's host alone.
const AUTHORIZATION = "Bearer {credential:api-key}"

function userContent(input: AskInput): string {
  const files = (input.files ?? []).map((file) => `\n\n--- File: ${file.name} ---\n${file.text}`)
  return input.question + files.join("")
}

function request(input: AskInput): HttpRequests {
  const messages: unknown[] = [{ role: "user", content: userContent(input) }]
  for (const round of input.rounds ?? []) {
    messages.push(round.message)
    for (const result of round.results) {
      messages.push({ role: "tool", tool_call_id: result.id, content: result.content })
    }
  }
  const tools = input.tools ?? []
  return {
    _tag: "HttpRequests",
    requests: [{
      url: `${address.replace(/\/+$/, "")}/v1/chat/completions`,
      method: "POST",
      timeoutMs: TIMEOUT_MS,
      headers: { "content-type": "application/json", authorization: AUTHORIZATION },
      body: JSON.stringify({
        model,
        messages,
        ...(tools.length === 0
          ? {}
          : { tools: tools.map((tool) => ({ type: "function", function: tool })) }),
        ...(input.schema === undefined
          ? {}
          : { response_format: { type: "json_schema", json_schema: { name: "answer", strict: true, schema: input.schema } } }),
      }),
    }],
  }
}

function toolCalls(message: Message): ToolCalls | undefined {
  const calls = message.tool_calls
  if (!Array.isArray(calls) || calls.length === 0) return undefined
  return {
    _tag: "ToolCalls",
    message,
    calls: calls.map((call) => {
      const id = call.id
      const name = call.function?.name
      if (typeof id !== "string" || typeof name !== "string") {
        throw new Error("chat completions tool call has no id or name")
      }
      // The model writes arguments as JSON text. Unreadable text becomes no
      // arguments, and korrid refuses the call with a reason the model reads.
      let parsed: unknown = {}
      try {
        parsed = JSON.parse(typeof call.function?.arguments === "string" ? call.function.arguments : "{}")
      } catch {
        parsed = {}
      }
      return { id, name, arguments: parsed }
    }),
  }
}

export function ask(input: AskInput): HttpRequests | ToolCalls | string {
  const response = input.responses[0]
  if (response === undefined) return request(input)
  // Never put the response text in an error: a server may echo the request.
  if (!response.ok) throw new Error(`chat completions answered HTTP ${response.status}`)
  let reply: { choices?: { message?: Message }[] }
  try {
    reply = JSON.parse(response.text)
  } catch {
    throw new Error("chat completions answer is not JSON")
  }
  const message = reply?.choices?.[0]?.message
  if (message === undefined) throw new Error("chat completions answer has no message")
  const calls = toolCalls(message)
  if (calls !== undefined) return calls
  if (typeof message.content !== "string") throw new Error("chat completions answer has no message content")
  return message.content
}
