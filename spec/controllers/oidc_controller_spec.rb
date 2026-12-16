# frozen_string_literal: true

require 'rails_helper'

RSpec.describe OidcController do
  describe '#callback' do
    before do
      request.env['omniauth.auth'] = OmniAuth::AuthHash.new(
        provider: 'stanford',
        uid: 'pairwise-sub',
        info: { email: 'oidc-user@stanford.edu' },
        extra: { raw_info: { sub: 'pairwise-sub', email: 'oidc-user@stanford.edu', groups: } }
      )
      session[:oidc_return_to] = '/file/auth/bb000kk0000/file.pdf'
    end

    context 'when the user is in a permitted workgroup' do
      let(:groups) { ['stanford:stanford', 'dlss:staff'] }

      it 'stores the user in the session and returns them to where they started' do
        get :callback
        expect(response).to redirect_to '/file/auth/bb000kk0000/file.pdf'
        expect(session.to_h).to include 'remote_user' => 'oidc-user@stanford.edu',
                                        'workgroups' => 'stanford:stanford;dlss:staff'
        expect(session[:oidc_return_to]).to be_nil
      end
    end

    context 'when the user is in no permitted workgroup' do
      let(:groups) { ['dlss:staff'] }

      it 'is forbidden' do
        get :callback
        expect(response).to have_http_status(:forbidden)
        expect(session[:remote_user]).to be_nil
      end
    end
  end

  describe '#failure' do
    it 'is forbidden' do
      get :failure, params: { message: 'invalid_credentials' }
      expect(response).to have_http_status(:forbidden)
    end
  end
end
