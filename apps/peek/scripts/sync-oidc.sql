-- Idempotently registers or updates a custom OIDC provider directly in
-- GoTrue's `auth.custom_oauth_providers` table. This bypasses GoTrue's
-- `/admin/custom-providers` API `ValidateOAuthURL` SSRF check, which
-- unconditionally rejects OIDC issuers that resolve to private/RFC1918 IPs.
INSERT INTO auth.custom_oauth_providers (
  provider_type,
  identifier,
  name,
  client_id,
  client_secret,
  scopes,
  pkce_enabled,
  enabled,
  issuer
)
VALUES (
  'oidc',
  :'identifier',
  :'name',
  :'client_id',
  :'client_secret',
  ARRAY['openid', 'profile', 'email'],
  true,
  true,
  :'issuer'
)
ON CONFLICT (identifier) DO UPDATE SET
  provider_type = EXCLUDED.provider_type,
  name = EXCLUDED.name,
  client_id = EXCLUDED.client_id,
  client_secret = EXCLUDED.client_secret,
  scopes = EXCLUDED.scopes,
  pkce_enabled = EXCLUDED.pkce_enabled,
  enabled = EXCLUDED.enabled,
  issuer = EXCLUDED.issuer,
  cached_discovery = NULL,
  discovery_cached_at = NULL,
  updated_at = now();

NOTIFY pgrst, 'reload schema';
