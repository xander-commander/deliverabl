class AddFeaturedOnHireToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :featured_on_hire, :boolean, default: false, null: false
    add_index :projects, :featured_on_hire
  end
end
