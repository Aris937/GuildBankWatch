// Guild Bank Watch update host: serves the R2 bucket read-only to everyone, and accepts writes only when
// the request is signed with the publisher's ECDSA P-256 key (its public half is in wrangler.toml).
// Adapted from the Worker of another launcher by the same author.

const SHA = /^[0-9a-f]{64}$/;
const SKEW_SECONDS = 300;
const MAX_SMALL_BODY = 1024 * 1024;
const MAX_OBJECT = 300 * 1024 * 1024;
const META_KEYS = /^(addon|launcher)\/(latest|previous)\.json$/;
const UPLOAD_DOMAIN = "GuildBankWatch/upload/v1\n";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;
    if (url.protocol === "http:" && url.hostname.endsWith(".workers.dev")) {
      url.protocol = "https:";
      return Response.redirect(url.toString(), 301);
    }
    try {
      if (request.method === "GET" || request.method === "HEAD") {
        if (path === "/") return text("Guild Bank Watch", 200);
        if (path === "/download" || path === "/download/GuildBankWatchLauncher.exe") return downloadLauncher(request, env);
        const object = path.match(/^\/objects\/([0-9a-f]{64})$/);
        if (object) return serve(request, env, "objects/" + object[1], true);
        const meta = path.slice(1);
        if (META_KEYS.test(meta)) return serve(request, env, meta, false);
        if (path === "/admin/list") return withAuth(request, env, url, "UNSIGNED-PAYLOAD", () => list(env, url));
        return text("Not found", 404);
      }
      if (request.method === "PUT") {
        const object = path.match(/^\/objects\/([0-9a-f]{64})$/);
        if (object) return withAuth(request, env, url, object[1], () => putObject(request, env, object[1]));
        const meta = path.match(/^\/meta\/(.+)$/);
        if (meta && META_KEYS.test(meta[1])) return withSmallBody(request, env, url, (body) => putMeta(env, meta[1], body));
        return text("Not found", 404);
      }
      if (request.method === "DELETE") {
        const object = path.match(/^\/objects\/([0-9a-f]{64})$/);
        if (object) return withAuth(request, env, url, "UNSIGNED-PAYLOAD", () => deleteKey(env, "objects/" + object[1]));
        return text("Not found", 404);
      }
      return text("Method not allowed", 405);
    } catch (error) {
      return text("Server error", 500);
    }
  },
};

// ------------------------------------------------------------------ reads

async function serve(request, env, key, immutable) {
  const headers = new Headers();
  headers.set("cache-control", immutable ? "public, max-age=31536000, immutable" : "no-store");
  headers.set("x-content-type-options", "nosniff");
  headers.set("content-type", immutable ? "application/octet-stream" : "application/json; charset=utf-8");
  if (request.method === "HEAD") {
    const head = await env.BUCKET.head(key);
    if (head === null) return text("Not found", 404);
    headers.set("content-length", String(head.size));
    return new Response(null, { status: 200, headers });
  }
  const object = await env.BUCKET.get(key);
  if (object === null) return text("Not found", 404);
  headers.set("content-length", String(object.size));
  return new Response(object.body, { status: 200, headers });
}

async function downloadLauncher(request, env) {
  const latest = await env.BUCKET.get("launcher/latest.json");
  if (latest === null) return text("No launcher published yet", 404);
  const envelope = JSON.parse(await latest.text());
  const manifest = JSON.parse(new TextDecoder().decode(base64ToBytes(envelope.payload)));
  if (!SHA.test(manifest.sha256)) return text("Bad launcher manifest", 500);
  const object = await env.BUCKET.get("objects/" + manifest.sha256);
  if (object === null) return text("Launcher file missing", 404);
  const headers = new Headers();
  headers.set("content-type", "application/vnd.microsoft.portable-executable");
  headers.set("content-disposition", 'attachment; filename="GuildBankWatchLauncher.exe"');
  headers.set("content-length", String(object.size));
  headers.set("cache-control", "no-store");
  headers.set("x-content-type-options", "nosniff");
  return new Response(request.method === "HEAD" ? null : object.body, { status: 200, headers });
}

// ------------------------------------------------------------------ writes (signed)

async function putObject(request, env, sha) {
  const length = Number(request.headers.get("content-length") || "-1");
  if (!(length >= 0)) return text("Content-Length required", 411);
  if (length > MAX_OBJECT) return text("Too large", 413);
  // R2 checks the SHA-256 of what it stores against the object name: a wrong body is refused.
  const stored = await env.BUCKET.put("objects/" + sha, request.body, {
    sha256: sha,
    httpMetadata: { contentType: "application/octet-stream" },
  });
  return json({ key: stored.key, size: stored.size });
}

async function putMeta(env, key, body) {
  const stored = await env.BUCKET.put(key, body, { httpMetadata: { contentType: "application/json" } });
  return json({ key: stored.key, size: stored.size });
}

async function deleteKey(env, key) {
  await env.BUCKET.delete(key);
  return json({ deleted: key });
}

async function list(env, url) {
  const prefix = url.searchParams.get("prefix") || "";
  const cursor = url.searchParams.get("cursor") || undefined;
  const result = await env.BUCKET.list({ prefix, cursor, limit: 1000 });
  return json({
    objects: result.objects.map((o) => ({ key: o.key, size: o.size })),
    cursor: result.truncated ? result.cursor : null,
  });
}

// ------------------------------------------------------------------ authentication

// The signed message covers the method, path, query, time and the SHA-256 of the body (or, for an
// object upload, the object name that R2 itself checks). A request expires after five minutes.
async function withAuth(request, env, url, bodyHash, handler) {
  const failure = await verify(request, env, url, bodyHash);
  if (failure) return failure;
  return handler();
}

async function withSmallBody(request, env, url, handler) {
  const length = Number(request.headers.get("content-length") || "0");
  if (length > MAX_SMALL_BODY) return text("Body too large", 413);
  const body = new Uint8Array(await request.arrayBuffer());
  if (body.length > MAX_SMALL_BODY) return text("Body too large", 413);
  const digest = toHex(new Uint8Array(await crypto.subtle.digest("SHA-256", body)));
  const failure = await verify(request, env, url, digest);
  if (failure) return failure;
  return handler(body);
}

async function verify(request, env, url, bodyHash) {
  const timestamp = request.headers.get("x-gbw-timestamp") || "";
  const claimed = request.headers.get("x-gbw-body") || "";
  const signature = request.headers.get("x-gbw-signature") || "";
  if (!/^[0-9]{9,12}$/.test(timestamp) || !signature) return text("Unauthorized", 401);
  if (Math.abs(Date.now() / 1000 - Number(timestamp)) > SKEW_SECONDS) return text("Request expired", 401);
  if (claimed !== bodyHash) return text("Body hash mismatch", 401);

  const message = `${UPLOAD_DOMAIN}${request.method}\n${url.pathname}\n${url.search}\n${timestamp}\n${bodyHash}`;
  let valid = false;
  try {
    const key = await crypto.subtle.importKey("raw", base64ToBytes(env.PUBLISH_PUBKEY),
      { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
    valid = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, base64ToBytes(signature),
      new TextEncoder().encode(message));
  } catch (error) {
    valid = false;
  }
  return valid ? null : text("Unauthorized", 401);
}

// ------------------------------------------------------------------ helpers

function base64ToBytes(value) {
  const binary = atob(value);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

function toHex(bytes) {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function text(body, status) {
  return new Response(body, { status, headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" } });
}

function json(value) {
  return new Response(JSON.stringify(value), { status: 200, headers: { "content-type": "application/json", "cache-control": "no-store" } });
}
