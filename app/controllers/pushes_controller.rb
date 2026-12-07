# frozen_string_literal: true

class PushesController < BaseController
  include SetPushAttributes
  include LogEvents
  include LogTeamEvents
  include Pwpush::AssignNotifiableByEmailFields

  before_action :clear_flash_for_delivery_pages, only: %i[show preliminary], prepend: true
  before_action :set_push, except: %i[new create index]
  before_action :check_allowed
  before_action :check_pending_approval, only: %i[show preliminary]

  rate_limit to: 5, within: 1.minute, only: :notify_emails,
    by: -> { current_user&.id },
    with: -> { redirect_to preview_push_path(@push), alert: I18n._("Too many email notification requests. Please try again in a minute.") }

  rate_limit to: 5, within: 1.minute, only: :access,
    by: -> { params[:id] },
    scope: :passphrase_attempts, name: "per-push",
    with: -> { redirect_to passphrase_push_path(@push), alert: I18n._("Too many passphrase attempts. Please try again in a minute.") }

  rate_limit to: 5, within: 1.minute, only: :show,
    if: -> { params[:passphrase].present? },
    by: -> { params[:id] },
    scope: :passphrase_attempts, name: "per-push",
    with: -> { redirect_to passphrase_push_path(@push), alert: I18n._("Too many passphrase attempts. Please try again in a minute.") }

  def show
    # Expire pushes that are already past days/views so passphrase-protected
    # exhausted pushes still skip the passphrase gate (legacy behavior).
    @push.check_limits

    # Passphrase gate before any payload access or view claim
    if @push.passphrase.present? && !@push.expired?
      name = "#{@push.url_token}-p"

      # The passphrase can be passed in the params or in the cookie (default)
      has_passphrase = ActiveSupport::SecurityUtils.secure_compare(@push.passphrase.to_s, params[:passphrase].to_s) ||
        ActiveSupport::SecurityUtils.secure_compare(@push.passphrase_ciphertext.to_s, cookies[name].to_s)

      unless has_passphrase
        redirect_to passphrase_push_path(@push.url_token)
        return
      end

      cookies.delete name
    end

    result = @push.claim_view!(
      viewer: user_signed_in? ? current_user : nil,
      admin: user_signed_in? && current_user.admin?,
      ip: request.remote_ip,
      user_agent: request.env["HTTP_USER_AGENT"],
      referrer: request.env["HTTP_REFERER"]
    )

    if result.expired?
      render template: "pushes/show_expired", layout: "naked"
      return
    end

    @payload = result.payload
    expires_now

    # Optionally blur the text payload
    @blur_css_class = @push.settings_for_kind.enable_blur ? "spoiler" : ""

    if @push.kind == "url"
      redirect_to @payload, allow_other_host: true, status: :see_other
    else
      render layout: "bare"
    end

    # Expire after response so the last successful view still renders the payload
    # with expired=false (legacy behavior). The view was already logged under lock.
    @push.expire! if result.expire_after_response
  end

  # GET /p/:url_token/passphrase
  def passphrase
    respond_to do |format|
      format.html { render action: "passphrase", layout: "naked" }
    end
  end

  # POST /p/:url_token/access
  def access
    # Construct the passphrase cookie name
    name = "#{@push.url_token}-p"

    # Validate the passphrase
    if ActiveSupport::SecurityUtils.secure_compare(@push.passphrase.to_s, params[:passphrase].to_s)
      # Passphrase is valid
      # Set the passphrase cookie
      cookies[name] = {
        value: @push.passphrase_ciphertext,
        expires: 3.minutes.from_now,
        secure: Settings.secure_cookies,
        httponly: true,                # Prevent JavaScript access to the cookie
        same_site: :lax                # Allow cookie on top-level navigations (works behind reverse proxies)
      }

      # Redirect to the payload
      redirect_to push_path(@push.url_token)
    else
      # Passphrase is invalid
      log_failed_passphrase(@push)

      # Redirect to the passphrase page
      flash[:alert] = _("That passphrase is incorrect.  Please try again or contact the person or organization that sent you this link.")
      redirect_to passphrase_push_path(@push.url_token)
    end
  end

  # GET /passwords/new
  def new
    @push = Push.new

    set_kind_by_tab

    # MIGRATION - ask
    # Special fix for: https://github.com/pglombardo/PasswordPusher/issues/2811
    @push.passphrase = ""
  end

  # GET /p/:url_token/edit
  def edit
    unless policy(@push).update?
      redirect_to :root, notice: I18n._("That push doesn't belong to you.")
      return
    end

    # Can't edit expired pushes
    redirect_to pushes_path, notice: I18n._("That push has already expired and cannot be edited.") if @push.expired
  end

  def create
    @push = Push.new(push_params)

    if user_signed_in?
      @push.user_id = current_user.id
      # Default the push to the user's own team so Team-scoped visibility (PushPolicy::Scope)
      # has something to work with -- prefer a non-Default team if the user belongs to one,
      # since that's the team a RBAC setup like SPEC-0001 actually cares about scoping by.
      membership = current_user.memberships.joins(:team).where(teams: {default_team: false}).first ||
        current_user.memberships.first
      @push.team_id = membership&.team_id
    end

    if @push.settings_for_kind.nil?
      redirect_to new_push_path, alert: _("That push type is not supported.")
      return
    end

    assign_deletable_by_viewer(@push, push_params)
    assign_retrieval_step(@push, push_params)
    assign_notify_by_email_fields(@push, required: false)

    if @push.save
      log_creation(@push)
      log_creation_email_send(@push)

      redirect_to preview_push_path(@push)
    else
      if @push.kind == "text"
        @text_tab = true
      elsif @push.kind == "file"
        @files_tab = true
      elsif @push.kind == "url"
        @url_tab = true
      elsif @push.kind == "qr"
        @qr_tab = true
      else
        @text_tab = true
      end
      render action: "new", status: :unprocessable_content
    end
  end

  # PATCH/PUT /p/:url_token
  def update
    unless policy(@push).update?
      redirect_to :root, notice: I18n._("That push doesn't belong to you.")
      return
    end

    # Can't edit expired pushes
    if @push.expired
      redirect_to pushes_path, notice: I18n._("That push has already expired and cannot be edited.")
      return
    end

    update_attributes = update_params

    # Filter out unchanged expiration values first (before validation)
    # This handles the case where user submits current remaining value (no change intended)
    if update_attributes[:expire_after_days].present?
      if update_attributes[:expire_after_days].to_i == @push.days_remaining
        update_attributes.delete(:expire_after_days)
      end
    end

    if update_attributes[:expire_after_views].present?
      if update_attributes[:expire_after_views].to_i == @push.views_remaining
        update_attributes.delete(:expire_after_views)
      end
    end

    # Validate expiration values that are actually being changed
    # This prevents bypassing client-side HTML min attributes
    if update_attributes[:expire_after_days].present?
      min_days = @push.days_old + 1
      if update_attributes[:expire_after_days].to_i < min_days
        @push.errors.add(:expire_after_days, I18n._("must be at least %{count} (days already elapsed + 1).") % {count: min_days})
        render action: "edit", status: :unprocessable_content
        return
      end
    end

    if update_attributes[:expire_after_views].present?
      min_views = @push.view_count + 1
      if update_attributes[:expire_after_views].to_i < min_views
        @push.errors.add(:expire_after_views, I18n._("must be at least %{count} (views already consumed + 1).") % {count: min_views})
        render action: "edit", status: :unprocessable_content
        return
      end
    end

    # For file pushes, extract new files but don't attach yet (wait until validation passes)
    new_files = []
    if @push.file?
      if update_attributes[:files].present?
        # Remove empty file entries
        new_files = update_attributes[:files].reject { |f| f.blank? }
        # Remove files key from update_attributes
        update_attributes.delete(:files)
      end
    end

    @push.assign_attributes(update_attributes)
    assign_deletable_by_viewer(@push, update_params)
    assign_retrieval_step(@push, update_params)

    # Validate file count and size before attaching. Do this before valid?,
    # which clears errors collected here.
    if new_files.any?
      total_file_count = @push.files.count + new_files.count
      if total_file_count > @push.settings_for_kind.max_file_uploads
        @push.errors.add(:files, I18n._("You can only attach up to %{count} files per push.") % {count: @push.settings_for_kind.max_file_uploads})
      end

      new_files.each do |uploaded|
        byte_size = Pwpush::FileLimits.byte_size_for(uploaded)
        next if byte_size.nil? || Pwpush::FileLimits.allowed_byte_size?(byte_size)

        @push.errors.add(:files, Pwpush::FileLimits.too_large_message(filename: Pwpush::FileLimits.filename_for(uploaded)))
      end
    end

    if @push.errors.any?
      render action: "edit", status: :unprocessable_content
      return
    end

    if @push.valid?
      # Attach new files after validation passes
      if new_files.any?
        @push.files.attach(new_files)
      end
    end

    if @push.save
      log_update(@push)
      record_uploaded_file_metrics(new_files)
      redirect_to preview_push_path(@push), notice: I18n._("Push was successfully updated.")
    else
      render action: "edit", status: :unprocessable_content
    end
  end

  def preview
    @secret_url = helpers.secret_url(@push)
    @qr_code = helpers.qr_code(@secret_url)
    @share_message = helpers.push_share_message_text(@push, secret_url: @secret_url)
  end

  def notify_emails
    authenticate_user!

    unless policy(@push).update?
      redirect_to :root, notice: I18n._("That push doesn't belong to you.")
      return
    end

    @push.assign_attributes(notify_emails_params)
    assign_notify_by_email_fields(@push, required: true)

    if @push.valid?
      log_creation_email_send(@push)
      redirect_to preview_push_path(@push), notice: I18n._("Recipient(s) are added to the queue to be sent.")
    else
      @secret_url = helpers.secret_url(@push)
      @qr_code = helpers.qr_code(@secret_url)

      render action: "preview", status: :unprocessable_content
    end
  end

  def print_preview
    @secret_url = helpers.secret_url(@push)
    @qr_code = helpers.qr_code(@secret_url)

    @message = print_preview_params[:message]
    @show_expiration = print_preview_params[:show_expiration]
    @show_id = print_preview_params[:show_id]

    render action: "print_preview", layout: "naked"
  end

  def preliminary
    # This password may have expired since the last view.  Validate the password
    # expiration before doing anything.
    @push.check_limits

    if @push.expired
      log_view(@push)
      render template: "pushes/show_expired", layout: "naked"
      return
    else
      @secret_url = helpers.secret_url(@push, with_retrieval_step: false, locale: params[:locale])
    end

    render action: "preliminary", layout: "naked"
  end

  def audit
    unless current_user
      # When disable_logins is true, new_user_session_path returns 404—send users to root instead
      if Settings.disable_logins
        redirect_to root_path, notice: I18n._("The audit log is only available when signed in.")
      else
        redirect_to new_user_session_path, notice: I18n._("You must be signed in to view the audit log.")
      end
      return
    end
    unless policy(@push).update?
      redirect_to :root, notice: I18n._("That push doesn't belong to you.")
      return
    end

    @secret_url = helpers.secret_url(@push)
  end

  def expire
    # Deletable by the viewer (Push#deletable_by_viewer, unrelated to any role), by its creator,
    # by an instance admin, or by a team admin (PushPolicy#destroy?).
    unless @push.deletable_by_viewer == true || policy(@push).destroy?
      redirect_to :root, notice: I18n._("That push is not deletable by viewers and does not belong to you.")
      return
    end

    if @push.expired
      redirect_to @push, notice: I18n._("That push has already expired.")
      return
    end

    @push.expire!
    log_expire(@push)

    respond_to do |format|
      format.html { redirect_to @push, notice: I18n._("The push content has been deleted and the secret URL expired.") }
    end
  end

  # Maker-checker (TeamPushPolicy#require_approval?) -- see PushPolicy#approve? for who may call
  # this (never the push's own creator).
  def approve
    authenticate_user!

    unless policy(@push).approve?
      redirect_to :root, alert: I18n._("You are not authorized to approve this push.")
      return
    end

    @push.approve!(by: current_user)
    log_team_event(@push.team, :push_approved, @push.name.presence || @push.url_token) if @push.team

    redirect_to(@push.team ? team_path(@push.team) : root_path, notice: I18n._("The push has been approved and is now readable."))
  end

  def reject
    authenticate_user!

    unless policy(@push).reject?
      redirect_to :root, alert: I18n._("You are not authorized to reject this push.")
      return
    end

    @push.expire! unless @push.expired?
    log_team_event(@push.team, :push_rejected, @push.name.presence || @push.url_token) if @push.team

    redirect_to(@push.team ? team_path(@push.team) : root_path, notice: I18n._("The push has been rejected and its content deleted."))
  end

  def delete_file
    unless policy(@push).update?
      redirect_to :root, notice: I18n._("That push doesn't belong to you.")
      return
    end

    # Can't delete files from expired pushes
    if @push.expired
      redirect_to @push, notice: I18n._("That push has already expired.")
      return
    end

    # Prevent deletion of the last file
    if @push.files.count <= 1
      redirect_to edit_push_path(@push), alert: I18n._("You cannot delete the last file from a file push.")
      return
    end

    # Find the attachment by ID (when iterating @push.files, we get Attachment objects)
    attachment = @push.files.attachments.find_by(id: params[:file_id])

    if attachment
      attachment.purge
      redirect_to edit_push_path(@push), notice: I18n._("File was successfully deleted.")
    else
      redirect_to edit_push_path(@push), alert: I18n._("File not found.")
    end
  end

  def index
    @filter = params[:filter]

    # policy_scope (PushPolicy::Scope): own pushes, plus every push in a team the user
    # administers or audits (SPEC-0001 §3.3) -- a plain team member still only sees their own.
    base_scope = policy_scope(Push).includes(:audit_logs)

    @pushes = if @filter
      base_scope
        .where(expired: @filter == "expired")
        .page(params[:page])
        .order(created_at: :desc)
    else
      base_scope
        .page(params[:page])
        .order(expired: :asc, created_at: :desc)
    end
  end

  private

  def record_uploaded_file_metrics(files)
    return if files.empty?

    Pwpush::Metrics.increment(:uploaded_files, value: files.size)
    uploaded_bytes = files.sum { |file| Pwpush::FileLimits.byte_size_for(file).to_i }
    Pwpush::Metrics.increment(:uploaded_file_bytes, value: uploaded_bytes)
  end

  def clear_flash_for_delivery_pages
    flash.clear
  end

  def set_push
    @push = if action_name == "audit"
      # If notify_by_email is included unnecessarily, it will cause memory usage unnecessarily.
      Push.includes(audit_logs: :notify_by_email).find_by!(url_token: params[:id])
    else
      Push.includes(:audit_logs).find_by!(url_token: params[:id])
    end
  rescue ActiveRecord::RecordNotFound
    # Showing a 404 reveals that this Secret URL never existed
    # which is an information leak (not a secret anymore)
    # We also don't want data in general. We entirely delete old pushes that:
    # 1. have expired (payloads already deleted long ago)
    # 2. are anonymous/not linked to a user account (audit log not needed)
    # Old, expired & anonymous pushes have no value to anybody.
    # When not found, show the 'expired' page so even very old secret URLs
    # when clicked they will be accurate - this secret URL has expired.
    # No easy fix for JSON unfortunately as we don't have a record to show.
    respond_to do |format|
      format.html { render template: "pushes/show_expired", layout: "naked" }
    end
  end

  def push_params
    base = %i[kind name expire_after_days expire_after_views retrieval_step payload note passphrase notify_emails_to notify_emails_to_locale]
    case params.dig(:push, :kind)
    when "url"
      params.require(:push).permit(*base)
    when "file"
      params.require(:push).permit(*(base + [:deletable_by_viewer, {files: []}]))
    else
      params.require(:push).permit(*(base + [:deletable_by_viewer]))
    end
  rescue => e
    Rails.logger.error("Error in push_params: #{e.message}")
    raise e
  end

  def update_params
    base = %i[name expire_after_days expire_after_views retrieval_step payload note passphrase]
    # Don't allow kind to be changed after creation for security
    case @push.kind
    when "url"
      params.require(:push).permit(*base)
    when "file"
      params.require(:push).permit(*(base + [:deletable_by_viewer, {files: []}]))
    else
      params.require(:push).permit(*(base + [:deletable_by_viewer]))
    end
  rescue => e
    Rails.logger.error("Error in update_params: #{e.message}")
    raise e
  end

  def print_preview_params
    params.permit(:id, :locale, :message, :show_expiration, :show_id)
  end

  def notify_emails_params
    params.require(:push).permit(:notify_emails_to, :notify_emails_to_locale)
  end

  def set_kind_by_tab
    # Track which tab to show
    if params.key?("tab")
      if params["tab"] == "text"
        @push.kind = "text"
        @text_tab = true
      elsif params["tab"] == "files"
        @push.kind = "file"
        @files_tab = true
      elsif params["tab"] == "url"
        @push.kind = "url"
        @url_tab = true
      elsif params["tab"] == "qr"
        @push.kind = "qr"
        @qr_tab = true
      else
        @push.kind = "text"
        @text_tab = true
      end
    else
      @push.kind = "text"
      @text_tab = true
    end
  end

  # Maker-checker (TeamPushPolicy#require_approval?) -- a push awaiting approval is unreadable to
  # everyone, including its own creator and anyone with the link; only approve/reject (never this
  # action) can change that. See Push#set_pending_approval for where this gets set on creation.
  def check_pending_approval
    return unless @push.pending_approval?

    render template: "pushes/pending_approval", layout: "naked", status: :forbidden
  end

  def check_allowed
    if action_name == "index"
      # Dashboard requires login; when logins are disabled, sign_in URL is 404—redirect to root instead
      if Settings.disable_logins && !user_signed_in?
        redirect_to root_path, notice: I18n._("The push dashboard is not available while logins are disabled.")
        return
      end
      authenticate_user!
    end

    # Audit requires sign-in; when logins are disabled, sign_in URL is 404—redirect to root instead
    if action_name == "audit" && Settings.disable_logins && !user_signed_in?
      redirect_to root_path, notice: I18n._("The audit log is only available when signed in.")
      return
    end

    @push_kind = if %w[preview print_preview preliminary passphrase access show expire audit edit update delete_file notify_emails].include?(action_name)
      @push.kind
    elsif action_name == "new"
      case params["tab"]
      when "files"
        "file"
      when "url"
        "url"
      when "qr"
        "qr"
      else
        "text"
      end
    elsif action_name == "create"
      # Use params, not push_params: permit returns the push slice flat; dig(:push, :kind) is always nil
      params.dig(:push, :kind).presence || "text"
    end

    case @push_kind
    when "file"
      if Settings.disable_logins
        redirect_to new_push_path(tab: "text"), notice: I18n._("File pushes are unavailable while logins are disabled.")
        return
      end
      if Settings.enable_file_pushes
        unless %w[preliminary passphrase access show expire].include?(action_name)
          authenticate_user!
        end
      else
        redirect_to root_path, notice: I18n._("File pushes are disabled.")
      end

    when "url"
      if !Settings.enable_url_pushes
        redirect_to root_path, notice: I18n._("URL pushes are disabled.")
        return
      end

      if !Settings.allow_anonymous
        unless %w[preview print_preview preliminary passphrase access show expire].include?(action_name)
          authenticate_user!
        end
      end

    when "qr"
      if !Settings.enable_qr_pushes
        redirect_to root_path, notice: I18n._("QR code pushes are disabled.")
        return
      end

      if !Settings.allow_anonymous
        unless %w[preview print_preview preliminary passphrase access show expire].include?(action_name)
          authenticate_user!
        end
      end

    when "text"
      unless %w[new create preview print_preview preliminary passphrase access show expire].include?(action_name)
        authenticate_user!
      end

      if %w[new create].include?(action_name) && !Settings.allow_anonymous
        authenticate_user!
      end
    end
  end
end
