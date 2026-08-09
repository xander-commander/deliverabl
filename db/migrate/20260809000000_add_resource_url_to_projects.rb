class AddResourceUrlToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :resource_url, :string, limit: 2_048
  end
end
