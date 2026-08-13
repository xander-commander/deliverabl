class AddOpportunityPosterToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :opportunity_poster, :integer, default: 0, null: false
    add_index :projects, :opportunity_poster
  end
end
