Rails.application.routes.draw do
  get 'errors/not_found'
  get 'errors/internal_server_error'
  get 'errors/forbidden'
  # OmniAuth callback for external providers (login)
  get '/auth/:provider/callback', to: 'sessions#create'

  get '/admin/login', to: 'sessions#choose_login', as: :admin_login

  # Sign out route
  delete '/logout', to: 'sessions#destroy', as: :logout

  namespace :admin do
    root to: 'dashboard#show'
    get 'stats', to: 'statistics#index', as: :stats
    get 'help', to: 'help#show', as: :help
    resource :settings, only: [:show, :update]
    resource :automations, only: [:show, :update] do
      post :preview
    end
    resource :preferences, only: :update do
      patch :page_size
    end

    resources :jobs do
      collection do
        get :export
        post :bulk_destroy
      end
      member do
        post :preview_messages
        get :conversation
        post :resolve_replies
        post 'conversation', to: 'jobs#create_message', as: nil
        get :files
        post 'files', to: 'jobs#attach_files', as: nil
        delete 'files/:file_id', to: 'jobs#destroy_file', as: :file
        post :picked_up
      end
    end
    resources :patrons do
      collection do
        get :export
        post :search
        post :bulk_destroy
      end
      member { match :merge, via: [:get, :post] }
    end
    resources :printable_models, path: 'models' do
      get :thumbnail, on: :member, to: 'model_thumbnails#show'
      collection do
        get :export
        post :bulk_destroy
      end
    end

    resources :resources, path: 'settings/:resource' do
      collection do
        get :export
        post :bulk_destroy
      end
    end

    # An already-open RailsAdmin dashboard can finish a pickup after cutover.
    post 'job/:id/picked_up', to: 'jobs#picked_up', as: :legacy_picked_up_job

    # Keep links in existing staff emails and bookmarks useful after the port.
    get ':model_name(/:id)(/:legacy_action)', to: 'legacy#show',
      constraints: { model_name: /job|patron|printable_model|printer|filament_color|pickup_location|print_type|status|category|staff_user|conversation|message|audited~audit/ }
  end

  # Public home page
  root to: 'portal#home'

  # 3D print & scan request submission
  # “Regular” 3D prints (patron‐type)
  scope defaults: { type: 'patron' } do
    get  '/submit-print', to: 'portal#submit_print',   as: :submit_print
    post '/submit-print', to: 'portal#create_print_job', as: :create_print_job
  end

  # “Fidget” prints (fidget‐type)
  scope defaults: { type: 'fidget' } do
    get  '/submit-fidget', to: 'portal#submit_print',   as: :submit_fidget
    post '/submit-fidget', to: 'portal#create_print_job', as: :create_fidget_job
  end

  # "Assistive" prints (assistive-type)
  scope defaults: { type: 'assistive' } do
    get '/submit-assistive', to: 'portal#submit_print', as: :submit_assistive
    post '/submit-assistive', to: 'portal#create_print_job', as: :create_assistive_job
  end

  # "Staff" print requests
  scope defaults: { type: 'staff' } do
    get  '/submit-staff', to: 'portal#submit_print',   as: :submit_staff
    post '/submit-staff', to: 'portal#create_print_job', as: :create_staff_job
  end

  get  '/submit-scan',    to: 'portal#submit_scan',       as: :submit_scan
  post '/submit-scan',    to: 'portal#create_scan_job',   as: :create_scan_job

  get '/thank-you',      to: 'portal#thank_you',        as: :thank_you

  # Magic-link login (token request)
  get  '/login',           to: 'portal#token_request',   as: :login
  post '/login',           to: 'portal#send_token',       as: :send_login
  get  '/token_thank_you', to: 'portal#token_thank_you', as: :token_thank_you

  # Patron dashboard & job details (requires token in params or cookie)
  get  '/dashboard',                to: 'portal#dashboard',      as: :dashboard
  post '/dashboard/consume_token', to: 'portal#consume_dashboard_token', as: :consume_dashboard_token
  get  '/jobs/:id',                 to: 'portal#show',           as: :job
  post '/jobs/:id/consume_token',   to: 'portal#consume_job_token', as: :consume_job_token_job
  post '/jobs/:id/conversation',    to: 'portal#create_message', as: :job_conversation
  patch '/jobs/:id/attach_model_files', to: 'portal#attach_model_files', as: :attach_model_files_job

  # Health check endpoint
  get '/up', to: 'rails/health#show', as: :rails_health_check

  # Inbound mailgun webhooks
  post  '/inbound/mailgun', to: 'inbound#mailgun'

  mount ActiveStorage::Engine => "/rails/active_storage"

  # Catch-all for unmatched routes (must be last!)
  match "*path", to: "errors#not_found", via: :all,
    constraints: lambda { |req| !req.path.start_with?("/rails/active_storage") }
end
