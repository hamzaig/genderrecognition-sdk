// A local MCP server over the client: the API's calls as tools for a coding agent or a chat
// app, run on the user's own machine so that tools can read local audio, image and CSV files.
// It speaks JSON-RPC 2.0 as MCP defines it and has no dependencies.
import type { GenderRecognition } from "./client.js";
import { VERSION } from "./version.js";

/** @internal */
export const PROTOCOL_VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05"];

type Args = Record<string, unknown>;
interface Tool {
  name: string;
  description: string;
  inputSchema: { type: "object"; properties: Record<string, object>; required: string[]; additionalProperties: false };
  run: (client: GenderRecognition, args: Args) => Promise<unknown>;
}

const text = (description: string) => ({ type: "string", description });
const FILE = text("Path of a file on this computer.");
const NAME = {
  firstName: text("First (given) name."),
  lastName: text("Last (family) name."),
};
const CAVEAT = "The result is a model estimate, not a fact about a person.";

function string(args: Args, key: string): string {
  const value = args[key];
  if (typeof value !== "string" || !value.trim()) throw new TypeError(`"${key}" is required and must be text.`);
  return value;
}

const fileTool = (name: string, description: string, run: (client: GenderRecognition, file: string) => Promise<unknown>): Tool => ({
  name,
  description: `${description} Uses 5 credits. ${CAVEAT}`,
  inputSchema: { type: "object", properties: { file: FILE }, required: ["file"], additionalProperties: false },
  run: (client, args) => run(client, string(args, "file")),
});

const nameTool = (name: string, description: string, run: (client: GenderRecognition, input: { firstName: string; lastName: string }) => Promise<unknown>): Tool => ({
  name,
  description: `${description} Uses 1 credit. ${CAVEAT}`,
  inputSchema: { type: "object", properties: NAME, required: ["firstName", "lastName"], additionalProperties: false },
  run: (client, args) => run(client, { firstName: string(args, "firstName"), lastName: string(args, "lastName") }),
});

/** @internal */
export const TOOLS: Tool[] = [
  {
    name: "gender_by_name",
    description: `Gender most often associated with a name (Male, Female or Unisex) with a confidence from 0 to 100. Uses 1 credit. ${CAVEAT}`,
    inputSchema: { type: "object", properties: NAME, required: ["firstName"], additionalProperties: false },
    run: (client, args) =>
      client.genderByName({ firstName: string(args, "firstName"), ...(typeof args.lastName === "string" && args.lastName.trim() ? { lastName: args.lastName } : {}) }),
  },
  nameTool("age_by_name", "Typical age, in years, associated with a first and last name.", (client, input) => client.ageByName(input)),
  nameTool("ethnicity_by_name", "Ethnic origin most associated with a first and last name. For totals only: never use it to classify or treat a person.", (client, input) => client.ethnicityByName(input)),
  nameTool("language_by_name", "Language most associated with a first and last name.", (client, input) => client.languageByName(input)),
  {
    name: "gender_by_voice",
    description: `Voice gender from an audio file on this computer or from a public audio URL (give one of the two). model: v1 (default), v2 whole-clip analysis, or v3 speaker-aware analysis for calls. Uses 5 credits, or 10 for v3. ${CAVEAT}`,
    inputSchema: {
      type: "object",
      properties: { file: FILE, url: text("Public http(s) URL of an audio file, instead of a file."), model: { type: "string", enum: ["v1", "v2", "v3"], description: "Only with a file." } },
      required: [],
      additionalProperties: false,
    },
    run: (client, args) => {
      if (typeof args.url === "string" && args.url.trim()) return client.genderByVoiceUrl(args.url);
      return client.genderByVoice(string(args, "file"), typeof args.model === "string" ? { model: args.model as "v1" | "v2" | "v3" } : {});
    },
  },
  fileTool("voice_age", "Estimated age in years from a voice recording.", (client, file) => client.voiceAge(file)),
  fileTool("deepfake_voice_detection", "Whether a voice recording sounds real or synthetic, with a percentage for each. It cannot prove that a recording is authentic.", (client, file) => client.deepfakeVoiceDetection(file)),
  fileTool("speech_emotion", "Predicted emotion in a voice recording, with a percentage for each of eight labels.", (client, file) => client.speechEmotion(file)),
  fileTool("audio_quality", "Quality of a recording: predicted Mean Opinion Score (1 to 5), noise, loudness and seconds of speech.", (client, file) => client.audioQuality(file)),
  {
    name: "speaker_verification",
    description: `Compares two voice recordings on this computer and returns a similarity percentage and whether they pass as the same speaker. It cannot prove identity. Uses 5 credits. ${CAVEAT}`,
    inputSchema: {
      type: "object",
      properties: { reference: text("Path of the known speaker's recording."), candidate: text("Path of the recording to compare.") },
      required: ["reference", "candidate"],
      additionalProperties: false,
    },
    run: (client, args) => client.speakerVerification(string(args, "reference"), string(args, "candidate")),
  },
  fileTool("gender_by_image", "Gender estimate from a photo of a face.", (client, file) => client.genderByImage(file)),
  fileTool("age_by_image", "Age estimate from a photo of a face.", (client, file) => client.ageByImage(file)),
  {
    name: "validate_csv",
    description: "Checks a CSV file of names (firstName and lastName columns) before processing: row count, headers and whether the balance covers it. Uses no credits.",
    inputSchema: { type: "object", properties: { file: FILE }, required: ["file"], additionalProperties: false },
    run: (client, args) => client.validateCsv(string(args, "file")),
  },
  {
    name: "process_csv",
    description: `Adds gender, age, ethnicity and language estimates to every row of a CSV file of names. Uses 1 credit per row, so run validate_csv first and tell the user the cost. ${CAVEAT}`,
    inputSchema: {
      type: "object",
      properties: { file: FILE, responseFormat: { type: "string", enum: ["json", "csv"], description: "json (default) or csv text." } },
      required: ["file"],
      additionalProperties: false,
    },
    run: (client, args) => client.processCsv(string(args, "file"), { responseFormat: args.responseFormat === "csv" ? "csv" : "json" }),
  },
];

