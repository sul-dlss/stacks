# frozen_string_literal: true

##
# Finishes a login through login.stanford.edu (config/initializers/omniauth.rb), which
# WebauthController starts when Shibboleth isn't in front of Rails. Stores the same session
# values as a Shibboleth login.
class OidcController < ApplicationController
  def callback
    auth = request.env['omniauth.auth']
    # Like Apache's shib-attr rule, only users in one of these workgroups may log in.
    raw_info = auth.extra.raw_info
    groups = raw_info.fetch('groups', [])
    raise CanCan::AccessDenied, denied_message(raw_info) unless groups.intersect?(Settings.user.stanford_groups)

    # login.stanford.edu puts the SUNet ID, which Shibboleth gives as REMOTE_USER, in the profile claim.
    log_in(raw_info.fetch('profile'), groups)
    redirect_to session.delete(:oidc_return_to)
  end

  def failure
    raise CanCan::AccessDenied, "Login failed: #{params[:message]}"
  end

  private

  def log_in(user, groups)
    Rails.logger.info("OIDC login for #{user}")
    session[:remote_user] = user
    session[:workgroups] = groups.join(';')
  end

  # Logged, not shown: which claims came back, to tell a missing release from a different format.
  def denied_message(raw_info)
    "Not in a permitted workgroup. Claims: #{raw_info.keys.sort.join(', ')}; groups: #{raw_info['groups'].inspect}; " \
      "eduPersonEntitlement: #{raw_info['eduPersonEntitlement'].inspect}"
  end
end
