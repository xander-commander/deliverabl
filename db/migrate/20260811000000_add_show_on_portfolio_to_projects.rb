class AddShowOnPortfolioToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :show_on_portfolio, :boolean, default: false, null: false
    add_index :projects, [ :creator_id, :show_on_portfolio ]
  end
end