const INSTRUCTIONS =
  "Tools for the GenderRecognition.com API. File tools read a path on this computer (audio and CSV up to 10 MB). " +
  "Every call spends credits from the key's balance; each result includes remainingRequests, the balance left. " +
  "Results are model estimates: do not present them as facts about a person, and do not use them for decisions about an individual.";

interface Message {
  jsonrpc?: string;
  id?: string | number | null;
  method?: string;
  params?: { protocolVersion?: unknown; name?: unknown; arguments?: unknown };
}

/**
 * Answers one JSON-RPC message. Returns nothing for a notification.
 * `getClient` is called on the first tool call, so the server starts (and lists its tools)
 * without an API key and reports a missing key as a tool error the user can read.
 * @internal
 */
export function createMcpHandler(getClient: () => GenderRecognition) {
  return async function handle(message: Message): Promise<object | undefined> {
    const { id, method, params } = message ?? {};
    if (id === undefined || id === null) return undefined; // a notification
    const result = (value: object) => ({ jsonrpc: "2.0", id, result: value });
    const error = (code: number, text: string) => ({ jsonrpc: "2.0", id, error: { code, message: text } });

    if (method === "initialize") {
      const asked = typeof params?.protocolVersion === "string" ? params.protocolVersion : "";
      return result({
        protocolVersion: PROTOCOL_VERSIONS.includes(asked) ? asked : PROTOCOL_VERSIONS[0],
        capabilities: { tools: {} },
        serverInfo: { name: "genderrecognition", title: "GenderRecognition.com", version: VERSION },
        instructions: INSTRUCTIONS,
      });
    }
    if (method === "ping") return result({});
    if (method === "tools/list") {
      return result({ tools: TOOLS.map(({ name, description, inputSchema }) => ({ name, description, inputSchema })) });
    }
    if (method === "tools/call") {
      const tool = TOOLS.find((candidate) => candidate.name === params?.name);
      if (!tool) return error(-32602, `Unknown tool: ${String(params?.name)}`);
      try {
        const args = params?.arguments && typeof params.arguments === "object" ? (params.arguments as Args) : {};
        const value = await tool.run(getClient(), args);
        return result({ content: [{ type: "text", text: typeof value === "string" ? value : JSON.stringify(value, null, 2) }] });
      } catch (failure) {
        // The API's own message (bad key, no credits, file too large) is what the user needs to see.
        return result({ content: [{ type: "text", text: failure instanceof Error ? failure.message : String(failure) }], isError: true });
      }
    }
    return error(-32601, `Method not found: ${String(method)}`);
  };
}
