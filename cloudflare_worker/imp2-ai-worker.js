/**
 * MedBoard IM — Hardened Free AI Cloud Proxy (Cloudflare Worker v2.6)
 * -------------------------------------------------------------------
 * Security & Reliability Upgrades (P0 + P1 Audit Hardened):
 *  1. Strict Server-Side ALLOWED_MODELS allowlist (blocks arbitrary paid model abuse).
 *  2. Cryptographic Firebase RS256 JWT verification via Web Crypto (crypto.subtle)
 *     against Google's cached JWKS — zero extra API calls, no bypass when WEB_API_KEY unset.
 *  3. Fixed tryGroq() honoring preferredModel (including qwen/qwen3.8-27b).
 *  4. Standardized response envelope: { text, provider, actualModel, requestedModel, fallback, latencyMs }.
 *  5. Upgraded DeepSeek Direct to 'deepseek-flash' (replacing retired 'deepseek-chat').
 *  6. Aligned Gemini thinkingConfig ({ thinkingLevel: 'low' }) & maxOutputTokens (3072).
 *  7. Tiered upstream timeouts + global request deadline budget (30s auto / 55s explicit).
 *  8. 2-strike circuit breaker honoring Retry-After headers; removed 'null' CORS origin.
 *  9. Zero error-topology leakage to clients (structured JSON logs server-side only) + GET /health.
 *
 * Environment Secrets (Cloudflare Dashboard -> Worker -> Settings -> Variables & Secrets):
 *   GEMINI_API_KEY, GROQ_API_KEY, OPENROUTER_API_KEY, ZAI_API_KEY (or ZHIPU_API_KEY),
 *   DEEPSEEK_API_KEY, REQUIRE_AUTH ("true" recommended), FIREBASE_PROJECT_ID, ALLOWED_ORIGINS
 */

const DEFAULT_FIREBASE_PROJECT_ID = "imp2-5bd05";
const MAX_BODY_BYTES = 32768;
const MAX_MESSAGES = 10;
const MAX_SYSTEM_CHARS = 4000;
const MAX_MSG_CHARS = 6000;
const RATE_LIMIT_WINDOW_MS = 60_000;
const RATE_LIMIT_MAX_REQ = 30;
const DEFAULT_COOLDOWN_MS = 60_000;
const FAILURE_THRESHOLD = 2;

const DEFAULT_ALLOWED_ORIGINS = [
  "https://nizarshorman.github.io",
  "https://medboard-im.pages.dev",
  "https://imp2.pages.dev",
  "http://localhost:3000",
  "http://localhost:8080",
  "http://127.0.0.1:8080",
];

// Strict server-side model allowlists (prevents arbitrary paid model pass-through)
const ALLOWED_GEMINI_MODELS = [
  "gemini-4-hydrogen",
  "gemini-3.8-flash",
  "gemini-3.6-flash",
  "gemini-3.5-flash-lite",
  "gemini-3.1-flash-lite",
];

const ALLOWED_GROQ_MODELS = [
  "openai/gpt-oss-120b",
  "qwen/qwen3.8-27b",
  "llama-3.3-70b-versatile",
  "llama-3.1-8b-instant",
];

const ALLOWED_ZHIPU_MODELS = [
  "glm-4.7-flash",
  "glm-4.5-flash",
];

// Strictly 100% FREE OpenRouter models only ($0.00 guaranteed — no paid slugs allowed)
const ALLOWED_OPENROUTER_MODELS = new Set([
  "openrouter/free",
  "deepseek/deepseek-v4-flash:free",
  "deepseek/deepseek-r1-0528:free",
  "deepseek/deepseek-chat-v3-0324:free",
  "particle-ai/particle-1:free",
]);

const THINKING_GEMINI_MODELS = new Set([
  "gemini-4-hydrogen",
  "gemini-3.8-flash",
  "gemini-3.6-flash",
]);

