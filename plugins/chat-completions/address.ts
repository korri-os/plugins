// The plugin's settings (Core ADR 0121, first slice): the address of a
// server that speaks Chat Completions and the model it asks. This is a
// placeholder; a device's copy of the folder names the owner's gateway.
// The key is the plugin's `api-key` credential (`korri plugins credential
// set`); it is never part of this file. The address must be HTTPS: korrid
// sends the key only over HTTPS, to this host alone (Core ADR 0117).
export const address = "https://api.openai.com"
export const model = "gpt-4o-mini"
