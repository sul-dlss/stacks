# frozen_string_literal: true

##
# Finishes a login through login.stanford.edu (config/initializers/omniauth.rb), which
# WebauthController starts when Shibboleth isn't in front of Rails. Stores the same session
# values as a Shibboleth login.
class OidcController < ApplicationController
  def callback
    auth = request.env['omniauth.auth']
    # Like Apache's shib-attr rule, only users in one of these workgroups may log in.
    groups = auth.extra.raw_info.fetch('groups', [])
    raise CanCan::AccessDenied, 'Not in a permitted workgroup' unless groups.intersect?(Settings.user.stanford_groups)

    session[:remote_user] = auth.info.email
    session[:workgroups] = groups.join(';')
    redirect_to session.delete(:oidc_return_to)
  end

  def failure
    raise CanCan::AccessDenied, "Login failed: #{params[:message]}"
  end
end