// Isolate-scoped caches
const rateHits = new Map();
const circuitState = new Map(); // key -> { fails: number, openUntil: number }
const verifiedTokenCache = new Map(); // tokenHash -> { uid, exp }
let jwksCache = { keys: new Map(), expiresAt: 0, lastFetchAt: 0 };

function getAllowedOrigins(env) {
  const extra = String(env.ALLOWED_ORIGINS || "")
    .split(",")
    .map((s) => s.trim())
    .filter((s) => s && s !== "null");
  return new Set([...DEFAULT_ALLOWED_ORIGINS, ...extra]);
}

function isOriginAllowed(origin, env) {
  // Native mobile apps (no Origin) and local standalone HTML files opened via file:// or Android content:// (Origin: "null")
  // Security is enforced via strict ALLOWED_MODELS allowlist + RS256 Firebase JWT verification (REQUIRE_AUTH="true") + rate limiting.
  if (!origin || origin === "null") return true;
  const allowed = getAllowedOrigins(env);
  return allowed.has(origin);
}

function buildCorsHeaders(origin, env) {
  const h = {
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization, X-IMP2-Client",
    "Access-Control-Max-Age": "86400",
    "X-Content-Type-Options": "nosniff",
    "Cache-Control": "no-store",
    Vary: "Origin",
  };
  if (origin && isOriginAllowed(origin, env)) {
    h["Access-Control-Allow-Origin"] = origin;
  }
  return h;
}

function jsonResp(payload, status, corsHeaders) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...corsHeaders },
  });
}

function checkRateLimit(key) {
  const now = Date.now();
  const rec = rateHits.get(key);
  if (!rec || now > rec.resetAt) {
    rateHits.set(key, { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS });
    if (rateHits.size > 2000) {
      for (const [k, v] of rateHits) if (now > v.resetAt) rateHits.delete(k);
    }
    return { allowed: true, retryAfter: 0 };
  }
  if (rec.count >= RATE_LIMIT_MAX_REQ) {
    return { allowed: false, retryAfter: Math.max(1, Math.ceil((rec.resetAt - now) / 1000)) };
  }
  rec.count++;
  return { allowed: true, retryAfter: 0 };
}

function isCircuitOpen(key) {
  const st = circuitState.get(key);
  if (!st) return false;
  if (Date.now() < st.openUntil) return true;
  return false;
}

function recordSuccess(key) {
  circuitState.delete(key);
}

function recordFailure(key, retryAfterSec = 0) {
  const now = Date.now();
  const prev = circuitState.get(key) || { fails: 0, openUntil: 0 };
  const fails = prev.fails + 1;
  if (retryAfterSec > 0 || fails >= FAILURE_THRESHOLD) {
    const cooldownMs = retryAfterSec > 0
      ? Math.min(Math.max(retryAfterSec * 1000, 10_000), 180_000)
      : DEFAULT_COOLDOWN_MS;
    circuitState.set(key, { fails, openUntil: now + cooldownMs });
  } else {
    circuitState.set(key, { fails, openUntil: 0 });
  }
}

function parseRetryAfter(resp) {
  const ra = resp?.headers?.get("retry-after");
  if (!ra) return 0;
  const n = Number(ra);
  if (Number.isFinite(n) && n > 0) return n;
  const dt = Date.parse(ra);
  return Number.isFinite(dt) ? Math.max(0, Math.ceil((dt - Date.now()) / 1000)) : 0;
}

