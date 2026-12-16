# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WebauthController do
  let(:user) { User.new }

  before do
    allow(controller).to receive(:current_user).and_return(user)
    request.env['REMOTE_USER'] = 'username'
    request.env['eduPersonEntitlement'] = 'a;b'
  end

  describe '#logout' do
    it 'gives directions for quitting the browser session' do
      get :logout
      expect(response).to be_successful
    end
  end

  describe '#login_file' do
    subject { get :login_file, params: }

    let(:params) { { id: 'xf680rd3068', file_name: 'xf680rd3068_1.jp2' } }

    context 'without a version specified' do
      it 'returns the user to the file api' do
        expect(subject).to redirect_to file_url(params)
      end
    end

    context 'with version specified' do
      let(:params) { { id: 'xf680rd3068', file_name: 'xf680rd3068_1.jp2', version_id: 'v1' } }

      it 'returns the user to the versioned file api' do
        expect(subject).to redirect_to versioned_file_url(params)
      end
    end

    it 'stores user information in the session' do
      get(:login_file, params:)
      expect(session.to_h).to include 'remote_user' => 'username', 'workgroups' => 'a;b'
    end

    context 'with a failed login' do
      subject { get :login_file, params: }

      before do
        allow(controller).to receive(:current_user).and_return(nil)
      end

      it 'returns a 403' do
        expect(subject.status).to eq 403
      end
    end
  end

  describe '#login_iiif' do
    subject { get :login_iiif, params: }

    let(:params) do
      {
        id: 'nr349ct7889',
        file_name: 'nr349ct7889_00_0001',
        region: '0,640,2552,2552',
        size: '100,100',
        rotation: '0',
        quality: 'default',
        format: 'jpg'
      }
    end

    it 'stores user information in the session' do
      get(:login_iiif, params:)
      expect(session.to_h).to include 'remote_user' => 'username', 'workgroups' => 'a;b'
    end

    it 'returns the user to the image' do
      expect(subject).to redirect_to iiif_url(params)
    end
  end

  describe '#login' do
    context 'when the gateway sent login headers' do
      before do
        request.env.delete('REMOTE_USER')
        request.env.delete('eduPersonEntitlement')
        request.headers['X-Auth-User'] = 'gateway-user@stanford.edu'
        request.headers['X-Auth-Entitlements'] = 'stanford:stanford,lane:proxy-access'
      end

      context 'when the deployment trusts gateway headers' do
        before do
          allow(Settings.auth).to receive(:trust_gateway_headers).and_return(true)
        end

        it 'stores user information from the gateway headers in the session' do
          get :login
          expect(response).to be_successful
          expect(session.to_h).to include 'remote_user' => 'gateway-user@stanford.edu',
                                          'workgroups' => 'stanford:stanford;lane:proxy-access'
        end
      end

      context 'when the deployment does not trust gateway headers' do
        it 'ignores them' do
          get :login
          expect(response).to have_http_status(:service_unavailable)
          expect(session[:remote_user]).to be_nil
        end
      end
    end

    context 'when Shibboleth and the gateway both sent a user' do
      before do
        allow(Settings.auth).to receive(:trust_gateway_headers).and_return(true)
        request.headers['X-Auth-User'] = 'gateway-user@stanford.edu'
      end

      it 'uses the Shibboleth user' do
        get :login
        expect(session.to_h).to include 'remote_user' => 'username', 'workgroups' => 'a;b'
      end
    end

    context 'when nothing in front of Rails logged the user in' do
      before do
        request.env.delete('REMOTE_USER')
        request.env.delete('eduPersonEntitlement')
      end

      it 'is unavailable' do
        get :login
        expect(response).to have_http_status(:service_unavailable)
        expect(session[:remote_user]).to be_nil
      end
    end
  end
end
