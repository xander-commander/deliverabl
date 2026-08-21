class AddComparableProductsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :comparable_products, :jsonb, null: false, default: []
  end
end
