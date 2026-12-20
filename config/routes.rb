Rails.application.routes.draw do
  resource :session

  get "up" => "rails/health#show", as: :rails_health_check

  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "main#show"
  resources :feeds, only: %i[index new create edit update destroy]
  resource :learning, only: :show, controller: :learning
  resource :judgment_setting, only: :update
  resources :personas, only: %i[index new create edit update] do
    resource :enablement, only: :update, module: :personas
  end
  resource :install, only: :show, controller: :install
  resources :passkeys, only: %i[index create destroy]
  resource :passkey_registration, only: :create
  resource :passkey_reauthentication, only: :create
  resource :passkey_session, only: :create
  post "passkey_session/options" => "passkey_sessions#options", as: :passkey_session_options
  resource :push_subscription, only: [ :create, :destroy ]
  resource :daily_goal, only: :show
  resource :saved, only: :show, controller: :saved
  # 手に入れたカードの図鑑。描くだけで書き込まない
  resource :collection, only: :show, controller: :collection
  resources :cards, only: :show
  resource :weekly, only: :show, controller: :weekly
  resource :sweep, only: %i[create destroy]
  resource :flow_switch, only: :update
  resource :article_order, only: :update
  resources :articles, only: [] do
    resource :reading, only: :create
    get :read, on: :member
    get :summary, on: :member
    resource :dismissal, only: %i[create destroy]
    resource :bookmark, only: %i[create destroy]
    resource :comments, only: %i[show create] do
      post :retry
    end
  end
  resources :persona_comments, only: [] do
    resource :speech, only: %i[show create]
  end
  resources :readings, only: [] do
    post :start, on: :member
    post :advance, on: :member
    get :tier, on: :member
  end
end
