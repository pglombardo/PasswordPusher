module Admin
  class SamlIdentityProvidersController < ::AdminController
    # Fase 5 Multi-IdP: owner-only, same reasoning as Admin::AuthenticationController (SPEC-0001
    # §3.3) -- configuring a login source is more sensitive than plain admin? already covers.
    before_action :require_owner
    before_action :set_provider, only: [:edit, :update, :destroy, :fetch_metadata]

    def index
      @providers = SamlIdentityProvider.order(:name)
    end

    def new
      @provider = SamlIdentityProvider.new
    end

    def create
      @provider = SamlIdentityProvider.new(provider_params)

      if @provider.save
        redirect_to admin_saml_identity_providers_path, notice: _("%{name} has been created.") % {name: @provider.name}
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if @provider.update(provider_params)
        redirect_to admin_saml_identity_providers_path, notice: _("%{name} has been updated.") % {name: @provider.name}
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      name = @provider.name
      @provider.destroy
      redirect_to admin_saml_identity_providers_path, notice: _("%{name} has been deleted.") % {name: name}
    end

    # Same reasoning as Admin::AuthenticationController#fetch_saml_metadata: tests the
    # already-saved metadata URL, not any unsaved edits.
    def fetch_metadata
      result = Pwpush::Identity::SamlMetadataFetcher.fetch(@provider.saml_idp_metadata_url)

      if result.success?
        @provider.update!(saml_idp_sso_url: result.sso_url, saml_idp_slo_url: result.slo_url, saml_idp_cert: result.certificate)
        redirect_to admin_saml_identity_providers_path, notice: _("IdP metadata fetched successfully for %{name}.") % {name: @provider.name}
      else
        redirect_to admin_saml_identity_providers_path, alert: _("Could not fetch IdP metadata for %{name}: %{error}") % {name: @provider.name, error: result.error}
      end
    end

    private

    def require_owner
      head :forbidden unless current_user.owner?
    end

    def set_provider
      @provider = SamlIdentityProvider.find(params[:id])
    end

    def provider_params
      params.require(:saml_identity_provider).permit(
        :name, :slug, :saml_enabled, :saml_idp_metadata_url, :saml_sp_entity_id,
        :saml_attribute_email, :saml_attribute_name, :saml_attribute_groups
      )
    end
  end
end
