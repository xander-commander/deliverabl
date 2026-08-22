class AddCostTrackingToAiGenerations < ActiveRecord::Migration[8.1]
  def change
    add_column :ai_generations, :cost_cents, :integer
    add_column :ai_generations, :provider, :string
  end
end
