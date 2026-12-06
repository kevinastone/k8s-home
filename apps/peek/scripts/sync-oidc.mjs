// Idempotently registers or updates a custom OIDC provider in Supabase GoTrue
// via its Admin API (`/admin/custom-providers`), signing a short-lived HS256
// `service_role` bearer token from `JWT_SECRET` when `SUPABASE_SERVICE_ROLE_KEY`
// is not explicitly provided.
import { createHmac } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";

function requireEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) {
    console.error(`${name} is required`);
    process.exit(1);
  }
  return value;
}

const gotrueUrl = (process.env.GOTRUE_URL?.trim() || "http://gotrue:9999").replace(/\/+$/, "");
const identifier = requireEnv("OIDC_IDENTIFIER");
const name = requireEnv("OIDC_NAME");
const issuer = requireEnv("OIDC_ISSUER");
const clientId = requireEnv("OIDC_CLIENT_ID");
const clientSecret = requireEnv("OIDC_CLIENT_SECRET");

if (!identifier.startsWith("custom:")) {
  console.error(`OIDC_IDENTIFIER must start with "custom:", got "${identifier}"`);
  process.exit(1);
}

const scopes = (process.env.OIDC_SCOPES?.trim() || "openid profile email")
  .split(/[\s,]+/)
  .filter(Boolean);

let bearerToken = process.env.SUPABASE_SERVICE_ROLE_KEY?.trim();
if (!bearerToken) {
  const jwtSecret = requireEnv("JWT_SECRET");
  const now = Math.floor(Date.now() / 1000);
  const header = Buffer.from(JSON.stringify({ alg: "HS256", typ: "JWT" })).toString("base64url");
  const payload = Buffer.from(
    JSON.stringify({
      role: "service_role",
      iss: "supabase",
      iat: now,
      exp: now + 300,
    }),
  ).toString("base64url");
  const signature = createHmac("sha256", jwtSecret)
    .update(`${header}.${payload}`)
    .digest("base64url");
  bearerToken = `${header}.${payload}.${signature}`;
}

const maxAttempts = Number.parseInt(process.env.GOTRUE_WAIT_ATTEMPTS || "60", 10);
const delayMs = Number.parseInt(process.env.GOTRUE_WAIT_DELAY_MS || "2000", 10);

console.log(`Waiting for GoTrue at ${gotrueUrl}/health...`);
let healthy = false;
for (let attempt = 1; attempt <= maxAttempts; attempt++) {
  try {
    const res = await fetch(`${gotrueUrl}/health`);
    if (res.ok) {
      healthy = true;
      break;
    }
  } catch {
    // GoTrue not listening yet
  }
  if (attempt < maxAttempts) {
    await delay(delayMs);
  }
}

if (!healthy) {
  console.error(`GoTrue at ${gotrueUrl}/health did not become ready after ${maxAttempts} attempts`);
  process.exit(1);
}

const headers = {
  Authorization: `Bearer ${bearerToken}`,
  "Content-Type": "application/json",
};

const updateBody = {
  name,
  client_id: clientId,
  client_secret: clientSecret,
  issuer,
  scopes,
  enabled: true,
};

// GoTrue validates the raw path parameter without percent-decoding `%3A`,
// so preserve literal colons in the URL path segment.
const pathIdentifier = identifier.split(":").map(encodeURIComponent).join(":");
const putUrl = `${gotrueUrl}/admin/custom-providers/${pathIdentifier}`;
const postUrl = `${gotrueUrl}/admin/custom-providers`;

let res = await fetch(putUrl, {
  method: "PUT",
  headers,
  body: JSON.stringify(updateBody),
});

if (res.ok) {
  console.log(`Updated custom OIDC provider ${identifier} (${issuer})`);
  process.exit(0);
}

if (res.status === 404) {
  res = await fetch(postUrl, {
    method: "POST",
    headers,
    body: JSON.stringify({
      provider_type: "oidc",
      identifier,
      ...updateBody,
    }),
  });

  if (res.ok) {
    console.log(`Created custom OIDC provider ${identifier} (${issuer})`);
    process.exit(0);
  }

  // Handle concurrent replica startup race where another pod created it first.
  if (res.status === 409) {
    res = await fetch(putUrl, {
      method: "PUT",
      headers,
      body: JSON.stringify(updateBody),
    });
    if (res.ok) {
      console.log(`Updated custom OIDC provider ${identifier} (${issuer}) after create race`);
      process.exit(0);
    }
  }
}

const body = await res.text();
console.error(`Failed to sync custom OIDC provider ${identifier}: HTTP ${res.status} ${body}`);
process.exit(1);
