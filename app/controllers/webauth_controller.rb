# frozen_string_literal: true

##
# Authentication endpoints. Every action except logout requires a login in front of Rails:
# - On the VMs, Apache's mod_shib sets REMOTE_USER and eduPersonEntitlement in the Rack env.
# - In Kubernetes, the gateway's OIDC filter sets USER_HEADER and ENTITLEMENTS_HEADER from the
#   ID token on these routes only (see k8s/chart/templates/login-route.yaml), and strips both
#   headers from every incoming request first, so a client can't supply them. Rails reads the
#   headers only when Settings.auth.trust_gateway_headers is on.
class WebauthController < ApplicationController
  USER_HEADER = 'X-Auth-User'
  # The gateway joins the eduperson_entitlement claim's values with commas.
  ENTITLEMENTS_HEADER = 'X-Auth-Entitlements'

  before_action do
    raise CanCan::AccessDenied, 'Unable to authenticate' unless current_user
  end

  before_action :write_auth_session_info, except: [:logout]

  def login
    flash.now[:success] = 'You have been successfully logged in.'

    respond_to do |format|
      format.html { render html: '<html><script>window.close();</script></html>'.html_safe }
      format.js { render js: 'window.close();' }
    end
  end

  def logout
    session[:remote_user] = nil
    session[:workgroups] = nil
    respond_to do |format|
      format.html
    end
  end

  # TODO: we may want one method for all the below, with a referer param to know where to redirect

  def login_file
    if params[:version_id]
      redirect_to versioned_file_path(params.to_unsafe_h.symbolize_keys)
    else
      redirect_to file_path(params.to_unsafe_h.symbolize_keys)
    end
  end

  # For zip files
  def login_object
    redirect_to object_path(params.to_unsafe_h.symbolize_keys)
  end

  def login_iiif
    redirect_to iiif_path(params.to_unsafe_h.symbolize_keys)
  end

  private

  def write_auth_session_info
    user, workgroups = shibboleth_login || gateway_login
    # Nothing in front of Rails requires a login (e.g. oidc.enabled is false in Kubernetes).
    return render plain: 'Login is not available.', status: :service_unavailable unless user

    session[:remote_user] = user
    session[:workgroups] = workgroups.join(';')
  end

  def shibboleth_login
    [request.env['REMOTE_USER'], workgroups_from_env] if request.env['REMOTE_USER'].present?
  end

  def gateway_login
    return unless Settings.auth.trust_gateway_headers
    return if request.headers[USER_HEADER].blank?

    [request.headers[USER_HEADER], request.headers.fetch(ENTITLEMENTS_HEADER, '').split(',')]
  end
end
