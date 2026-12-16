# frozen_string_literal: true

require 'rails_helper'

RSpec.describe WebauthController do
  let(:user) { User.new }

  before do
    allow(controller).to receive(:current_user).and_return(user)
    request.env['REMOTE_USER'] = 'username'
    request.env['eduPersonEntitlement'] = 'a;b'
  end

  describe '#login' do
    context 'with a Shibboleth login' do
      it 'stores user information from Shibboleth in the session' do
        get :login
        expect(response).to be_successful
        expect(session.to_h).to include 'remote_user' => 'username', 'workgroups' => 'a;b'
      end
    end

    context 'without Shibboleth' do
      before do
        request.env.delete('REMOTE_USER')
        request.env.delete('eduPersonEntitlement')
        allow(Settings.oidc).to receive(:client_id).and_return(client_id)
      end

      let(:client_id) { 'w-123' }

      it 'sends the user to log in through OIDC, then back here' do
        get :login
        expect(response).to redirect_to '/auth/stanford'
        expect(session[:oidc_return_to]).to eq '/auth/iiif'
      end

      context 'when the user already logged in through OIDC' do
        before do
          session[:remote_user] = 'oidc-user@stanford.edu'
          session[:workgroups] = 'stanford:stanford'
        end

        it 'keeps their session' do
          get :login
          expect(response).to be_successful
          expect(session.to_h).to include 'remote_user' => 'oidc-user@stanford.edu', 'workgroups' => 'stanford:stanford'
        end
      end

      context 'when no OIDC client is configured' do
        let(:client_id) { nil }

        it 'is unavailable' do
          get :login
          expect(response).to have_http_status(:service_unavailable)
          expect(session[:remote_user]).to be_nil
        end
      end
    end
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
end
