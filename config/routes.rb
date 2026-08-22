Rails.application.routes.draw do
  get "dashboard", to: "dashboard#index", as: :dashboard
  devise_for :users, controllers: { registrations: "users/registrations" }
  resource :github_connection, only: [ :create, :destroy ]
  resource :railway_connection, only: [ :create, :destroy ]
  resources :terms_acceptances, only: [ :create ]
  resource :terms_review, only: [ :show ]
  resources :projects do
    member do
      post :send_to_client
    end
    resources :milestones, only: [ :create, :update, :destroy ] do
      collection { delete :destroy_all }
      member do
        patch :move
        post :rollback
      end
      resource :implementation_prompt, controller: "milestone_implementation_prompts", only: [ :show, :create ]
      resources :milestone_items, only: [ :create, :update, :destroy ] do
        member { patch :move }
        collection do
          patch :bulk_update
        end
      end
      resources :milestone_comments, only: [ :create, :update, :destroy ]
    end
    resources :project_memberships, only: [ :create, :update, :destroy ]
    resources :project_notes, only: [ :create, :destroy ]
    resource :project_requirements, only: [ :new, :create ] do
      post :upload
      post :change_answers
      post :resolve
      post :skip_decisions
      post :save
      get :saved
    end
    resource :jira_import, only: [ :show, :create ]
    resource :notion_import, only: [ :show, :create ]
    resource :onboarding, controller: "project_onboardings", only: :show do
      get :requirements
      get :jira
      get :notion
      post :upload
      post :note
      post :generate_milestones
      post :finish
    end
    resource :project_plan, only: [ :new, :create ] do
      post :upload_document
      post :apply
      post :regenerate
      get :review
      post :retry
      get :status
    end
    resource :milestone_proposal, only: [ :create ] do
      post :apply
    end
    resources :project_resources, only: [ :show, :update, :destroy ]
    resource :github_repository, only: [ :show, :create, :destroy ] do
      post :select
      post :initialize_readme
    end
    resource :autonomous_build, only: [ :create ] do
      get :status
      post :continue
    end
    resources :change_requests, only: [ :create ]
  end
  get "github/callback", to: "github_callbacks#show", as: :github_app_callback
  post "github/webhook", to: "github_webhooks#create", as: :github_webhook
  get "railway/callback", to: "railway_callbacks#show", as: :railway_oauth_callback
  resources :project_plan_generations, only: :create
  get "p/:share_token", to: "projects#client_view", as: :client_project
  post "p/:share_token/join", to: "projects#client_signup", as: :client_project_signup
  post "p/:share_token/apply", to: "project_applications#create", as: :project_applications
  post "p/:share_token/subscribe", to: "project_subscriptions#create", as: :client_project_subscriptions
  resources :requests, controller: "feedbacks", only: [ :index, :new, :create ]
  resources :notifications, only: [ :index, :update, :destroy ] do
    collection do
      patch :mark_all_read
      delete :destroy_all
    end
  end
  get "/feedbacks", to: redirect("/requests")
  namespace :admin do
    root "dashboard#index"
    resource :privacy_mode, only: :update
    resources :feedbacks, only: [ :update, :destroy ]
    resources :users, only: [ :index, :destroy ]
    resources :showcase_videos, except: :show
  end
  get "/showcase", to: "pages#showcase", as: :showcase
  get "/hire", to: "pages#hire", as: :hire
  get "/privacy", to: "pages#privacy", as: :privacy
  get "/terms", to: "pages#terms", as: :terms
  resources :hire_inquiries, only: :create
  get "/hire/projects/:id", to: "pages#hire_project", as: :hire_project
  get "/:username/:project_slug", to: "projects#friendly", as: :friendly_project
  get "/:username", to: "pages#portfolio", as: :portfolio
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Chrome DevTools probes this path while inspecting local pages. A no-content
  # response keeps the expected request out of the Rails error log.
  get "/.well-known/appspecific/com.chrome.devtools.json", to: proc { [ 204, {}, [] ] }

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "pages#home"
end
