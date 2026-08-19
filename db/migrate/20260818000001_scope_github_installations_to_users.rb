class ScopeGithubInstallationsToUsers < ActiveRecord::Migration[8.1]
  def change
    remove_index :github_installations, :installation_id
    add_index :github_installations, [ :user_id, :installation_id ], unique: true
    add_index :github_installations, :installation_id
  end
end
