class AddProjectKindToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :project_kind, :integer, default: 0, null: false
    add_index :projects, :project_kind
  end
end
