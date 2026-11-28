/**
 * "Trending today" for Home and Explore (Abel, 3 Nov 2026).
 *
 * Looked up on the web once a day per country and kept in `daily_trends`, so
 * everyone in a country shares one search. Returns `{ items: [{ kind, title,
 * why, idea, image? }] }`.
 *
 * 27 Nov 2026 (Abel): every trend has a picture, like the rows in her Spotify
 * redesign, and the list is never empty. The search runs through OpenRouter
 * (Claude with web search) once its key is set -- the OpenAI credit ran out on
 * 10 Nov and no trend was saved after the 8th. Pictures come from OpenRouter's
 * picture model after the list is answered and are saved into the same row.
 * When today's search finds nothing, the latest saved day is shown instead.
 */

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.47.10";
import { fail, json, preflight } from "../_shared/http.ts";
import { MODELS } from "../_shared/route.ts";
import { recordUsage } from "../_shared/usage.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const OPENAI_KEY = Deno.env.get("OPENAI_API_KEY") ?? "";
const OPENROUTER_KEY = Deno.env.get("OPENROUTER_API_KEY") ?? "";
/** Public, so the app shows the pictures by URL. */
const PICTURE_BUCKET = "samples";

declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void } | undefined;

interface Trend {
  kind: string;
  title: string;
  why: string;
  idea: string;
  /** Its picture's public URL. "" while it is being made or when it failed. */
  image?: string;
  /** When the picture was last tried, and how many times; a failed one is
   *  tried again on a later visit, up to MAX_TRIES. */
  triedAt?: string;
  tries?: number;
  /** Why the last try failed, kept here because the function logs are hard
   *  to reach. */
  pictureError?: string;
}

const MAX_TRIES = 3;
const RETRY_AFTER_MS = 5 * 60_000;

const KINDS = ["Sound", "Format", "Challenge", "Topic"];

function today(zone: string): string {
  try {
    return new Intl.DateTimeFormat("en-CA", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit" })
      .format(new Date());
  } catch {
    return new Date().toISOString().slice(0, 10);
  }
}

/** The model's JSON, read leniently: fenced or not, a list or under `items`. */
function readTrends(text: string): Trend[] {
  const start = text.indexOf("{");
  const end = text.lastIndexOf("}");
  if (start === -1 || end <= start) return [];
  try {
    const parsed = JSON.parse(text.slice(start, end + 1));
    const list = Array.isArray(parsed?.items) ? parsed.items : [];
    return list
      .map((item: Record<string, unknown>) => ({
        kind: KINDS.includes(String(item.kind)) ? String(item.kind) : "Format",
        title: String(item.title ?? "").replace(/\s*\(\[.*$/, "").trim().slice(0, 80),
        why: String(item.why ?? "").replace(/\s*\(\[[^\]]*\]\([^)]*\)\)/g, "").trim().slice(0, 200),
        idea: String(item.idea ?? "").replace(/\s*\(\[[^\]]*\]\([^)]*\)\)/g, "").trim().slice(0, 240),
      }))
      .filter((item: Trend) => item.title && item.why)
      .slice(0, 8);
  } catch {
    return [];
  }
}

function instructions(region: string, zone: string): string {
  return [
    `Today is ${today(zone)}. Search the web for what is trending RIGHT NOW for short-form creators on TikTok, Instagram Reels and YouTube Shorts, for an audience in ${region} (and worldwide where that matters).`,
    "Find 6 things a creator could post about today: trending sounds, video formats, challenges and topics people are making videos about. Only things that are current this week; nothing from earlier years.",
    'JSON only, no other text: {"items":[{"kind":"Sound|Format|Challenge|Topic","title":"short name, under 6 words","why":"one plain sentence on why it is moving now","idea":"one plain sentence on a video a creator could make with it"}]}',
    "No links, no citations, no markdown.",
  ].join("\n");
}

type OnUsage = (model: string, usage: unknown, searches: number) => Promise<void>;

