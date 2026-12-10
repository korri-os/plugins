// Offline checks of @korri:chat-completions (check.nix). No request leaves
// the machine: the handler only builds a request and reads a response.
import { describe, expect, test } from "bun:test"
import * as plugin from "./plugin"
import { ask } from "./chat"

const reply = (status: number, text: string) => ({ status, ok: status >= 200 && status < 300, text })

describe("ai.ask", () => {
  test("a question becomes one Chat Completions POST to the address", () => {
    const turn = ask({ question: "What is 2 + 2?", responses: [] })
    if (typeof turn === "string" || turn._tag !== "HttpRequests") throw new Error("expected a request")
    expect(turn._tag).toBe("HttpRequests")
    expect(turn.requests).toHaveLength(1)
    const [request] = turn.requests
    expect(request.url).toBe("https://api.openai.com/v1/chat/completions")
    expect(request.method).toBe("POST")
    // The key is named, never held: korrid puts the credential in (Core ADR 0117).
    expect(request.headers).toEqual({
      "content-type": "application/json",
      authorization: "Bearer {credential:api-key}",
    })
    expect(JSON.parse(request.body)).toEqual({
      model: "gpt-4o-mini",
      messages: [{ role: "user", content: "What is 2 + 2?" }],
    })
  })

  test("a schema goes out as a strict json_schema response_format", () => {
    const schema = { type: "object", properties: { city: { type: "string" } }, required: ["city"], additionalProperties: false }
    const turn = ask({ question: "Where?", schema, responses: [] })
    if (typeof turn === "string" || turn._tag !== "HttpRequests") throw new Error("expected a request")
    expect(JSON.parse(turn.requests[0].body).response_format).toEqual({
      type: "json_schema",
      json_schema: { name: "answer", strict: true, schema },
    })
  })

  test("the answer is the first choice's message content", () => {
    const text = JSON.stringify({ choices: [{ index: 0, message: { role: "assistant", content: "Four." } }] })
    expect(ask({ question: "q", responses: [reply(200, text)] })).toBe("Four.")
  })

  test("a failed or unreadable answer throws without its text", () => {
    expect(() => ask({ question: "q", responses: [reply(401, "secret echo")] })).toThrow(
      "chat completions answered HTTP 401",
    )
    expect(() => ask({ question: "q", responses: [reply(200, "not json")] })).toThrow("not JSON")
    expect(() => ask({ question: "q", responses: [reply(200, "{}")] })).toThrow("no message")
    const empty = JSON.stringify({ choices: [{ message: { role: "assistant", content: null } }] })
    expect(() => ask({ question: "q", responses: [reply(200, empty)] })).toThrow("no message content")
  })

  test("attached files follow the question in the user message", () => {
    const turn = ask({ question: "What is set?", files: [{ name: "a.cfg", text: "x=1" }], responses: [] })
    if (typeof turn === "string" || turn._tag !== "HttpRequests") throw new Error("expected a request")
    expect(JSON.parse(turn.requests[0].body).messages).toEqual([
      { role: "user", content: "What is set?\n\n--- File: a.cfg ---\nx=1" },
    ])
  })

  const tool = { name: "read_file", description: "Read a file.", parameters: { type: "object" } }
  const assistant = {
    role: "assistant",
    content: null,
    tool_calls: [{ id: "call_1", type: "function", function: { name: "read_file", arguments: '{"path":"/s/a"}' } }],
  }

  test("tools go out as functions; the model's tool calls go back to korrid", () => {
    const turn = ask({ question: "q", tools: [tool], responses: [] })
    if (typeof turn === "string" || turn._tag !== "HttpRequests") throw new Error("expected a request")
    expect(JSON.parse(turn.requests[0].body).tools).toEqual([{ type: "function", function: tool }])
    const calls = ask({ question: "q", tools: [tool], responses: [reply(200, JSON.stringify({ choices: [{ message: assistant }] }))] })
    expect(calls).toEqual({
      _tag: "ToolCalls",
      message: assistant,
      calls: [{ id: "call_1", name: "read_file", arguments: { path: "/s/a" } }],
    })
  })

  test("each round adds the model's message and korrid's results", () => {
    const turn = ask({
      question: "q",
      tools: [tool],
      rounds: [{ message: assistant, results: [{ id: "call_1", content: "SLOT" }] }],
      responses: [],
    })
    if (typeof turn === "string" || turn._tag !== "HttpRequests") throw new Error("expected a request")
    expect(JSON.parse(turn.requests[0].body).messages).toEqual([
      { role: "user", content: "q" },
      assistant,
      { role: "tool", tool_call_id: "call_1", content: "SLOT" },
    ])
  })

  test("the plugin declares no hosts and no credential host (Core ADR 0117)", () => {
    expect("hosts" in plugin).toBe(false)
    expect("credentialHost" in plugin).toBe(false)
    expect(Object.keys(plugin.handlers)).toEqual(["ai.ask"])
  })
})