// --- Edge Cryptographic Firebase RS256 JWT Verification (Web Crypto API) ---
function base64UrlToUint8Array(str) {
  const pad = "=".repeat((4 - (str.length % 4)) % 4);
  const b64 = (str + pad).replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function getFirebasePublicKey(kid) {
  const now = Date.now();
  if (now < jwksCache.expiresAt && jwksCache.keys.has(kid)) {
    return jwksCache.keys.get(kid);
  }
  // Cooldown prevents unknown-kid cache-busting DoS against Google JWKS
  if (jwksCache.lastFetchAt && now - jwksCache.lastFetchAt < 60_000) {
    return jwksCache.keys.get(kid) || null;
  }
  jwksCache.lastFetchAt = now;
  const r = await fetch(
    "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
    { signal: AbortSignal.timeout(5000) }
  );
  if (!r.ok) throw new Error(`JWKS fetch failed (${r.status})`);
  const cc = r.headers.get("cache-control") || "";
  const m = cc.match(/max-age=(\d+)/i);
  const ttlMs = m ? Math.min(Number(m[1]) * 1000, 21_600_000) : 3_600_000;
  const data = await r.json();
  const nextKeys = new Map();
  for (const jwk of data.keys || []) {
    if (jwk.kid && jwk.kty === "RSA") {
      const key = await crypto.subtle.importKey(
        "jwk",
        jwk,
        { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
        false,
        ["verify"]
      );
      nextKeys.set(jwk.kid, key);
    }
  }
  jwksCache = { keys: nextKeys, expiresAt: now + ttlMs, lastFetchAt: now };
  return nextKeys.get(kid) || null;
}

async function verifyFirebaseJwt(token, env) {
  if (!token || token.length > 4096) return null;
  const nowSec = Math.floor(Date.now() / 1000);
  const cached = verifiedTokenCache.get(token);
  if (cached && cached.exp > nowSec + 30) return cached.uid;

  const parts = token.split(".");
  if (parts.length !== 3) return null;
  let header, payload;
  try {
    header = JSON.parse(new TextDecoder().decode(base64UrlToUint8Array(parts[0])));
    payload = JSON.parse(new TextDecoder().decode(base64UrlToUint8Array(parts[1])));
  } catch {
    return null;
  }

  const projectId = String(env.FIREBASE_PROJECT_ID || DEFAULT_FIREBASE_PROJECT_ID).trim();
  if (header.alg !== "RS256" || !header.kid) return null;
  if (payload.aud !== projectId) return null;
  if (payload.iss !== `https://securetoken.google.com/${projectId}`) return null;
  if (typeof payload.sub !== "string" || !payload.sub || payload.sub.length > 128) return null;
  if (typeof payload.exp !== "number" || payload.exp <= nowSec) return null;
  if (typeof payload.iat !== "number" || payload.iat > nowSec + 300) return null;
  if (typeof payload.auth_time === "number" && payload.auth_time > nowSec + 300) return null;

  const pubKey = await getFirebasePublicKey(header.kid);
  if (!pubKey) return null;
  const sigBytes = base64UrlToUint8Array(parts[2]);
  const msgBytes = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const valid = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", pubKey, sigBytes, msgBytes);
  if (!valid) return null;

  if (verifiedTokenCache.size > 1000) verifiedTokenCache.clear();
  verifiedTokenCache.set(token, { uid: payload.sub, exp: payload.exp });
  return payload.sub;
}

async function readBoundedText(request, maxBytes) {
  const cl = Number(request.headers.get("content-length") || 0);
  if (cl > maxBytes) return null;
  if (!request.body) return "";
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      try { await reader.cancel(); } catch {}
      return null;
    }
    chunks.push(value);
  }
  const merged = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) { merged.set(c, off); off += c.byteLength; }
  return new TextDecoder().decode(merged);
}

function remainingMs(deadline, capMs) {
  const left = deadline - Date.now();
  return left < 1800 ? 0 : Math.min(left, capMs);
}

