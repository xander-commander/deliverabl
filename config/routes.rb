Rails.application.routes.draw do
  get "pages/home"
  get "dashboard", to: "dashboard#index", as: :dashboard
  get "demo/dashboard", to: "demos#dashboard", as: :demo_dashboard
  delete "demo/projects/:type", to: "demos#destroy_project", as: :demo_project
  resource :demo, only: [ :show, :update ] do
    get :tracker
  end
  devise_for :users, controllers: { registrations: "users/registrations" }
  resources :projects do
    member do
      post :send_to_client
    end
    resources :milestones, only: [ :create, :update, :destroy ] do
      resources :milestone_items, only: [ :create, :update, :destroy ]
      resources :milestone_comments, only: [ :create, :update, :destroy ]
    end
    resources :project_memberships, only: [ :create, :update, :destroy ]
    resources :project_notes, only: [ :create, :destroy ]
    resources :project_resources, only: [ :show, :destroy ]
  end
  get "p/:share_token", to: "projects#client_view", as: :client_project
  post "p/:share_token/join", to: "projects#client_signup", as: :client_project_signup
  post "p/:share_token/subscribe", to: "project_subscriptions#create", as: :client_project_subscriptions
  resources :feedbacks, only: [ :new, :create ]
  namespace :admin do
    root "dashboard#index"
    resources :feedbacks, only: [ :update, :destroy ]
    resources :users, only: :index
  end
  get "/:username/:project_slug", to: "projects#friendly", as: :friendly_project
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "pages#home"
end
