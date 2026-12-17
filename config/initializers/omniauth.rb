# frozen_string_literal: true

# Login through login.stanford.edu, for deployments without Shibboleth in front of Rails
# (Kubernetes). WebauthController starts it and OidcController finishes it.
if Settings.oidc.client_id.present?
  Rails.application.config.middleware.use OmniAuth::Builder do
    provider :openid_connect,
             name: :stanford,
             issuer: Settings.oidc.issuer,
             discovery: true,
             # login.stanford.edu releases the SUNet ID and workgroups only from the userinfo endpoint,
             # which the strategy calls after exchanging the code.
             scope: %i[openid profile eduperson_entitlement],
             response_type: :code,
             pkce: true,
             callback_path: '/oauth2/callback',
             client_options: {
               identifier: Settings.oidc.client_id,
               secret: Settings.oidc.client_secret,
               redirect_uri: Settings.oidc.redirect_uri
             }
  end

  # WebauthController starts a login by redirecting here. OmniAuth requires POST by default to
  # stop forged requests from linking someone else's account; there's no account linking here,
  # and the callback is protected by state, nonce and PKCE.
  OmniAuth.config.allowed_request_methods = %i[get]
  OmniAuth.config.silence_get_warning = true
  # Build OmniAuth's own URLs from the configured host, not the request's Host header.
  OmniAuth.config.full_host = URI(Settings.oidc.redirect_uri).origin
end