/** Claude with OpenRouter's web search. */
async function lookUpOpenRouter(region: string, zone: string, onUsage: OnUsage): Promise<Trend[]> {
  const response = await fetch("https://openrouter.ai/api/v1/chat/completions", {
    method: "POST",
    headers: { Authorization: `Bearer ${OPENROUTER_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODELS.think,
      plugins: [{ id: "web", max_results: 8 }],
      messages: [
        { role: "system", content: instructions(region, zone) },
        { role: "user", content: "What is trending for creators today?" },
      ],
    }),
    signal: AbortSignal.timeout(90_000),
  });
  if (!response.ok) {
    console.error("trends openrouter", response.status, (await response.text().catch(() => "")).slice(0, 300));
    return [];
  }
  const body = await response.json();
  await onUsage(MODELS.think, body.usage, 1).catch(() => {});
  return readTrends(String(body.choices?.[0]?.message?.content ?? ""));
}

async function lookUp(region: string, zone: string, onUsage: OnUsage): Promise<Trend[]> {
  if (OPENROUTER_KEY) {
    const found = await lookUpOpenRouter(region, zone, onUsage).catch((error) => {
      console.error("trends openrouter", error instanceof Error ? error.message : error);
      return [] as Trend[];
    });
    if (found.length > 0) return found;
  }
  if (!OPENAI_KEY) return [];
  const response = await fetch("https://api.openai.com/v1/responses", {
    method: "POST",
    headers: { Authorization: `Bearer ${OPENAI_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: MODELS.web,
      reasoning: { effort: "low" },
      tools: [{ type: "web_search", user_location: { type: "approximate", country: region, timezone: zone } }],
      tool_choice: "required",
      instructions: instructions(region, zone),
      input: "What is trending for creators today?",
    }),
  });
  if (!response.ok) {
    console.error("trends", response.status, (await response.text().catch(() => "")).slice(0, 300));
    return [];
  }
  const body = await response.json();
  let text = "";
  let searches = 0;
  for (const item of body.output ?? []) {
    if (item.type === "web_search_call") searches += 1;
    if (item.type === "message") {
      for (const part of item.content ?? []) if (part.type === "output_text") text += part.text;
    }
  }
  await onUsage(MODELS.web, body.usage, searches).catch(() => {});
  return readTrends(text);
}

/** The two ways a trend's picture is asked for: the full one first, then a
 *  plainer one that names only the kind of video, for when the first is
 *  refused (a game, a brand, a song in the title). */
function picturePrompts(trend: Trend): string[] {
  const rules = "No words, letters, logos or watermarks. Any people are clearly adults, and no real celebrities.";
  return [
    [
      "A square cover picture for a short vertical video, shown as a small thumbnail in a list.",
      `The trend: ${trend.title}. ${trend.why}`,
      `The video: ${trend.idea}`,
      "Make it look like a real frame from that video: one clear subject, strong light and colour, easy to read at a small size.",
      "If the trend names a game, film, brand, song or person, show the feeling of it instead, without their characters, logos or likeness.",
      rules,
    ].join("\n"),
    [
      `A square, colourful, cinematic still for a short social video in the "${trend.kind}" style: ${trend.idea}`,
      "One clear subject, strong light, easy to read as a small thumbnail.",
      rules,
    ].join("\n"),
  ];
}

