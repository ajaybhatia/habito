// Edge Function: estimate-food
// Estimates nutrition for a homemade or unlisted dish via Gemini using a server-side GEMINI_API_KEY.
// Requires a valid authenticated user JWT; accepts no user identifier in the request body.

import { createClient } from "jsr:@supabase/supabase-js@2";

const JSON_HEADERS = { "Content-Type": "application/json" };
const MAX_QUERY_LENGTH = 160;
const MIN_QUERY_LENGTH = 2;
const DEFAULT_GEMINI_MODEL = "gemini-2.5-flash";

interface FoodEstimateResponse {
  name: string;
  servingName: string;
  servingGrams: number;
  kcal: number;
  protein: number;
  carbs: number;
  fat: number;
  fiber: number;
  note: string | null;
}

function jsonResponse(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: JSON_HEADERS,
  });
}

function extractBearerToken(req: Request): string | null {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return null;
  const parts = authHeader.split(" ");
  if (parts.length !== 2 || parts[0].toLowerCase() !== "bearer") return null;
  const token = parts[1].trim();
  return token.length > 0 ? token : null;
}

function hasControlCharacters(value: string): boolean {
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code < 0x20 || code === 0x7f) return true;
  }
  return false;
}

function clampFinite(value: unknown, min: number, max: number): number | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  if (value < min || value > max) return null;
  return Math.round(value * 10) / 10;
}

function sanitizeEstimate(raw: unknown): FoodEstimateResponse | null {
  if (!raw || typeof raw !== "object") return null;
  const obj = raw as Record<string, unknown>;

  const name = typeof obj.name === "string" ? obj.name.trim().slice(0, 120) : "";
  const servingName = typeof obj.servingName === "string" ? obj.servingName.trim().slice(0, 40) : "";
  if (name.length === 0 || servingName.length === 0) return null;

  const servingGrams = clampFinite(obj.servingGrams, 1, 5000);
  const kcal = clampFinite(obj.kcal, 0, 5000);
  const protein = clampFinite(obj.protein, 0, 1000);
  const carbs = clampFinite(obj.carbs, 0, 1000);
  const fat = clampFinite(obj.fat, 0, 1000);
  const fiber = clampFinite(obj.fiber ?? 0, 0, 1000);

  if (
    servingGrams === null ||
    kcal === null ||
    protein === null ||
    carbs === null ||
    fat === null ||
    fiber === null
  ) {
    return null;
  }

  const rawNote = typeof obj.note === "string" ? obj.note.trim() : "";
  const note = rawNote.length > 0 ? rawNote.slice(0, 200) : null;

  return { name, servingName, servingGrams, kcal, protein, carbs, fat, fiber, note };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const token = extractBearerToken(req);
  if (!token) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const geminiApiKey = Deno.env.get("GEMINI_API_KEY");
  const geminiModel = Deno.env.get("GEMINI_MODEL")?.trim() || DEFAULT_GEMINI_MODEL;

  if (!supabaseUrl || !supabaseAnonKey) {
    return jsonResponse({ error: "Internal server error" }, 500);
  }
  if (!geminiApiKey) {
    return jsonResponse({ error: "AI estimation is not configured" }, 503);
  }

  let query = "";
  try {
    const body = (await req.json()) as Record<string, unknown>;
    query = typeof body?.query === "string" ? body.query.trim() : "";
  } catch {
    return jsonResponse({ error: "Invalid request body" }, 400);
  }

  if (query.length < MIN_QUERY_LENGTH || query.length > MAX_QUERY_LENGTH || hasControlCharacters(query)) {
    return jsonResponse({ error: "Query must be between 2 and 160 characters" }, 400);
  }

  try {
    const callerClient = createClient(supabaseUrl, supabaseAnonKey, {
      auth: { autoRefreshToken: false, persistSession: false },
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const { data: userData, error: userError } = await callerClient.auth.getUser(token);
    if (userError || !userData?.user?.id) {
      return jsonResponse({ error: "Unauthorized" }, 401);
    }

    const prompt = [
      "Estimate typical home-style nutrition for the following food description (especially Indian dishes when applicable).",
      "Return ONLY valid JSON with these exact keys:",
      '{"name": string, "servingName": string, "servingGrams": number, "kcal": number, "protein": number, "carbs": number, "fat": number, "fiber": number, "note": string}',
      "All macro values are grams for ONE serving of size servingGrams. Keep note under 120 characters.",
      `Food: ${query}`,
    ].join("\n");

    const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(geminiModel)}:generateContent`;
    const geminiResponse = await fetch(endpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": geminiApiKey,
      },
      body: JSON.stringify({
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: {
          temperature: 0.2,
          responseMimeType: "application/json",
        },
      }),
    });

    if (geminiResponse.status === 429) {
      return jsonResponse({ error: "Rate limit exceeded" }, 429);
    }
    if (!geminiResponse.ok) {
      return jsonResponse({ error: "Estimation unavailable" }, 502);
    }

    const payload = (await geminiResponse.json()) as {
      candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }>;
    };
    const text = payload.candidates?.[0]?.content?.parts?.[0]?.text;
    if (typeof text !== "string" || text.trim().length === 0) {
      return jsonResponse({ error: "Invalid estimation response" }, 502);
    }

    let parsed: unknown;
    try {
      parsed = JSON.parse(text);
    } catch {
      return jsonResponse({ error: "Invalid estimation response" }, 502);
    }

    const estimate = sanitizeEstimate(parsed);
    if (!estimate) {
      return jsonResponse({ error: "Invalid estimation response" }, 502);
    }

    return jsonResponse(estimate as unknown as Record<string, unknown>, 200);
  } catch {
    return jsonResponse({ error: "Internal server error" }, 500);
  }
});
