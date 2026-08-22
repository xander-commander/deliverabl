class AddBudgetToAutonomousBuilds < ActiveRecord::Migration[8.1]
  def change
    add_column :autonomous_builds, :budget_cents, :integer
    add_column :autonomous_builds, :spent_cents, :integer, default: 0, null: false
  end
end