/** One try at a picture. Returns its public URL, or throws with the reason. */
async function pictureOnce(prompt: string, path: string, admin: SupabaseClient): Promise<string> {
  const response = await fetch("https://openrouter.ai/api/v1/chat/completions", {
    method: "POST",
    headers: { Authorization: `Bearer ${OPENROUTER_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: Deno.env.get("OPENROUTER_IMAGE_MODEL") ?? "google/gemini-nano-banana-2.1",
      modalities: ["image", "text"],
      image_config: { aspect_ratio: "1:1" },
      messages: [{ role: "user", content: prompt }],
    }),
    signal: AbortSignal.timeout(60_000),
  });
  const body = await response.json().catch(() => null);
  const url: string | undefined = body?.choices?.[0]?.message?.images?.[0]?.image_url?.url;
  if (!response.ok || !url || !url.includes(",")) {
    const said = body?.error?.message ?? body?.choices?.[0]?.message?.content ?? body?.choices?.[0]?.finish_reason ?? "";
    throw new Error(`${response.status} ${String(said).slice(0, 140)}`);
  }
  const bytes = Uint8Array.from(atob(url.split(",")[1]!), (ch) => ch.charCodeAt(0));
  const { error } = await admin.storage.from(PICTURE_BUCKET).upload(path, bytes, { contentType: "image/png", upsert: true });
  if (error) throw new Error(`upload: ${error.message}`);
  return admin.storage.from(PICTURE_BUCKET).getPublicUrl(path).data.publicUrl;
}

/** One square picture for a trend, as a frame of the video it suggests,
 *  kept in public storage: the full prompt, then the plainer one. */
async function picture(trend: Trend, path: string, admin: SupabaseClient): Promise<{ url: string; error?: string }> {
  if (!OPENROUTER_KEY) return { url: "", error: "no OpenRouter key" };
  let last = "";
  for (const prompt of picturePrompts(trend)) {
    try {
      return { url: await pictureOnce(prompt, path, admin) };
    } catch (error) {
      last = error instanceof Error ? error.message : String(error);
      console.error("trends picture", trend.title, last);
    }
  }
  return { url: "", error: last.slice(0, 160) };
}

/** Whether a trend still needs its picture made now: never tried, or failed
 *  a while ago and not yet tried MAX_TRIES times. */
function needsPicture(item: Trend, now: number): boolean {
  if (item.image) return false;
  if (item.image === undefined || !item.triedAt) return true;
  return (item.tries ?? 1) < MAX_TRIES && now - Date.parse(item.triedAt) > RETRY_AFTER_MS;
}

/** Makes the pictures a saved day is missing and writes them into its row.
 *  The items are first marked as tried now, so a second visitor does not
 *  start the same pictures again. */
async function addPictures(admin: SupabaseClient, day: string, region: string, items: Trend[]): Promise<void> {
  const now = Date.now();
  const missing = items.map((item, index) => ({ item, index })).filter(({ item }) => needsPicture(item, now));
  if (missing.length === 0) return;
  const stamp = new Date(now).toISOString();
  const marked = items.map((item, index) =>
    missing.some((m) => m.index === index)
      ? { ...item, image: "", triedAt: stamp, tries: (item.tries ?? 0) + 1 }
      : { ...item, image: item.image ?? "" }
  );
  await admin.from("daily_trends").update({ items: marked }).eq("day", day).eq("region", region);
  const made = await Promise.all(missing.map(({ item, index }) =>
    picture(item, `trends/${day}-${region}-${index}-${crypto.randomUUID().slice(0, 8)}.png`, admin)
      .catch((error) => ({ url: "", error: String(error).slice(0, 160) }))
  ));
  const { data: fresh } = await admin.from("daily_trends").select("items").eq("day", day).eq("region", region).maybeSingle();
  const current = (fresh?.items as Trend[] | null) ?? marked;
  missing.forEach(({ index }, n) => {
    const result = made[n];
    if (!current[index] || !result) return;
    current[index] = result.url
      ? { ...current[index], image: result.url, pictureError: undefined }
      : { ...current[index], pictureError: result.error };
  });
  await admin.from("daily_trends").update({ items: current }).eq("day", day).eq("region", region);
}

/** Runs after the answer has gone back, so nobody waits on the pictures. */
function inBackground(work: Promise<unknown>): void {
  const guarded = work.catch((error) => console.error("trends background", error instanceof Error ? error.message : error));
  if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(guarded);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return preflight();
  try {
    const asUser = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: request.headers.get("Authorization") ?? "" } },
    });
    const { data: auth } = await asUser.auth.getUser();
    if (!auth.user) return json({ error: "Sign in first." }, 401);

    const body = await request.json().catch(() => ({})) as { region?: string; timezone?: string };
    const region = typeof body.region === "string" && /^[A-Z]{2}$/.test(body.region) ? body.region : "US";
    const zone = typeof body.timezone === "string" && body.timezone.length < 64 ? body.timezone : "UTC";
    const day = today(zone);

    const admin = createClient(SUPABASE_URL, SERVICE_KEY);
    const { data: cached } = await admin.from("daily_trends").select("items").eq("day", day).eq("region", region).maybeSingle();
    if (Array.isArray(cached?.items) && cached.items.length > 0) {
      inBackground(addPictures(admin, day, region, cached.items as Trend[]));
      return json({ items: cached.items });
    }

    const items = await lookUp(region, zone, async (model, usage, searches) => {
      // OpenRouter answers in chat-completions counts, OpenAI's Responses in its own.
      const used = usage as {
        input_tokens?: number; output_tokens?: number; input_tokens_details?: { cached_tokens?: number };
        prompt_tokens?: number; completion_tokens?: number;
      } | null;
      await recordUsage(admin, {
        userId: auth.user!.id,
        kind: "trends",
        model,
        usage: used
          ? {
            prompt_tokens: used.prompt_tokens ?? used.input_tokens,
            completion_tokens: used.completion_tokens ?? used.output_tokens,
            prompt_tokens_details: { cached_tokens: used.input_tokens_details?.cached_tokens ?? 0 },
          }
          : null,
        searches,
      });
    });
    if (items.length > 0) {
      await admin.from("daily_trends").upsert({ day, region, items }, { onConflict: "day,region", ignoreDuplicates: true });
      inBackground(addPictures(admin, day, region, items));
      return json({ items });
    }

    // Nothing found today: the latest day saved for this country, then for
    // anywhere, so "Trending today" is never empty (Abel, 27 Nov 2026).
    for (const scoped of [true, false]) {
      const all = admin.from("daily_trends").select("day, region, items");
      const { data: latest } = await (scoped ? all.eq("region", region) : all)
        .order("day", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (Array.isArray(latest?.items) && latest.items.length > 0) {
        inBackground(addPictures(admin, latest.day, latest.region, latest.items as Trend[]));
        return json({ items: latest.items });
      }
    }
    return json({ items: [] });
  } catch (error) {
    return fail(error);
  }
});
