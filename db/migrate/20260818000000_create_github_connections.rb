class CreateGithubConnections < ActiveRecord::Migration[8.1]
  def change
    create_table :github_installations do |t|
      t.references :user, null: false, foreign_key: true
      t.bigint :installation_id, null: false
      t.bigint :account_id, null: false
      t.string :account_login, null: false
      t.string :account_type, null: false
      t.string :repository_selection, null: false
      t.jsonb :permissions, null: false, default: {}
      t.text :user_access_token_ciphertext
      t.text :refresh_token_ciphertext
      t.datetime :user_access_token_expires_at
      t.datetime :refresh_token_expires_at
      t.datetime :revoked_at

      t.timestamps
    end
    add_index :github_installations, :installation_id, unique: true
    add_index :github_installations, [ :user_id, :account_id ], unique: true

    create_table :github_repositories do |t|
      t.references :project, null: false, foreign_key: true, index: { unique: true }
      t.references :github_installation, null: false, foreign_key: true
      t.bigint :repository_id, null: false
      t.string :owner, null: false
      t.string :name, null: false
      t.string :html_url, null: false
      t.string :default_branch
      t.boolean :private, null: false, default: true
      t.integer :source, null: false, default: 0

      t.timestamps
    end
    add_index :github_repositories, :repository_id, unique: true
  end
end