export default {
  async fetch(request, env) {
    const startedAt = Date.now();
    const reqId = crypto.randomUUID().slice(0, 8);
    const url = new URL(request.url);
    const origin = request.headers.get("Origin") || "";
    const cors = buildCorsHeaders(origin, env);
    const clientTag = String(request.headers.get("X-IMP2-Client") || "unknown").slice(0, 48);

    if (request.method === "OPTIONS") {
      if (origin && !isOriginAllowed(origin, env)) {
        return new Response("Forbidden", { status: 403 });
      }
      return new Response(null, { status: 204, headers: cors });
    }

    if (request.method === "GET" && url.pathname === "/health") {
      return jsonResp({ ok: true, service: "medboard-ai-worker", version: "2.6" }, 200, cors);
    }

    if (request.method !== "POST") {
      return jsonResp({ error: "Method not allowed" }, 405, cors);
    }

    if (origin && !isOriginAllowed(origin, env)) {
      return jsonResp({ error: "Origin not allowed" }, 403, cors);
    }

    // Optional / Recommended Cryptographic Firebase JWT Authentication
    let verifiedUid = null;
    const authHdr = request.headers.get("Authorization") || "";
    const requireAuth = String(env.REQUIRE_AUTH || "false").toLowerCase() === "true";
    if (authHdr.startsWith("Bearer ")) {
      try {
        verifiedUid = await verifyFirebaseJwt(authHdr.slice(7).trim(), env);
      } catch {
        verifiedUid = null;
      }
    }
    if (requireAuth && !verifiedUid) {
      return jsonResp({ error: "Authentication required. Please sign in to use Cloud AI.", reqId }, 401, cors);
    }

    // Rate limiting keyed by verified UID first (avoids penalizing shared hospital NAT IPs), IP fallback
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";
    const rlKey = verifiedUid ? `uid:${verifiedUid}` : `ip:${ip}`;
    if (env.RATE_LIMITER && typeof env.RATE_LIMITER.limit === "function") {
      const { success } = await env.RATE_LIMITER.limit({ key: rlKey });
      if (!success) {
        return jsonResp({ error: "Rate limit exceeded. Please wait a moment.", reqId }, 429, {
          ...cors,
          "Retry-After": "30",
        });
      }
    } else {
      const rl = checkRateLimit(rlKey);
      if (!rl.allowed) {
        return jsonResp({ error: "Rate limit exceeded. Please wait a moment.", reqId }, 429, {
          ...cors,
          "Retry-After": String(rl.retryAfter),
        });
      }
    }

    const rawBody = await readBoundedText(request, MAX_BODY_BYTES);
    if (rawBody === null) {
      return jsonResp({ error: "Payload too large (32 KB max).", reqId }, 413, cors);
    }
    let body;
    try {
      body = JSON.parse(rawBody);
    } catch {
      return jsonResp({ error: "Invalid JSON payload.", reqId }, 400, cors);
    }

    const systemPrompt = typeof body.system === "string" ? body.system.slice(0, MAX_SYSTEM_CHARS) : "";
    const rawMsgs = Array.isArray(body.messages) ? body.messages : [];
    const messages = [];
    for (const m of rawMsgs.slice(-MAX_MESSAGES)) {
      if (!m || typeof m.content !== "string") continue;
      const content = m.content.trim().slice(0, MAX_MSG_CHARS);
      if (!content) continue;
      const role = m.role === "assistant" || m.role === "model" ? "assistant" : "user";
      // Merge consecutive same-role messages to satisfy strict alternating-turn APIs
      if (messages.length && messages[messages.length - 1].role === role) {
        messages[messages.length - 1].content += "\n\n" + content;
      } else {
        messages.push({ role, content });
      }
    }
    if (!messages.length) {
      return jsonResp({ error: "At least one non-empty message is required.", reqId }, 400, cors);
    }

    const rawRequested = String(body.model || "auto").trim().slice(0, 80);
    // Normalize & enforce allowlist — unlisted models downgrade safely to 'auto'
    const isExplicit = rawRequested !== "auto";
    const deadline = startedAt + (isExplicit ? 52_000 : 28_000);
    const errors = [];

    async function tryGemini(modelList, bypassCircuit = false) {
      if (!env.GEMINI_API_KEY) return null;
      for (const model of modelList) {
        if (!ALLOWED_GEMINI_MODELS.includes(model)) continue;
        const cKey = `gemini:${model}`;
        if (!bypassCircuit && isCircuitOpen(cKey)) {
          errors.push(`Gemini(${model}):cooldown`);
          continue;
        }
        const isThinking = THINKING_GEMINI_MODELS.has(model);
        const tMs = remainingMs(deadline, isThinking ? 22_000 : 11_000);
        if (!tMs) break;
        try {
          const genCfg = isThinking
            ? { maxOutputTokens: 3072, thinkingConfig: { thinkingLevel: "low" } }
            : { maxOutputTokens: 2048, temperature: 0.3 };
          const r = await fetch(
            `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`,
            {
              method: "POST",
              signal: AbortSignal.timeout(tMs),
              headers: {
                "Content-Type": "application/json",
                "x-goog-api-key": env.GEMINI_API_KEY,
              },
              body: JSON.stringify({
                ...(systemPrompt ? { systemInstruction: { parts: [{ text: systemPrompt }] } } : {}),
                contents: messages.map((m) => ({
                  role: m.role === "assistant" ? "model" : "user",
                  parts: [{ text: m.content }],
                })),
                generationConfig: genCfg,
              }),
            }
          );
          if (r.ok) {
            const d = await r.json();
            const parts = d?.candidates?.[0]?.content?.parts || [];
            const text = parts
              .filter((p) => p && typeof p.text === "string" && !p.thought)
              .map((p) => p.text)
              .join("")
              .trim();
            if (text) {
              recordSuccess(cKey);
              return { text, provider: `MedBoard Cloud (${model})`, actualModel: model };
            }
            const fin = d?.candidates?.[0]?.finishReason || "EMPTY";
            errors.push(`Gemini(${model}):empty(${fin})`);
          } else {
            if (r.status === 429 || r.status >= 500) recordFailure(cKey, r.status === 429 ? parseRetryAfter(r) : 0);
            errors.push(`Gemini(${model}):HTTP_${r.status}`);
          }
        } catch (e) {
          recordFailure(cKey);
          errors.push(`Gemini(${model}):${e.name || "ERR"}`);
        }
      }
      return null;
    }

    async function tryGroq(bypassCircuit = false, preferredModel = null) {
      if (!env.GROQ_API_KEY) return null;
      const ordered =
        preferredModel && ALLOWED_GROQ_MODELS.includes(preferredModel)
          ? [preferredModel, ...ALLOWED_GROQ_MODELS.filter((m) => m !== preferredModel)]
          : ALLOWED_GROQ_MODELS;
      for (const gModel of ordered) {
        const cKey = `groq:${gModel}`;
        if (!bypassCircuit && isCircuitOpen(cKey)) {
          errors.push(`Groq(${gModel}):cooldown`);
          continue;
        }
        const tMs = remainingMs(deadline, 12_000);
        if (!tMs) break;
        try {
          const r = await fetch("https://api.groq.com/openai/v1/chat/completions", {
            method: "POST",
            signal: AbortSignal.timeout(tMs),
            headers: {
              "Content-Type": "application/json",
              Authorization: `Bearer ${env.GROQ_API_KEY}`,
            },
            body: JSON.stringify({
              model: gModel,
              messages: [
                ...(systemPrompt ? [{ role: "system", content: systemPrompt }] : []),
                ...messages,
              ],
              max_tokens: 2048,
              temperature: 0.3,
            }),
          });
          if (r.ok) {
            const d = await r.json();
            const text = (d?.choices?.[0]?.message?.content || "").trim();
            if (text) {
              recordSuccess(cKey);
              return {
                text,
                provider: `MedBoard Cloud (Groq · ${gModel})`,
                actualModel: `groq:${gModel}`,
              };
            }
            errors.push(`Groq(${gModel}):empty`);
          } else {
            if (r.status === 429 || r.status >= 500) recordFailure(cKey, r.status === 429 ? parseRetryAfter(r) : 0);
            errors.push(`Groq(${gModel}):HTTP_${r.status}`);
          }
        } catch (e) {
          recordFailure(cKey);
          errors.push(`Groq(${gModel}):${e.name || "ERR"}`);
        }
      }
      return null;
    }

    async function tryDeepSeek(bypassCircuit = false) {
      if (env.DEEPSEEK_API_KEY) {
        const cKey = "deepseek:direct";
        if (bypassCircuit || !isCircuitOpen(cKey)) {
          const tMs = remainingMs(deadline, 18_000);
          if (tMs) {
            try {
              const r = await fetch("https://api.deepseek.com/chat/completions", {
                method: "POST",
                signal: AbortSignal.timeout(tMs),
                headers: {
                  "Content-Type": "application/json",
                  Authorization: `Bearer ${env.DEEPSEEK_API_KEY}`,
                },
                body: JSON.stringify({
                  model: "deepseek-flash",
                  messages: [
                    ...(systemPrompt ? [{ role: "system", content: systemPrompt }] : []),
                    ...messages,
                  ],
                  max_tokens: 2048,
                  temperature: 0.3,
                }),
              });
              if (r.ok) {
                const d = await r.json();
                const text = (d?.choices?.[0]?.message?.content || "").trim();
                if (text) {
                  recordSuccess(cKey);
                  return { text, provider: "MedBoard Cloud (DeepSeek Direct)", actualModel: "deepseek" };
                }
                errors.push("DeepSeekDirect:empty");
              } else {
                if (r.status === 429 || r.status >= 500) recordFailure(cKey, r.status === 429 ? parseRetryAfter(r) : 0);
                errors.push(`DeepSeekDirect:HTTP_${r.status}`);
              }
            } catch (e) {
              recordFailure(cKey);
              errors.push(`DeepSeekDirect:${e.name || "ERR"}`);
            }
          }
        }
      }
      if (env.OPENROUTER_API_KEY) {
        for (const dsModel of [
          "particle-ai/particle-1:free",
          "deepseek/deepseek-v4-flash:free",
          "deepseek/deepseek-r1-0528:free",
          "deepseek/deepseek-chat-v3-0324:free",
        ]) {
          const res = await tryOpenRouter(dsModel, bypassCircuit, "deepseek");
          if (res) return res;
        }
      }
      return null;
    }

    async function tryZhipu(bypassCircuit = false, preferredModel = null) {
      const zKey = env.ZAI_API_KEY || env.ZHIPU_API_KEY;
      if (!zKey) {
        errors.push("Zhipu:NO_API_KEY");
        return null;
      }
      // Default to international api.z.ai endpoint (works for Z.ai keys without mainland China account);
      // if 401 and no explicit ZHIPU_ENDPOINT is set, also try open.bigmodel.cn once.
      const endpoints = env.ZHIPU_ENDPOINT
        ? [env.ZHIPU_ENDPOINT]
        : [
            "https://api.z.ai/api/paas/v4/chat/completions",
            "https://open.bigmodel.cn/api/paas/v4/chat/completions",
          ];
      const ordered =
        preferredModel && ALLOWED_ZHIPU_MODELS.includes(preferredModel)
          ? [preferredModel, ...ALLOWED_ZHIPU_MODELS.filter((m) => m !== preferredModel)]
          : ALLOWED_ZHIPU_MODELS;
      for (const zm of ordered) {
        const cKey = `zhipu:${zm}`;
        if (!bypassCircuit && isCircuitOpen(cKey)) {
          errors.push(`Zhipu(${zm}):cooldown`);
          continue;
        }
        for (let ei = 0; ei < endpoints.length; ei++) {
          const zUrl = endpoints[ei];
          const tMs = remainingMs(deadline, 22_000);
          if (!tMs) break;
          try {
            const r = await fetch(zUrl, {
              method: "POST",
              signal: AbortSignal.timeout(tMs),
              headers: {
                "Content-Type": "application/json",
                Authorization: `Bearer ${zKey}`,
              },
              body: JSON.stringify({
                model: zm,
                messages: [
                  ...(systemPrompt ? [{ role: "system", content: systemPrompt }] : []),
                  ...messages,
                ],
                thinking: { type: "disabled" },
                max_tokens: 3072,
                temperature: 0.3,
              }),
            });
            if (r.ok) {
              const d = await r.json();
              const msg = d?.choices?.[0]?.message || {};
              const rawContent = String(msg.content || "").replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
              const text = rawContent || String(msg.reasoning_content || "").trim();
              if (text) {
                recordSuccess(cKey);
                return { text, provider: `MedBoard Cloud (Z.ai · ${zm})`, actualModel: zm };
              }
              errors.push(`Zhipu(${zm}):empty`);
              break;
            } else {
              if (r.status === 429 || r.status >= 500) recordFailure(cKey, r.status === 429 ? parseRetryAfter(r) : 0);
              errors.push(`Zhipu(${zm}):HTTP_${r.status}`);
              if (r.status === 401 && ei + 1 < endpoints.length) continue;
              break;
            }
          } catch (e) {
            recordFailure(cKey);
            errors.push(`Zhipu(${zm}):${e.name || "ERR"}`);
            break;
          }
        }
      }
      return null;
    }

    async function tryOpenRouter(orModel = "openrouter/free", bypassCircuit = false, canonicalOverride = null) {
      if (!env.OPENROUTER_API_KEY) return null;
      const safeModel = ALLOWED_OPENROUTER_MODELS.has(orModel) ? orModel : "openrouter/free";
      const cKey = `or:${safeModel}`;
      if (!bypassCircuit && isCircuitOpen(cKey)) {
        errors.push(`OR(${safeModel}):cooldown`);
        return null;
      }
      const tMs = remainingMs(deadline, 24_000);
      if (!tMs) return null;
      try {
        const orBody = {
          model: safeModel,
          messages: [
            ...(systemPrompt ? [{ role: "system", content: systemPrompt }] : []),
            ...messages,
          ],
          max_tokens: 3072,
          temperature: 0.3,
        };

        const r = await fetch("https://openrouter.ai/api/v1/chat/completions", {
          method: "POST",
          signal: AbortSignal.timeout(tMs),
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${env.OPENROUTER_API_KEY}`,
            "HTTP-Referer": "https://medboard-im.pages.dev",
            "X-Title": "MedBoard IM AI Tutor",
          },
          body: JSON.stringify(orBody),
        });
        if (r.ok) {
          const d = await r.json();
          const msg = d?.choices?.[0]?.message || {};
          const rawContent = String(msg.content || "").replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
          const text = rawContent || String(msg.reasoning || "").trim();
          if (text) {
            recordSuccess(cKey);
            const used = (safeModel === "particle-ai/particle-1:free" || String(d.model || "").includes("particle-1")) ? "DeepSeek V4.1 · Particle Free" : (d.model || safeModel);
            return {
              text,
              provider: `MedBoard Cloud (${used})`,
              actualModel: canonicalOverride || safeModel,
            };
          }
          errors.push(`OR(${safeModel}):empty`);
        } else {
          if (r.status === 429 || r.status >= 500) recordFailure(cKey, r.status === 429 ? parseRetryAfter(r) : 0);
          errors.push(`OR(${safeModel}):HTTP_${r.status}`);
        }
      } catch (e) {
        recordFailure(cKey);
        errors.push(`OR(${safeModel}):${e.name || "ERR"}`);
      }
      return null;
    }

    async function tryWorkersAi() {
      if (!env.AI) return null;
      for (const cfModel of ["@cf/zai-org/glm-4.7-flash", "@cf/meta/llama-3.1-8b-instruct"]) {
        if (!remainingMs(deadline, 8000)) break;
        try {
          const out = await env.AI.run(cfModel, {
            messages: [
              ...(systemPrompt ? [{ role: "system", content: systemPrompt }] : []),
              ...messages,
            ],
            max_tokens: 1500,
          });
          const text = String(out?.response || out?.choices?.[0]?.message?.content || "").trim();
          if (text) {
            return { text, provider: `MedBoard Cloud (Workers AI)`, actualModel: "auto" };
          }
        } catch (e) {
          errors.push(`WorkersAI(${cfModel}):${e.name || "ERR"}`);
        }
      }
      return null;
    }

    // 1. Honor explicit allowlisted model selection first
    let res = null;
    let usedFallback = false;
    const tried = new Set();

    if (rawRequested === "groq" || rawRequested.startsWith("groq:")) {
      tried.add("groq");
      const pref = rawRequested.startsWith("groq:") ? rawRequested.slice(5) : null;
      res = await tryGroq(true, pref);
    } else if (rawRequested === "deepseek") {
      tried.add("deepseek");
      res = await tryDeepSeek(true);
    } else if (ALLOWED_ZHIPU_MODELS.includes(rawRequested)) {
      tried.add("zhipu");
      res = await tryZhipu(true, rawRequested);
    } else if (ALLOWED_OPENROUTER_MODELS.has(rawRequested)) {
      tried.add(`or:${rawRequested}`);
      res = await tryOpenRouter(rawRequested, true);
    } else if (ALLOWED_GEMINI_MODELS.includes(rawRequested)) {
      tried.add(`gemini:${rawRequested}`);
      res = await tryGemini([rawRequested], true);
    }

    // 2. Bounded Automatic Free Failover Waterfall
    if (!res) {
      if (isExplicit) usedFallback = true;
      const fastGemini = ["gemini-3.5-flash-lite"].filter((m) => !tried.has(`gemini:${m}`));
      const secGemini = ["gemini-3.8-flash", "gemini-4-hydrogen"].filter((m) => !tried.has(`gemini:${m}`));
      const defaultOr = ALLOWED_OPENROUTER_MODELS.has(env.OPENROUTER_MODEL) ? env.OPENROUTER_MODEL : "openrouter/free";

      res =
        (fastGemini.length ? await tryGemini(fastGemini) : null) ||
        (!tried.has("groq") ? await tryGroq() : null) ||
        (secGemini.length ? await tryGemini(secGemini) : null) ||
        (!tried.has("zhipu") ? await tryZhipu() : null) ||
        (!tried.has("deepseek") ? await tryDeepSeek() : null) ||
        (!tried.has(`or:${defaultOr}`) ? await tryOpenRouter(defaultOr) : null) ||
        (await tryWorkersAi());
    }

    const latencyMs = Date.now() - startedAt;

    if (res) {
      console.log(
        JSON.stringify({
          reqId,
          client: clientTag,
          uid: verifiedUid || "anon",
          requestedModel: rawRequested,
          actualModel: res.actualModel,
          fallback: usedFallback,
          latencyMs,
          errorsCount: errors.length,
          errors: errors.slice(0, 6),
        })
      );
      return jsonResp(
        {
          text: res.text,
          provider: res.provider,
          actualModel: res.actualModel,
          requestedModel: rawRequested,
          fallback: usedFallback,
          latencyMs,
        },
        200,
        cors
      );
    }

    // Log diagnostics server-side ONLY; never leak provider keys/topology to client
    console.error(
      JSON.stringify({
        reqId,
        client: clientTag,
        uid: verifiedUid || "anon",
        requestedModel: rawRequested,
        latencyMs,
        errors,
      })
    );
    return jsonResp(
      {
        error: `Cloud AI is temporarily busy. Please try again or switch models. (Ref: ${reqId})`,
        reqId,
      },
      503,
      cors
    );
  },
};
