# frozen_string_literal: true

Rails.application.routes.draw do
  if ENV.key?("PWP_PUBLIC_GATEWAY")
    draw :public_users
    draw :public_pushes

    # Add a route that handles the root path and returns a 404 error
    root to: proc { |env| [404, {"Content-Type" => "text/html"}, ["<h1>Not Found</h1>"]] }
  else
    draw :admin
    draw :madmin
    draw :users
    draw :pushes
    draw :pwp_api

    # S3-compatible browser multipart uploads. Auth is enforced in the
    # controller (same rules as creating a file push). Other storage backends
    # 404 these endpoints and keep the existing Active Storage direct-upload path.
    post "/pfb/multipart_uploads", to: "multipart_uploads#create", as: :multipart_uploads
    post "/pfb/multipart_uploads/parts", to: "multipart_uploads#parts", as: :parts_multipart_uploads
    post "/pfb/multipart_uploads/complete", to: "multipart_uploads#complete", as: :complete_multipart_uploads
    post "/pfb/multipart_uploads/abort", to: "multipart_uploads#abort", as: :abort_multipart_uploads

    # Local-disk browser chunked uploads. Auth matches file-push creation.
    # S3 / GCS / Azure 404 these and keep multipart or Active Storage direct upload.
    post "/pfb/chunked_uploads", to: "chunked_uploads#create", as: :chunked_uploads
    get "/pfb/chunked_uploads", to: "chunked_uploads#show", as: :chunked_upload
    put "/pfb/chunked_uploads/chunks", to: "chunked_uploads#chunks", as: :chunks_chunked_uploads
    post "/pfb/chunked_uploads/complete", to: "chunked_uploads#complete", as: :complete_chunked_uploads
    post "/pfb/chunked_uploads/abort", to: "chunked_uploads#abort", as: :abort_chunked_uploads

    get "/pages/*id" => "pages#show", :as => :page, :format => false

    mount Mailbin::Engine => :mailbin if Rails.env.development?

    draw :redirects
    draw :legacy_devise
    draw :legacy_pages
    draw :legacy_pushes

    root to: "pushes#new"
  end

  # Health check endpoint that returns a simple 200 OK response
  get "/up" => proc { |env|
    [200, {"Content-Type" => "text/html"}, ["<html style='background:green;width:100%;height:100vh'></html>"]]
  }

  post "/csp-violation-report", to: "csp_reports#create"
end
