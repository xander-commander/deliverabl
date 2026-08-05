class RemovePricingFromProjects < ActiveRecord::Migration[8.1]
  def change
    remove_column :projects, :billing_type, :integer, null: false, default: 0
    remove_column :projects, :fixed_price, :decimal, precision: 12, scale: 2
    remove_column :projects, :hourly_rate, :decimal, precision: 10, scale: 2
    remove_column :projects, :hours_worked, :decimal, precision: 8, scale: 2, null: false, default: 0
  end
end
