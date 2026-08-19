class AddReadmeInitializationToGithubRepositories < ActiveRecord::Migration[8.1]
  def change
    add_column :github_repositories, :readme_status, :integer, null: false, default: 0
    add_column :github_repositories, :readme_initialized_at, :datetime
    add_column :github_repositories, :readme_initialization_attempted_at, :datetime
    add_column :github_repositories, :readme_error, :string

    reversible do |direction|
      direction.up do
        execute <<~SQL.squish
          UPDATE github_repositories
          SET readme_status = 4
          WHERE source = 1
        SQL
      end
    end
  end
end
