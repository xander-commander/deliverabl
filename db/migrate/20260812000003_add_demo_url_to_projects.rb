class AddDemoUrlToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :demo_url, :string, limit: 2_048
  end
end
