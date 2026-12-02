Rails.application.routes.draw do
  get "manifest" => "pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  root "landing#show"
  get "classic", to: "landing#classic" # the previous, longer landing page

  resource :session, only: %i[new create destroy]
  resource :registration, only: %i[new create]
  resource :profile, only: %i[show update destroy]
  resource :password, only: :update
  resource :shortcut_key, only: %i[show create]
  resource :whats_new, only: %i[show update], controller: :whats_new
  namespace :shortcuts do
    resources :grocery_items, only: :create
    resources :recipe_imports, only: :create
  end
  resources :password_resets, only: %i[new create edit update], param: :token

  resource :discover, only: :show, controller: :discover
  resources :users, only: %i[index show] do
    resource :follow, only: %i[create destroy]
    resources :followers, only: :index, controller: "users/followers"
    resources :following, only: :index, controller: "users/following"
  end

  namespace :recipes do
    resource :import, only: %i[new create]
  end
  resources :recipes do
    resources :grocery_items, only: :create, module: :recipes
    resource :like, only: %i[create destroy]
    resource :cooking, only: %i[create destroy] # "I cooked this" and its undo
    resources :collections, only: :index, module: :recipes # the "add to a collection" sheet
    resource :rating, only: %i[update destroy]
    resource :copy, only: :create
    resources :comments, only: %i[create destroy]
  end

  resources :collections do
    resources :recipes, only: %i[create destroy], module: :collections
  end

  resources :planned_meals, only: %i[index new create update destroy]

  resources :pantry_items, path: "pantry", only: %i[index create destroy]

  resource :grocery_list, only: :show do
    scope module: :grocery_lists do
      resources :items, only: %i[create show edit update destroy]
      resource :checked_items, only: :destroy
      resource :clearance, only: %i[new create] # emptying the whole list asks first
      resource :meal_plan, only: %i[new create] do
        resources :pantry_items, only: %i[create destroy], module: :meal_plans, constraints: { id: %r{[^/]+} }
      end
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
